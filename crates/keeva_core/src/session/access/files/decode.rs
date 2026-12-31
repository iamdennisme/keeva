use super::*;

pub(in crate::session) struct CheckedHeader {
    pub(in crate::session) identity: Option<FileIdentity>,
    pub(in crate::session) minor: u16,
    pub(in crate::session) kdf: Option<crate::KdfKind>,
    pub(in crate::session) created: Option<CreatedMetadata>,
}

pub(in crate::session) struct CreatedMetadata {
    pub(in crate::session) name: String,
    pub(in crate::session) key_file: Option<FileSelection>,
}

pub(super) fn take_matching_inspected_remote(
    state: &mut State,
    target: &RecentVault,
) -> Option<SourceRead> {
    let cached = state.access.inspected_remote.take()?;
    if state.access.source_mode == Some(SourceMode::OfflineCache)
        || state.epoch != cached.epoch
        || target.id != cached.vault_id
        || target.source != cached.source
        || target.identity != cached.identity
        || !state.is_source_kind_enabled(target.source.kind())
        || target.source.connection_id().is_none()
    {
        return None;
    }
    Some(SourceRead {
        file: FileRead {
            bytes: cached.bytes,
            identity: cached.identity,
            writable: cached.writable,
        },
        remote_version: cached.remote_version,
        mode: SourceMode::Online,
    })
}

pub(super) enum Decoded {
    Header {
        mode: Inspect,
        header: CheckedHeader,
        remote_version: Option<RemoteVersion>,
        remote_bytes: Option<(Option<bool>, Zeroizing<Vec<u8>>)>,
    },
    Migratable {
        source_version: crate::KdbxVersion,
        target_version: crate::KdbxVersion,
        identity: Option<FileIdentity>,
        bytes: Zeroizing<Vec<u8>>,
    },
    NeedKey {
        file: FileSelection,
        task: Task,
    },
    Unlocked(AuthenticatedRead),
}

pub(in crate::session) struct AuthenticatedRead {
    pub(in crate::session) ciphertext: Zeroizing<Vec<u8>>,
    pub(in crate::session) database: Box<Database>,
    pub(in crate::session) digest: Zeroizing<[u8; 32]>,
    pub(in crate::session) key_file: Option<Zeroizing<String>>,
    pub(in crate::session) quick: bool,
    pub(in crate::session) draft_auth: Option<draft::Authenticated>,
    pub(in crate::session) writable: Option<bool>,
    pub(in crate::session) remote_version: Option<RemoteVersion>,
    pub(in crate::session) mode: SourceMode,
}

impl Task {
    pub(in crate::session::access) fn limit(&self) -> usize {
        if matches!(self, Self::KeyForUnlock { .. }) {
            kdbx::MAX_KEYFILE_BYTES
        } else {
            kdbx::MAX_DATABASE_BYTES
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn read_diagnosed(
        &self,
        diagnostics: &crate::diagnostics::DiagnosticLogger,
        op: DiagnosticOp,
        op_id: u64,
        vault_id: Option<&str>,
        related_op_id: Option<u64>,
        retain_remote: bool,
        read: SourceRead,
    ) -> Result<Decoded, OpenError> {
        let SourceRead {
            file,
            remote_version,
            mode,
        } = read;
        let FileRead {
            bytes,
            identity,
            writable,
        } = file;
        let vault = vault_id.map(str::to_owned);
        if bytes.len() > self.limit() {
            let err = if matches!(self, Self::KeyForUnlock { .. }) {
                ReadError::InvalidKeyFile
            } else {
                ReadError::TooLarge
            };
            diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::ERROR,
                    op,
                    DiagnosticStage::PreflightSize,
                    DiagnosticOutcome::Failed,
                    op_id,
                )
                .vault(vault)
                .related_op(related_op_id)
                .reason(Some(reason_from_read_error(err))),
            );
            return Err(OpenError::Read(err));
        }
        let ctx = DecryptContext {
            diagnostics,
            op,
            op_id,
            vault: vault.as_deref(),
            related_op_id,
        };
        self.dispatch_decoded(
            &ctx,
            retain_remote,
            bytes,
            identity,
            writable,
            remote_version,
            mode,
        )
    }

