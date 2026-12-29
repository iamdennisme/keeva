//! Remote vault creation write, readback verification, and recent cache registration.
use super::super::{Core, Event, OpenError, Reply, State, TokenOwner};
use super::{BoundKey, EncodedVault, Factors, Phase, failure};
use crate::connections::ConnectionKind;
use crate::diagnostics::{
    DiagnosticEvent, DiagnosticLevel, DiagnosticMeta, DiagnosticOp, DiagnosticOutcome,
    DiagnosticReason, DiagnosticStage, identity_fingerprint, reason_from_open_error,
    reason_from_remote_error,
};
use crate::kdbx;
use crate::remote::{RemoteError, RemoteVersion, RemoteWriteError, SourceRead, VaultSource};
use keeva_platform::Token;
use sha2::{Digest as _, Sha256};

#[derive(Clone)]
pub(in crate::session) struct RemoteCreateDestination {
    pub(in crate::session) connection_id: String,
    pub(in crate::session) kind: ConnectionKind,
    pub(in crate::session) path: String,
    pub(in crate::session) display_name: String,
    pub(in crate::session) folder_path: String,
}

struct VerifyRemoteVault {
    source: VaultSource,
    read: SourceRead,
    digest: Factors,
    ciphertext_hash: [u8; 32],
    version: Option<RemoteVersion>,
    key: Option<BoundKey>,
}

impl VerifyRemoteVault {
    fn verify(&self) -> Result<(u16, kdbx::KdfKind), OpenError> {
        let identity = self
            .read
            .file
            .identity
            .as_ref()
            .ok_or(OpenError::OutcomeUncertain)?;
        let same_identity = match &self.source {
            VaultSource::WebDav {
                connection_id,
                remote_path,
            } => {
                identity.value == *remote_path
                    && identity
                        .scope
                        .starts_with(&format!("webdav:{connection_id}:"))
            }
            VaultSource::Dropbox {
                connection_id,
                file_id,
                ..
            } => identity.value == *file_id && identity.scope == format!("dropbox:{connection_id}"),
            VaultSource::OneDrive {
                connection_id,
                drive_id,
                item_id,
                ..
            } => {
                identity.value == *item_id
                    && identity.scope == format!("onedrive:{connection_id}:{drive_id}")
            }
            VaultSource::Local { .. } => false,
        };
        if !same_identity
            || self.read.mode != crate::remote::SourceMode::Online
            || self
                .version
                .as_ref()
                .is_some_and(|version| self.read.remote_version.as_ref() != Some(version))
        {
            return Err(OpenError::OutcomeUncertain);
        }
        let bytes = &self.read.file.bytes;
        let canonical = self.key.as_ref().map(|key| key.canonical.as_str());
        if <[u8; 32]>::from(Sha256::digest(bytes)) != self.ciphertext_hash {
            return Err(OpenError::OutcomeUncertain);
        }
        kdbx::read_with_canonical_factors_cached(
            bytes,
            &self.digest.digest,
            canonical,
            Some(&self.digest.kdf_key),
        )
        .map_err(OpenError::Read)?;
        Ok((
            kdbx::inspect_header(bytes).map_err(OpenError::Read)?,
            kdbx::inspect_kdf(bytes).map_err(OpenError::Read)?,
        ))
    }
}

impl Core {
    pub(super) fn write_remote_created_vault(
        &self,
        state: &mut State,
        token: Token,
        target: &RemoteCreateDestination,
        vault: EncodedVault,
        key: Option<BoundKey>,
        reply: &mut Reply,
    ) -> Option<Phase> {
        if target.kind == ConnectionKind::WebDav {
            return match self.queue_remote_create_check(state, token, target) {
                Ok(remote_reply) => {
                    reply.append(remote_reply);
                    Some(Phase::CheckRemoteVault { vault, key })
                }
                Err(error) => {
                    reply.events.push(failure(
                        super::super::remote::open_error(error),
                        key.as_ref().and_then(BoundKey::saved),
                    ));
                    self.release_access_refs(
                        state,
                        key.into_iter().map(|key| key.file.reference).collect(),
                        reply,
                    );
                    None
                }
            };
        }
        let ciphertext_hash = Sha256::digest(&vault.bytes).into();
        match self.queue_remote_create_write(state, token, target, vault.bytes) {
            Ok(remote_reply) => {
                reply.append(remote_reply);
                Some(Phase::WriteRemoteVault {
                    claimed: false,
                    digest: vault.digest,
                    ciphertext_hash,
                    key,
                })
            }
            Err(error) => {
                reply.events.push(failure(
                    super::super::remote::open_error(error),
                    key.as_ref().and_then(BoundKey::saved),
                ));
                self.release_access_refs(
                    state,
                    key.into_iter().map(|key| key.file.reference).collect(),
                    reply,
                );
                None
            }
        }
    }