    #[allow(clippy::too_many_arguments)]
    fn dispatch_decoded(
        &self,
        ctx: &DecryptContext<'_>,
        retain_remote: bool,
        bytes: Zeroizing<Vec<u8>>,
        identity: Option<FileIdentity>,
        writable: Option<bool>,
        remote_version: Option<RemoteVersion>,
        mode: SourceMode,
    ) -> Result<Decoded, OpenError> {
        match self {
            Self::Inspect(inspect) => inspect_preflight(
                *inspect,
                ctx,
                retain_remote,
                bytes,
                identity,
                writable,
                remote_version,
                mode,
            ),
            Self::Unlock {
                digest,
                quick,
                key: Some(file),
            } => Ok(Decoded::NeedKey {
                file: file.clone(),
                task: Self::KeyForUnlock {
                    digest: digest.clone(),
                    quick: *quick,
                    database: bytes,
                    draft_identity: identity,
                    writable,
                    remote_version,
                    mode,
                },
            }),
            Self::Unlock {
                digest,
                quick,
                key: None,
            } => decrypt_vault(
                ctx,
                bytes,
                digest,
                None,
                *quick,
                identity,
                writable,
                remote_version,
                mode,
            ),
            Self::KeyForUnlock {
                database,
                digest,
                quick,
                draft_identity,
                writable,
                remote_version,
                mode,
            } => decrypt_vault(
                ctx,
                database.clone(),
                digest,
                Some(&bytes),
                *quick,
                draft_identity.clone(),
                *writable,
                remote_version.clone(),
                *mode,
            ),
            Self::ChooseKey | Self::Revoked => Err(OpenError::StaleSession),
        }
    }
}

fn record_preflight_error(
    ctx: &DecryptContext<'_>,
    stage: DiagnosticStage,
    kdbx_minor: Option<u16>,
    err: ReadError,
) -> OpenError {
    ctx.diagnostics.record(
        DiagnosticEvent::new(
            DiagnosticLevel::ERROR,
            ctx.op,
            stage,
            DiagnosticOutcome::Failed,
            ctx.op_id,
        )
        .vault(ctx.vault.map(str::to_owned))
        .related_op(ctx.related_op_id)
        .reason(Some(reason_from_read_error(err)))
        .meta(DiagnosticMeta {
            kdbx_minor,
            ..DiagnosticMeta::default()
        }),
    );
    OpenError::Read(err)
}

#[allow(clippy::too_many_arguments)]
fn inspect_preflight(
    mode_inspect: Inspect,
    ctx: &DecryptContext<'_>,
    retain_remote: bool,
    bytes: Zeroizing<Vec<u8>>,
    identity: Option<FileIdentity>,
    writable: Option<bool>,
    remote_version: Option<RemoteVersion>,
    mode: SourceMode,
) -> Result<Decoded, OpenError> {
    let capability = kdbx::inspect_version(&bytes).map_err(|err| {
        let stage = if err == ReadError::UnsupportedVersion {
            DiagnosticStage::PreflightVersion
        } else {
            DiagnosticStage::PreflightHeader
        };
        record_preflight_error(ctx, stage, None, err)
    })?;
    let minor = match capability {
        kdbx::VersionCapability::Native { version, .. } => version.minor,
        kdbx::VersionCapability::MigrateOnly { version, target }
            if mode_inspect == Inspect::Open =>
        {
            kdbx::preflight_kdbx3(&bytes).map_err(|err| {
                let stage = if err == ReadError::ResourceLimit {
                    DiagnosticStage::PreflightKdf
                } else {
                    DiagnosticStage::PreflightHeader
                };
                record_preflight_error(ctx, stage, None, err)
            })?;
            return Ok(Decoded::Migratable {
                source_version: version,
                target_version: target,
                identity,
                bytes,
            });
        }
        kdbx::VersionCapability::MigrateOnly { .. }
        | kdbx::VersionCapability::TooOld(_)
        | kdbx::VersionCapability::TooNew(_) => {
            return Err(record_preflight_error(
                ctx,
                DiagnosticStage::PreflightVersion,
                None,
                ReadError::UnsupportedVersion,
            ));
        }
    };
    let kdf = kdbx::inspect_kdf(&bytes).map_err(|err| {
        record_preflight_error(ctx, DiagnosticStage::PreflightKdf, Some(minor), err)
    })?;
    ctx.diagnostics.record(
        DiagnosticEvent::new(
            DiagnosticLevel::INFO,
            ctx.op,
            DiagnosticStage::Preflight,
            DiagnosticOutcome::Succeeded,
            ctx.op_id,
        )
        .vault(ctx.vault.map(str::to_owned))
        .related_op(ctx.related_op_id)
        .meta(DiagnosticMeta {
            kdbx_minor: Some(minor),
            kdf: Some(kdf),
            ..DiagnosticMeta::default()
        }),
    );
    Ok(Decoded::Header {
        mode: mode_inspect,
        remote_version,
        header: CheckedHeader {
            identity,
            minor,
            kdf: Some(kdf),
            created: None,
        },
        remote_bytes: (retain_remote && mode == SourceMode::Online).then_some((writable, bytes)),
    })
}

struct DecryptContext<'a> {
    diagnostics: &'a crate::diagnostics::DiagnosticLogger,
    op: DiagnosticOp,
    op_id: u64,
    vault: Option<&'a str>,
    related_op_id: Option<u64>,
}

#[allow(clippy::too_many_arguments)]
fn decrypt_vault(
    ctx: &DecryptContext<'_>,
    db: Zeroizing<Vec<u8>>,
    digest: &Zeroizing<[u8; 32]>,
    key: Option<&[u8]>,
    quick: bool,
    identity: Option<FileIdentity>,
    writable: Option<bool>,
    remote_version: Option<RemoteVersion>,
    mode: SourceMode,
) -> Result<Decoded, OpenError> {
    let result = (|| {
        let canonical_owned = key
            .map(kdbx::canonical_keyfile)
            .transpose()
            .map_err(OpenError::Read)?;
        let canonical = canonical_owned.as_deref().map(String::as_str);
        let (database, kdf_key) =
            kdbx::read_with_canonical_factors_cached(&db, digest, canonical, None)
                .map_err(OpenError::Read)?;
        let draft_auth = if writable == Some(true) && mode == SourceMode::Online {
            Option::<FileIdentity>::and_then(identity, |identity| {
                draft::Authenticated::new(identity, remote_version.clone(), &db, digest, canonical)
            })
            .map(|auth| auth.with_kdf_key(Some(kdf_key)))
        } else {
            None
        };
        Ok(Decoded::Unlocked(AuthenticatedRead {
            ciphertext: db,
            database: Box::new(database),
            digest: digest.clone(),
            key_file: canonical_owned,
            quick,
            draft_auth,
            writable,
            remote_version,
            mode,
        }))
    })();
    if let Err(err) = &result {
        ctx.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::ERROR,
                ctx.op,
                DiagnosticStage::RustVerify,
                DiagnosticOutcome::Failed,
                ctx.op_id,
            )
            .vault(ctx.vault.map(str::to_owned))
            .related_op(ctx.related_op_id)
            .reason(Some(reason_from_open_error(*err)))
            .meta(DiagnosticMeta {
                quick: Some(quick),
                has_key_file: Some(key.is_some()),
                ..DiagnosticMeta::default()
            }),
        );
    }
    result
}