    pub(in crate::session) fn report_remote_create_check(
        &self,
        token: Token,
        result: Result<bool, RemoteError>,
        http_status: Option<u16>,
        _now_ms: u64,
    ) -> Reply {
        self.with(|state| {
            let mut reply = Reply::default();
            let Some(mut create) = state.creation.take_if(|create| {
                create.token == token
                    && create.epoch == state.epoch
                    && matches!(create.phase, Phase::CheckRemoteVault { .. })
            }) else {
                return reply;
            };
            state.tokens.remove(token);
            let op_id = create.op_id;
            let Phase::CheckRemoteVault { vault, key } = create.phase else {
                unreachable!()
            };
            let target = create
                .remote
                .as_ref()
                .filter(|remote| remote.kind == ConnectionKind::WebDav);
            match (target, result) {
                (Some(target), Ok(false)) => {
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::INFO,
                            DiagnosticOp::CreateVault,
                            DiagnosticStage::PrewriteCheck,
                            DiagnosticOutcome::Succeeded,
                            op_id,
                        )
                        .meta(DiagnosticMeta {
                            http_status,
                            ..DiagnosticMeta::default()
                        }),
                    );
                    let ciphertext_hash = Sha256::digest(&vault.bytes).into();
                    let next_token = state.tokens.issue(TokenOwner::Create);
                    match self.queue_remote_create_write(state, next_token, target, vault.bytes) {
                        Ok(remote_reply) => {
                            self.diagnostics.record(DiagnosticEvent::new(
                                DiagnosticLevel::INFO,
                                DiagnosticOp::CreateVault,
                                DiagnosticStage::ExclusiveCreate,
                                DiagnosticOutcome::Started,
                                op_id,
                            ));
                            reply.append(remote_reply);
                            create.token = next_token;
                            create.phase = Phase::WriteRemoteVault {
                                claimed: false,
                                digest: vault.digest,
                                ciphertext_hash,
                                key,
                            };
                            state.creation = Some(create);
                            return reply;
                        }
                        Err(error) => {
                            self.diagnostics.record(
                                DiagnosticEvent::new(
                                    DiagnosticLevel::ERROR,
                                    DiagnosticOp::CreateVault,
                                    DiagnosticStage::ExclusiveCreate,
                                    DiagnosticOutcome::Failed,
                                    op_id,
                                )
                                .reason(Some(reason_from_remote_error(error))),
                            );
                            state.tokens.remove(next_token);
                            reply.events.push(failure(
                                super::super::remote::open_error(error),
                                key.as_ref().and_then(BoundKey::saved),
                            ));
                        }
                    }
                }
                (Some(_), Ok(true)) => {
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::WARN,
                            DiagnosticOp::CreateVault,
                            DiagnosticStage::PrewriteCheck,
                            DiagnosticOutcome::Failed,
                            op_id,
                        )
                        .reason(Some(DiagnosticReason::AlreadyExists))
                        .meta(DiagnosticMeta {
                            http_status,
                            ..DiagnosticMeta::default()
                        }),
                    );
                    reply.events.push(failure(
                        OpenError::AlreadyExists,
                        key.as_ref().and_then(BoundKey::saved),
                    ));
                }
                (Some(_), Err(error)) => {
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::ERROR,
                            DiagnosticOp::CreateVault,
                            DiagnosticStage::PrewriteCheck,
                            DiagnosticOutcome::Failed,
                            op_id,
                        )
                        .reason(Some(reason_from_remote_error(error)))
                        .meta(DiagnosticMeta {
                            http_status,
                            ..DiagnosticMeta::default()
                        }),
                    );
                    reply.events.push(failure(
                        super::super::remote::open_error(error),
                        key.as_ref().and_then(BoundKey::saved),
                    ));
                }
                (None, _) => {
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::ERROR,
                            DiagnosticOp::CreateVault,
                            DiagnosticStage::PrewriteCheck,
                            DiagnosticOutcome::Failed,
                            op_id,
                        )
                        .reason(Some(DiagnosticReason::Unsupported))
                        .meta(DiagnosticMeta {
                            http_status,
                            ..DiagnosticMeta::default()
                        }),
                    );
                    reply.events.push(failure(
                        OpenError::Unsupported,
                        key.as_ref().and_then(BoundKey::saved),
                    ));
                }
            }
            state.connections.remote.finish_create_connection();
            self.release_access_refs(
                state,
                key.into_iter().map(|key| key.file.reference).collect(),
                &mut reply,
            );
            reply
        })
    }

    pub(in crate::session) fn report_remote_create_write(
        &self,
        token: Token,
        result: Result<(VaultSource, Option<RemoteVersion>), RemoteWriteError>,
        http_status: Option<u16>,
        _now_ms: u64,
    ) -> Reply {
        self.with(|state| {
            let mut reply = Reply::default();
            let Some(mut create) = state.creation.take_if(|create| {
                create.token == token
                    && create.epoch == state.epoch
                    && matches!(create.phase, Phase::WriteRemoteVault { claimed: true, .. })
            }) else {
                return reply;
            };
            state.tokens.remove(token);
            let op_id = create.op_id;
            let Phase::WriteRemoteVault {
                digest,
                ciphertext_hash,
                key,
                ..
            } = create.phase
            else {
                unreachable!()
            };
            let valid = create
                .remote
                .as_ref()
                .is_some_and(|remote| state.is_connection_kind_enabled(remote.kind));
            let result = result.and_then(|(source, version)| {
                let target = create
                    .remote
                    .as_ref()
                    .ok_or(RemoteWriteError::OutcomeUncertain)?;
                let matches = match &source {
                    VaultSource::WebDav {
                        connection_id,
                        remote_path,
                    } => {
                        target.kind == ConnectionKind::WebDav
                            && connection_id == &target.connection_id
                            && remote_path == &target.path
                    }
                    VaultSource::Dropbox {
                        connection_id,
                        path_display,
                        ..
                    } => {
                        target.kind == ConnectionKind::Dropbox
                            && connection_id == &target.connection_id
                            && path_display.eq_ignore_ascii_case(&target.path)
                    }
                    VaultSource::OneDrive {
                        connection_id,
                        path_display,
                        ..
                    } => {
                        target.kind == ConnectionKind::OneDrive
                            && connection_id == &target.connection_id
                            && path_display.eq_ignore_ascii_case(&target.path)
                    }
                    VaultSource::Local { .. } => false,
                };
                if matches {
                    Ok((source, version))
                } else {
                    Err(RemoteWriteError::OutcomeUncertain)
                }
            });
            if valid && let Ok((source, version)) = result {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::INFO,
                        DiagnosticOp::CreateVault,
                        DiagnosticStage::ExclusiveCreate,
                        DiagnosticOutcome::Succeeded,
                        op_id,
                    )
                    .meta(DiagnosticMeta {
                        http_status,
                        ..DiagnosticMeta::default()
                    }),
                );
                let next_token = state.tokens.issue(TokenOwner::Create);
                match self.queue_remote_create_read(state, next_token, source.clone()) {
                    Ok(remote_reply) => {
                        self.diagnostics.record(DiagnosticEvent::new(
                            DiagnosticLevel::INFO,
                            DiagnosticOp::CreateVault,
                            DiagnosticStage::Readback,
                            DiagnosticOutcome::Started,
                            op_id,
                        ));
                        reply.append(remote_reply);
                        create.token = next_token;
                        create.phase = Phase::ReadRemoteVault {
                            source,
                            version,
                            digest,
                            ciphertext_hash,
                            key,
                        };
                        state.creation = Some(create);
                        return reply;
                    }
                    Err(error) => {
                        self.diagnostics.record(
                            DiagnosticEvent::new(
                                DiagnosticLevel::ERROR,
                                DiagnosticOp::CreateVault,
                                DiagnosticStage::Readback,
                                DiagnosticOutcome::Failed,
                                op_id,
                            )
                            .reason(Some(reason_from_remote_error(error))),
                        );
                        state.tokens.remove(next_token);
                        reply.events.push(failure(
                            super::super::remote::open_error(error),
                            key.as_ref().and_then(BoundKey::saved),
                        ));
                    }
                }
            } else if valid {
                let (level, outcome, reason, error) =
                    match result.expect_err("failed remote create") {
                        RemoteWriteError::Conflict => (
                            DiagnosticLevel::WARN,
                            DiagnosticOutcome::Failed,
                            DiagnosticReason::AlreadyExists,
                            OpenError::AlreadyExists,
                        ),
                        RemoteWriteError::OutcomeUncertain => (
                            DiagnosticLevel::WARN,
                            DiagnosticOutcome::Uncertain,
                            DiagnosticReason::OutcomeUncertain,
                            OpenError::OutcomeUncertain,
                        ),
                        RemoteWriteError::Failed(error) => (
                            DiagnosticLevel::ERROR,
                            DiagnosticOutcome::Failed,
                            reason_from_remote_error(error),
                            super::super::remote::open_error(error),
                        ),
                    };
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        level,
                        DiagnosticOp::CreateVault,
                        DiagnosticStage::ExclusiveCreate,
                        outcome,
                        op_id,
                    )
                    .reason(Some(reason))
                    .meta(DiagnosticMeta {
                        http_status,
                        ..DiagnosticMeta::default()
                    }),
                );
                reply
                    .events
                    .push(failure(error, key.as_ref().and_then(BoundKey::saved)));
            }
            state.connections.remote.finish_create_connection();
            self.release_access_refs(
                state,
                key.into_iter().map(|key| key.file.reference).collect(),
                &mut reply,
            );
            reply
        })
    }

    pub(in crate::session) fn report_remote_create_read(
        &self,
        token: Token,
        source: VaultSource,
        result: Result<SourceRead, RemoteError>,
        http_status: Option<u16>,
        now_ms: u64,
    ) -> Reply {
        let mut reply = Reply::default();
        let work = self.with(|state| {
            let mut create = state.creation.take_if(|create| {
                create.token == token
                    && create.epoch == state.epoch
                    && matches!(create.phase, Phase::ReadRemoteVault { .. })
            })?;
            let op_id = create.op_id;
            let Phase::ReadRemoteVault {
                source: expected_source,
                version,
                digest,
                ciphertext_hash,
                key,
            } = create.phase
            else {
                unreachable!()
            };
            let enabled = create
                .remote
                .as_ref()
                .is_some_and(|remote| state.is_connection_kind_enabled(remote.kind));
            match result {
                Ok(read) if enabled && expected_source == source => {
                    create.phase = Phase::VerifyVault {
                        references: key
                            .as_ref()
                            .map(|key| key.file.reference.clone())
                            .into_iter()
                            .collect(),
                    };
                    state.creation = Some(create);
                    Some((
                        op_id,
                        VerifyRemoteVault {
                            source,
                            read,
                            digest,
                            ciphertext_hash,
                            version,
                            key,
                        },
                    ))
                }
                result => {
                    state.tokens.remove(token);
                    if enabled {
                        let (reason, error) = match result.err() {
                            Some(remote_error) => (
                                reason_from_remote_error(remote_error),
                                super::super::remote::open_error(remote_error),
                            ),
                            None => (
                                DiagnosticReason::OutcomeUncertain,
                                OpenError::OutcomeUncertain,
                            ),
                        };
                        self.diagnostics.record(
                            DiagnosticEvent::new(
                                DiagnosticLevel::ERROR,
                                DiagnosticOp::CreateVault,
                                DiagnosticStage::Readback,
                                DiagnosticOutcome::Failed,
                                op_id,
                            )
                            .reason(Some(reason))
                            .meta(DiagnosticMeta {
                                http_status,
                                ..DiagnosticMeta::default()
                            }),
                        );
                        reply
                            .events
                            .push(failure(error, key.as_ref().and_then(BoundKey::saved)));
                    }
                    state.connections.remote.finish_create_connection();
                    self.release_access_refs(
                        state,
                        key.into_iter().map(|key| key.file.reference).collect(),
                        &mut reply,
                    );
                    None
                }
            }
        });
        let Some((op_id, work)) = work else {
            return reply;
        };
        let verified = work.verify();
        let taken = self.with(|state| {
            let create = state.creation.take_if(|create| {
                create.token == token
                    && create.epoch == state.epoch
                    && matches!(create.phase, Phase::VerifyVault { .. })
            })?;
            state.tokens.remove(token);
            state.connections.remote.finish_create_connection();
            let enabled = create
                .remote
                .as_ref()
                .is_some_and(|remote| state.is_connection_kind_enabled(remote.kind));
            if enabled {
                Some((
                    state.epoch,
                    create.name,
                    create.remote.expect("remote creation destination"),
                ))
            } else {
                None
            }
        });
        let verify_failed_reason = verified.as_ref().err().copied().map(reason_from_open_error);
        let persisted = taken.map(|(observed_epoch, name, target)| {
            let unlocked_active = self.with(|state| state.unlocked.is_some());
            let _persist_guard = self.disk_persist_guard();
            let outcome = verified.and_then(|(minor, kdf)| {
                self.persist_remote_created_off_lock(
                    &name,
                    &target,
                    &work,
                    minor,
                    kdf,
                    now_ms,
                    !unlocked_active,
                )
                .map(|persisted| (persisted, minor, kdf))
            });
            (observed_epoch, outcome)
        });
        self.with(|state| {
            if let Some((observed_epoch, outcome)) = persisted {
                match outcome {
                    Ok(((record, released), minor, kdf)) => {
                        if !state.access.stopped && state.epoch == observed_epoch {
                            let vault_id = record.id.clone();
                            let fp = record.identity.as_ref().and_then(identity_fingerprint);
                            if state.unlocked.is_none() {
                                self.select(state, record, &mut reply);
                            }
                            self.diagnostics.record(
                                DiagnosticEvent::new(
                                    DiagnosticLevel::INFO,
                                    DiagnosticOp::CreateVault,
                                    DiagnosticStage::RustVerify,
                                    DiagnosticOutcome::Succeeded,
                                    op_id,
                                )
                                .vault(Some(vault_id))
                                .fingerprint(fp)
                                .meta(DiagnosticMeta {
                                    kdbx_minor: Some(minor),
                                    kdf: Some(kdf),
                                    has_key_file: Some(work.key.is_some()),
                                    ..DiagnosticMeta::default()
                                }),
                            );
                            reply.events.push(Event::Created);
                        }
                        self.release_access_refs(state, released, &mut reply);
                    }
                    Err(error) => {
                        if !state.access.stopped && state.epoch == observed_epoch {
                            let reason =
                                verify_failed_reason.unwrap_or(DiagnosticReason::RecentSaveFailed);
                            self.diagnostics.record(
                                DiagnosticEvent::new(
                                    DiagnosticLevel::ERROR,
                                    DiagnosticOp::CreateVault,
                                    DiagnosticStage::RustVerify,
                                    DiagnosticOutcome::Failed,
                                    op_id,
                                )
                                .reason(Some(reason)),
                            );
                            reply
                                .events
                                .push(failure(error, work.key.as_ref().and_then(BoundKey::saved)));
                        }
                    }
                }
            }
            self.release_access_refs(
                state,
                work.key.into_iter().map(|key| key.file.reference).collect(),
                &mut reply,
            );
        });
        reply
    }

    #[allow(clippy::too_many_arguments)]
    fn persist_remote_created_off_lock(
        &self,
        name: &str,
        target: &RemoteCreateDestination,
        work: &VerifyRemoteVault,
        minor: u16,
        kdf: kdbx::KdfKind,
        now_ms: u64,
        set_last_opened: bool,
    ) -> Result<(crate::recent::RecentVault, Vec<String>), OpenError> {
        let local = self.local_data.get().ok_or(OpenError::Io)?;
        let record = crate::recent::RecentVault {
            id: crate::recent::new_vault_id(),
            identity: work.read.file.identity.clone(),
            key_file: work.key.as_ref().map(|key| key.file.clone()),
            source: work.source.clone(),
            remote_version: work.read.remote_version.clone(),
            display_name: Some(name.to_owned()),
            file_name: Some(target.display_name.clone()),
            directory: target.folder_path.clone(),
            kdbx_minor: Some(minor),
            kdf: Some(kdf),
            unavailable_reason: None,
            last_opened_ms: Some(now_ms),
            read_only: work.read.file.writable == Some(false),
            quick_unlock: None,
        };
        let metadata = crate::remote::cache::CacheMetadata {
            vault_id: record.id.clone(),
            source: record.source.clone(),
            remote_version: record.remote_version.clone(),
            updated_at_ms: now_ms,
        };
        local
            .cache
            .put(&metadata, &work.read.file.bytes)
            .map_err(|_| OpenError::Io)?;
        let released = match self
            .recent()
            .ok_or(OpenError::Io)?
            .insert_entry(record.clone(), set_last_opened)
        {
            Ok(released) => released,
            Err(_) => {
                let _ = local.cache.remove_vault(&record.id);
                return Err(OpenError::Io);
            }
        };
        Ok((record, released))
    }
}
