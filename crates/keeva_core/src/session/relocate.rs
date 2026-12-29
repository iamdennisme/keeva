//! Four-step VaultRelocate transaction.
//!
//! 1. Validate target (reject empty, install directory, unwritable, or identical source).
//! 2. Write encrypted `.kdbx` bytes and record their SHA-256 digest.
//! 3. Read back full target bytes; verify KDBX header and exact SHA-256 match.
//! 4. Atomically update `RecentVault`, active unlocked target, and `last_local_vault_dir`.
//!
//! The original file is always preserved as a backup.

use super::*;
use crate::connections::ConnectionKind;
use crate::remote::{LocalDirError, RemoteError, RemoteVersion, VaultSource, provider};
use sha2::{Digest as _, Sha256};

/// Parsed bytes, remote version, and file identity downloaded during relocation.
pub type RelocateDownload = (
    Zeroizing<Vec<u8>>,
    Option<RemoteVersion>,
    Option<FileIdentity>,
);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RelocateError {
    NotFound,
    Busy,
    InstallDirectory,
    NotWritable,
    SameLocation,
    BackupConflict,
    InvalidPath,
    WriteFailed,
    VerifyFailed,
    HeaderInvalid,
    StorageFailed,
    Remote(RemoteError),
}

impl From<LocalDirError> for RelocateError {
    fn from(value: LocalDirError) -> Self {
        match value {
            LocalDirError::InstallDirectory => Self::InstallDirectory,
            LocalDirError::Empty | LocalDirError::ControlChars => Self::InvalidPath,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RelocateOutcome {
    pub vault_id: String,
    pub new_directory: String,
    pub new_file_name: Option<String>,
}

/// Pure, verifiable 4-step relocation plan bound to a vault snapshot.
#[derive(Clone)]
pub struct RelocateTransaction {
    pub vault_id: String,
    pub target_source: VaultSource,
    pub target_directory: String,
    pub target_file_name: Option<String>,
    pub target_identity: Option<FileIdentity>,
    pub target_remote_version: Option<RemoteVersion>,
    pub expected_sha256: [u8; 32],
}

impl std::fmt::Debug for RelocateTransaction {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("RelocateTransaction")
            .field("vault_id", &self.vault_id)
            .field("target_kind", &self.target_source.kind())
            .finish_non_exhaustive()
    }
}

impl RelocateTransaction {
    pub fn prepare(
        vault: &RecentVault,
        target_source: VaultSource,
        target_directory: String,
        target_file_name: Option<String>,
        target_writable: Option<bool>,
        forbidden_dirs: &[String],
        ciphertext: &[u8],
    ) -> Result<Self, RelocateError> {
        // Step 1: validate destination.
        if target_writable == Some(false) {
            return Err(RelocateError::NotWritable);
        }
        if matches!(target_source, VaultSource::Local { .. }) {
            crate::remote::validate_local_vault_dir(&target_directory, forbidden_dirs)?;
        } else if target_directory.trim().is_empty() {
            return Err(RelocateError::InvalidPath);
        }
        if same_source_location(
            &vault.source,
            &vault.directory,
            &target_source,
            &target_directory,
            target_file_name.as_deref(),
            vault.file_name.as_deref(),
        ) {
            return Err(RelocateError::SameLocation);
        }
        if ciphertext.is_empty() {
            return Err(RelocateError::HeaderInvalid);
        }
        Ok(Self {
            vault_id: vault.id.clone(),
            target_source,
            target_directory,
            target_file_name,
            target_identity: None,
            target_remote_version: None,
            expected_sha256: Sha256::digest(ciphertext).into(),
        })
    }

    /// Step 3: verify full readback matches both KDBX header and exact SHA-256 hash.
    pub fn verify_readback(&self, readback_bytes: &[u8]) -> Result<u16, RelocateError> {
        let actual: [u8; 32] = Sha256::digest(readback_bytes).into();
        if actual != self.expected_sha256 {
            return Err(RelocateError::VerifyFailed);
        }
        kdbx::inspect_header(readback_bytes).map_err(|_| RelocateError::HeaderInvalid)
    }
}

fn same_source_location(
    current_source: &VaultSource,
    current_dir: &str,
    target_source: &VaultSource,
    target_dir: &str,
    target_name: Option<&str>,
    current_name: Option<&str>,
) -> bool {
    match (current_source, target_source) {
        (VaultSource::Local { .. }, VaultSource::Local { .. }) => {
            !current_dir.is_empty()
                && current_dir.eq_ignore_ascii_case(target_dir)
                && current_name.is_some()
                && current_name == target_name
        }
        (
            VaultSource::WebDav {
                connection_id: a_conn,
                remote_path: a_path,
            },
            VaultSource::WebDav {
                connection_id: b_conn,
                remote_path: b_path,
            },
        ) => a_conn == b_conn && a_path == b_path,
        (
            VaultSource::Dropbox {
                connection_id: a_conn,
                path_display: a_path,
                ..
            },
            VaultSource::Dropbox {
                connection_id: b_conn,
                path_display: b_path,
                ..
            },
        )
        | (
            VaultSource::OneDrive {
                connection_id: a_conn,
                path_display: a_path,
                ..
            },
            VaultSource::OneDrive {
                connection_id: b_conn,
                path_display: b_path,
                ..
            },
        ) => a_conn == b_conn && a_path.eq_ignore_ascii_case(b_path),
        _ => false,
    }
}

impl Core {
    /// Snapshot a vault record for relocation (rejects busy save or dirty draft).
    pub fn vault_relocate_snapshot(
        &self,
        vault_id: &str,
    ) -> Result<crate::recent::RecentVault, RelocateError> {
        self.with(|state| {
            if state.save.pending.is_some() {
                return Err(RelocateError::Busy);
            }
            if state
                .access
                .target
                .as_ref()
                .is_some_and(|target| target.id == vault_id)
                && state
                    .unlocked
                    .as_ref()
                    .is_some_and(|u| u.drafts.has_dirty())
            {
                return Err(RelocateError::Busy);
            }
            self.recent()
                .and_then(|recent| recent.all_entries().into_iter().find(|v| v.id == vault_id))
                .ok_or(RelocateError::NotFound)
        })
    }

    /// Look up a connection record by ID for facade-driven remote operations.
    pub fn connection_record(&self, connection_id: &str) -> Option<ConnectionRecord> {
        self.connections()
            .and_then(|store| store.get(connection_id))
    }

    /// Build a remote create request via the `RemoteProvider` abstraction for Step 2.
    pub fn build_relocate_remote_create(
        &self,
        connection: &ConnectionRecord,
        secret_json: &[u8],
        remote_path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RelocateError> {
        let remote_provider = provider::provider_for(connection.kind);
        let plan = match connection.kind {
            ConnectionKind::WebDav => {
                let secret: crate::remote::WebDavSecret = serde_json::from_slice(secret_json)
                    .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
                remote_provider
                    .build_create_file(
                        connection,
                        provider::ProviderSecret::WebDav(&secret),
                        remote_path,
                        bytes,
                    )
                    .map_err(RelocateError::Remote)?
            }
            ConnectionKind::Dropbox | ConnectionKind::OneDrive => {
                let secret: crate::remote::OAuthSecret = serde_json::from_slice(secret_json)
                    .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
                remote_provider
                    .build_create_file(
                        connection,
                        provider::ProviderSecret::OAuth(&secret),
                        remote_path,
                        bytes,
                    )
                    .map_err(RelocateError::Remote)?
            }
        };
        match plan {
            provider::ProviderWritePlan::Single(req)
            | provider::ProviderWritePlan::SessionStart(req) => Ok(req),
        }
    }

    /// Execute a full remote create (1-step or 2-step upload session) for relocation Step 2.
    pub fn execute_relocate_remote_create(
        &self,
        connection: &ConnectionRecord,
        secret_json: &[u8],
        remote_path: &str,
        bytes: Zeroizing<Vec<u8>>,
        transport: &dyn crate::http::HttpTransport,
        clock: &dyn crate::Clock,
    ) -> Result<(VaultSource, Option<RemoteVersion>, Option<FileIdentity>), RelocateError> {
        let remote_provider = provider::provider_for(connection.kind);
        let plan = match connection.kind {
            ConnectionKind::WebDav => {
                let secret: crate::remote::WebDavSecret = serde_json::from_slice(secret_json)
                    .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
                remote_provider
                    .build_create_file(
                        connection,
                        provider::ProviderSecret::WebDav(&secret),
                        remote_path,
                        bytes.clone(),
                    )
                    .map_err(RelocateError::Remote)?
            }
            ConnectionKind::Dropbox | ConnectionKind::OneDrive => {
                let secret: crate::remote::OAuthSecret = serde_json::from_slice(secret_json)
                    .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
                remote_provider
                    .build_create_file(
                        connection,
                        provider::ProviderSecret::OAuth(&secret),
                        remote_path,
                        bytes.clone(),
                    )
                    .map_err(RelocateError::Remote)?
            }
        };
        let create_resp = match plan {
            provider::ProviderWritePlan::Single(req) => {
                let (resp, _) = crate::http::execute(req, transport, clock);
                resp.map_err(|_| RelocateError::WriteFailed)?
            }
            provider::ProviderWritePlan::SessionStart(start_req) => {
                let (start_resp, _) = crate::http::execute(start_req, transport, clock);
                let start_resp = start_resp.map_err(|_| RelocateError::WriteFailed)?;
                let upload_url =
                    remote_provider
                        .parse_upload_session(start_resp)
                        .map_err(|err| match err {
                            crate::remote::RemoteWriteError::Failed(remote) => {
                                RelocateError::Remote(remote)
                            }
                            _ => RelocateError::WriteFailed,
                        })?;
                let put_req = remote_provider
                    .build_upload_session_put(&upload_url, bytes)
                    .map_err(RelocateError::Remote)?;
                let (put_resp, _) = crate::http::execute(put_req, transport, clock);
                put_resp.map_err(|_| RelocateError::WriteFailed)?
            }
        };
        self.parse_relocate_remote_create_response(connection, remote_path, create_resp)
    }

    /// Build a remote download request via the `RemoteProvider` abstraction for Step 3 readback.
    pub fn build_relocate_remote_download(
        &self,
        connection: &ConnectionRecord,
        secret_json: &[u8],
        source: &VaultSource,
    ) -> Result<HttpRequest, RelocateError> {
        let remote_provider = provider::provider_for(connection.kind);
        match connection.kind {
            ConnectionKind::WebDav => {
                let secret: crate::remote::WebDavSecret = serde_json::from_slice(secret_json)
                    .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
                remote_provider
                    .build_download(
                        connection,
                        provider::ProviderSecret::WebDav(&secret),
                        source,
                        None,
                    )
                    .map_err(RelocateError::Remote)
            }
            ConnectionKind::Dropbox | ConnectionKind::OneDrive => {
                let secret: crate::remote::OAuthSecret = serde_json::from_slice(secret_json)
                    .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
                remote_provider
                    .build_download(
                        connection,
                        provider::ProviderSecret::OAuth(&secret),
                        source,
                        None,
                    )
                    .map_err(RelocateError::Remote)
            }
        }
    }

    /// Execute a full remote download (including OneDrive 2-step metadata eTag binding) for relocation.
    pub fn execute_relocate_remote_download(
        &self,
        connection: &ConnectionRecord,
        secret_json: &[u8],
        source: &VaultSource,
        transport: &dyn crate::http::HttpTransport,
        clock: &dyn crate::Clock,
    ) -> Result<RelocateDownload, RelocateError> {
        let remote_provider = provider::provider_for(connection.kind);
        let verified_version = if connection.kind == ConnectionKind::OneDrive {
            let secret: crate::remote::OAuthSecret = serde_json::from_slice(secret_json)
                .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
            let meta_req = remote_provider
                .build_metadata(connection, provider::ProviderSecret::OAuth(&secret), source)
                .map_err(RelocateError::Remote)?;
            let (meta_resp, _) = crate::http::execute(meta_req, transport, clock);
            let meta_resp = meta_resp.map_err(|_| RelocateError::VerifyFailed)?;
            let version = remote_provider
                .parse_metadata_version(connection, source, meta_resp)
                .map_err(RelocateError::Remote)?;
            Some(version)
        } else {
            None
        };
        let dl_req = self.build_relocate_remote_download(connection, secret_json, source)?;
        let (dl_resp, _) = crate::http::execute(dl_req, transport, clock);
        let dl_resp = dl_resp.map_err(|_| RelocateError::VerifyFailed)?;
        self.parse_relocate_remote_download_response_with_version(
            connection,
            source,
            verified_version,
            dl_resp,
        )
    }

    /// Parse a remote create response into `(VaultSource, Option<RemoteVersion>, Option<FileIdentity>)`.
    pub fn parse_relocate_remote_create_response(
        &self,
        connection: &ConnectionRecord,
        target_path: &str,
        response: crate::http::HttpResponse,
    ) -> Result<(VaultSource, Option<RemoteVersion>, Option<FileIdentity>), RelocateError> {
        let created = provider::provider_for(connection.kind)
            .parse_create_file(connection, target_path, response)
            .map_err(|err| match err {
                crate::remote::RemoteWriteError::Failed(remote)
                    if connection.kind != ConnectionKind::WebDav =>
                {
                    RelocateError::Remote(remote)
                }
                _ => RelocateError::WriteFailed,
            })?;
        Ok((created.source, created.version, created.identity))
    }

    /// Parse a remote download response into `(Zeroizing<Vec<u8>>, Option<RemoteVersion>, Option<FileIdentity>)`.
    pub fn parse_relocate_remote_download_response(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        response: crate::http::HttpResponse,
    ) -> Result<RelocateDownload, RelocateError> {
        self.parse_relocate_remote_download_response_with_version(
            connection, source, None, response,
        )
    }

    fn parse_relocate_remote_download_response_with_version(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        verified_version: Option<RemoteVersion>,
        response: crate::http::HttpResponse,
    ) -> Result<RelocateDownload, RelocateError> {
        let matches_kind = matches!(
            (connection.kind, source),
            (ConnectionKind::WebDav, VaultSource::WebDav { .. })
                | (ConnectionKind::Dropbox, VaultSource::Dropbox { .. })
                | (ConnectionKind::OneDrive, VaultSource::OneDrive { .. })
        );
        if !matches_kind {
            return Err(RelocateError::InvalidPath);
        }
        let read = provider::provider_for(connection.kind)
            .parse_download(connection, source, verified_version, response)
            .map_err(|err| {
                if connection.kind == ConnectionKind::WebDav {
                    RelocateError::VerifyFailed
                } else {
                    RelocateError::Remote(err)
                }
            })?;
        Ok((read.file.bytes, read.remote_version, read.file.identity))
    }

    /// Reject relocating a vault onto any configured backup file.
    pub fn check_relocate_backup_conflict(
        &self,
        _vault_id: &str,
        target_source: &VaultSource,
        target_directory: &str,
        target_file_name: Option<&str>,
        target_identity: Option<&FileIdentity>,
    ) -> Result<(), RelocateError> {
        let Some(backups) = self.backups() else {
            return Ok(());
        };
        for backup in backups.list() {
            if crate::backup::target_matches_vault_source(
                &backup.target,
                &backup.display_directory,
                &backup.file_name,
                backup.target.local_identity(),
                target_source,
                target_directory,
                target_file_name,
                target_identity,
            ) {
                return Err(RelocateError::BackupConflict);
            }
        }
        Ok(())
    }

    /// Execute Step 2 -> Step 3 -> Step 4 synchronously for caller-driven local/remote I/O.
    /// Original file is never deleted.
    pub fn commit_relocated_vault(
        &self,
        tx: RelocateTransaction,
        readback_bytes: &[u8],
    ) -> Result<(RelocateOutcome, Reply), RelocateError> {
        // Step 3: mandatory full readback header + SHA-256 verification.
        let minor = tx.verify_readback(readback_bytes)?;

        self.check_relocate_backup_conflict(
            &tx.vault_id,
            &tx.target_source,
            &tx.target_directory,
            tx.target_file_name.as_deref(),
            tx.target_identity.as_ref(),
        )?;

        // Check busy / dirty draft before committing.
        self.with(|state| {
            if state.save.pending.is_some() {
                return Err(RelocateError::Busy);
            }
            if state
                .access
                .target
                .as_ref()
                .is_some_and(|target| target.id == tx.vault_id)
                && state
                    .unlocked
                    .as_ref()
                    .is_some_and(|u| u.drafts.has_dirty())
            {
                return Err(RelocateError::Busy);
            }
            Ok(())
        })?;

        let recent = self.recent().ok_or(RelocateError::StorageFailed)?;
        let Some(mut record) = recent
            .all_entries()
            .into_iter()
            .find(|vault| vault.id == tx.vault_id)
        else {
            return Err(RelocateError::NotFound);
        };

        // Step 4: atomic metadata update; preserve original file as backup.
        record.source = tx.target_source.clone();
        record.directory = tx.target_directory.clone();
        if tx.target_file_name.is_some() {
            record.file_name = tx.target_file_name.clone();
        }
        record.identity = tx.target_identity.clone().or(record.identity);
        record.remote_version = tx.target_remote_version.clone();
        record.kdbx_minor = Some(minor);
        record.unavailable_reason = None;
        record.read_only = matches!(
            record.source,
            VaultSource::Dropbox { .. } | VaultSource::OneDrive { .. }
        ) && record.remote_version.is_none();

        let _persist_guard = self.disk_persist_guard();
        let released = recent
            .store_entry(record.clone(), false)
            .map_err(|_| RelocateError::StorageFailed)?;

        if record.source.local_reference().is_some() {
            self.record_last_local_vault_dir(&record.directory);
        }

        let mut reply = self.with(|state| {
            let mut reply = Reply::default();
            if state
                .access
                .target
                .as_ref()
                .is_some_and(|target| target.id == record.id)
            {
                state.access.target = Some(record.clone());
                state.access.source_mode = Some(crate::remote::SourceMode::Online);
                state.access.issue = None;
                if let Some(unlocked) = state.unlocked.as_mut() {
                    unlocked.source_mode = crate::remote::SourceMode::Online;
                    if record.read_only {
                        unlocked.draft_auth = None;
                    } else if let Some(auth) = unlocked.draft_auth.as_mut() {
                        auth.relocate_to(record.identity.clone(), record.remote_version.clone());
                    }
                }
            }
            self.release_access_refs(state, released, &mut reply);
            reply.events.push(Event::AccessChanged);
            reply
        });
        self.autofill_session_changed(&mut reply);

        Ok((
            RelocateOutcome {
                vault_id: record.id,
                new_directory: record.directory,
                new_file_name: record.file_name,
            },
            reply,
        ))
    }

    /// Build a `PickSaveFile` effect pre-filled with the vault's suggested name and effective local dir.
    pub fn begin_relocate_local_pick(&self, vault_id: &str) -> Result<Reply, RelocateError> {
        let Some(record) = self
            .recent()
            .and_then(|recent| recent.all_entries().into_iter().find(|v| v.id == vault_id))
        else {
            return Err(RelocateError::NotFound);
        };
        let suggested_name = record
            .file_name
            .clone()
            .or_else(|| {
                record
                    .display_name
                    .clone()
                    .map(|name| format!("{name}.kdbx"))
            })
            .unwrap_or_else(|| "Vault.kdbx".into());
        let initial_directory = self.effective_local_vault_dir();
        Ok(self.with(|state| {
            let token = state.tokens.issue(TokenOwner::Create);
            Reply {
                http_tasks: Vec::new(),
                effects: vec![Effect::PickSaveFile {
                    token,
                    suggested_name,
                    extensions: vec!["kdbx".into()],
                    initial_directory,
                }],
                events: Vec::new(),
            }
        }))
    }

    /// Check provider kind validity for remote relocation destinations.
    pub fn validate_remote_relocate_destination(
        &self,
        connection_id: &str,
        folder_path: &str,
        file_name: &str,
    ) -> Result<(ConnectionKind, String), RelocateError> {
        let destination = self
            .prepare_remote_create_destination(connection_id, folder_path, file_name)
            .map_err(RelocateError::Remote)?;
        Ok((destination.kind, destination.path))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::session::tests::fixture;

    fn local_vault(id: &str, dir: &str, name: &str) -> RecentVault {
        RecentVault {
            id: id.into(),
            identity: Some(FileIdentity {
                scope: "vol".into(),
                value: "orig-file".into(),
            }),
            key_file: None,
            source: VaultSource::Local {
                reference: "orig-ref".into(),
            },
            remote_version: None,
            display_name: Some("Synthetic".into()),
            file_name: Some(name.into()),
            directory: dir.into(),
            kdbx_minor: Some(1),
            kdf: Some(crate::KdfKind::AesKdf),
            unavailable_reason: None,
            last_opened_ms: Some(1),
            read_only: false,
            quick_unlock: None,
        }
    }

    #[test]
    fn relocate_rejects_install_dir_not_writable_and_same_location() {
        let forbidden = vec![
            "/Applications/Keeva.app".to_owned(),
            "C:\\Program Files\\Keeva".to_owned(),
        ];
        let vault = local_vault("v1", "/Users/test/Documents/Keeva", "Main.kdbx");
        let bytes = fixture();

        assert_eq!(
            RelocateTransaction::prepare(
                &vault,
                VaultSource::Local {
                    reference: "new-ref".into()
                },
                "/Applications/Keeva.app/Contents/MacOS".into(),
                Some("Main.kdbx".into()),
                Some(true),
                &forbidden,
                &bytes,
            )
            .unwrap_err(),
            RelocateError::InstallDirectory
        );

        assert_eq!(
            RelocateTransaction::prepare(
                &vault,
                VaultSource::Local {
                    reference: "new-ref".into()
                },
                "C:\\Program Files\\Keeva\\Data".into(),
                Some("Main.kdbx".into()),
                Some(true),
                &forbidden,
                &bytes,
            )
            .unwrap_err(),
            RelocateError::InstallDirectory
        );

        assert_eq!(
            RelocateTransaction::prepare(
                &vault,
                VaultSource::Local {
                    reference: "new-ref".into()
                },
                "/Users/test/Safe".into(),
                Some("Main.kdbx".into()),
                Some(false),
                &forbidden,
                &bytes,
            )
            .unwrap_err(),
            RelocateError::NotWritable
        );

        assert_eq!(
            RelocateTransaction::prepare(
                &vault,
                VaultSource::Local {
                    reference: "new-ref".into()
                },
                "/Users/test/Documents/Keeva".into(),
                Some("Main.kdbx".into()),
                Some(true),
                &forbidden,
                &bytes,
            )
            .unwrap_err(),
            RelocateError::SameLocation
        );
    }

    #[test]
    fn relocate_verifies_readback_hash_and_commits_without_losing_original_on_mismatch() {
        let core = Core::with_config(CoreConfig {
            dropbox_client_id: None,
            default_local_vault_dir: Some("/Users/test/Documents/Keeva".into()),
            forbidden_vault_dirs: vec!["/Applications/Keeva.app".into()],
            ..CoreConfig::default()
        });
        core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        let vault = local_vault("v1", "/Users/test/Documents/Keeva", "Main.kdbx");
        core.recent()
            .unwrap()
            .store_entry(vault.clone(), true)
            .unwrap();
        core.with(|s| s.access.target = Some(vault.clone()));

        let bytes = fixture();
        let tx = RelocateTransaction::prepare(
            &vault,
            VaultSource::Local {
                reference: "moved-ref".into(),
            },
            "/Users/test/CloudSync".into(),
            Some("Main.kdbx".into()),
            Some(true),
            core.forbidden_vault_dirs(),
            &bytes,
        )
        .unwrap();

        // Step 3 mismatch must fail and leave original vault untouched.
        let mut corrupted = bytes.clone();
        corrupted[0] ^= 0xFF;
        assert_eq!(
            core.commit_relocated_vault(tx.clone(), &corrupted)
                .unwrap_err(),
            RelocateError::VerifyFailed
        );
        assert_eq!(
            core.recent().unwrap().list()[0].directory,
            "/Users/test/Documents/Keeva"
        );

        // Matching readback commits atomically and updates last_local_vault_dir.
        let (outcome, reply) = core.commit_relocated_vault(tx, &bytes).unwrap();
        assert_eq!(outcome.vault_id, "v1");
        assert_eq!(outcome.new_directory, "/Users/test/CloudSync");
        assert!(reply.events.contains(&Event::AccessChanged));
        assert_eq!(
            core.recent().unwrap().list()[0].directory,
            "/Users/test/CloudSync"
        );
        assert_eq!(
            core.settings().last_local_vault_dir.as_deref(),
            Some("/Users/test/CloudSync")
        );
    }

    #[test]
    fn begin_relocate_local_pick_uses_effective_local_vault_dir() {
        let core = Core::with_config(CoreConfig {
            dropbox_client_id: None,
            default_local_vault_dir: Some("/Users/test/Documents/Keeva".into()),
            forbidden_vault_dirs: vec![],
            ..CoreConfig::default()
        });
        core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        let vault = local_vault("v1", "/Users/test/Documents/Keeva", "Main.kdbx");
        core.recent().unwrap().store_entry(vault, true).unwrap();

        let reply = core.begin_relocate_local_pick("v1").unwrap();
        assert!(matches!(
            reply.effects.as_slice(),
            [Effect::PickSaveFile {
                suggested_name,
                initial_directory: Some(dir),
                ..
            }] if suggested_name == "Main.kdbx" && dir == "/Users/test/Documents/Keeva"
        ));
    }

    #[test]
    fn commit_relocated_vault_keeps_webdav_writable_without_etag_and_marks_oauth_read_only() {
        let dir = tempfile::tempdir().unwrap();
        let bytes = fixture();
        let core = Core::new();
        core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        crate::session::tests::unlock_fixture(
            &core,
            dir.path(),
            &bytes,
            crate::session::tests::PASSWORD,
            0,
        );
        let orig = core.access_view().target.unwrap();
        let recent_orig = core.recent().unwrap().all_entries().remove(0);

        let webdav_tx = RelocateTransaction::prepare(
            &recent_orig,
            VaultSource::WebDav {
                connection_id: "conn-dav".into(),
                remote_path: "/dav/Moved.kdbx".into(),
            },
            "/dav/".into(),
            Some("Moved.kdbx".into()),
            Some(true),
            core.forbidden_vault_dirs(),
            &bytes,
        )
        .unwrap();
        let _ = core.commit_relocated_vault(webdav_tx, &bytes).unwrap();
        let after_dav = core.recent().unwrap().all_entries().remove(0);
        assert!(!after_dav.read_only);
        assert!(core.with(|s| s.unlocked.as_ref().unwrap().draft_auth.is_some()));
        assert!(core.workspace_start(1).unwrap().weak_remote_version);

        let dropbox_tx = RelocateTransaction::prepare(
            &after_dav,
            VaultSource::Dropbox {
                connection_id: "conn-dbx".into(),
                file_id: "id:moved".into(),
                path_display: "/Moved.kdbx".into(),
            },
            "/".into(),
            Some("Moved.kdbx".into()),
            Some(true),
            core.forbidden_vault_dirs(),
            &bytes,
        )
        .unwrap();
        let _ = core.commit_relocated_vault(dropbox_tx, &bytes).unwrap();
        let after_dbx = core.recent().unwrap().all_entries().remove(0);
        assert!(after_dbx.read_only);
        assert!(core.with(|s| s.unlocked.as_ref().unwrap().draft_auth.is_none()));
        assert_ne!(after_dbx.id, "");
        assert_eq!(orig.id, after_dbx.id);
    }

    #[test]
    fn remote_relocate_root_folder_normalizes_and_validates() {
        let core = Core::with_config(CoreConfig {
            dropbox_client_id: Some("synthetic-dbx-id".into()),
            onedrive_client_id: Some("synthetic-od-id".into()),
            ..CoreConfig::default()
        });
        core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        let local = core.local_data.get().unwrap();
        local
            .connections
            .upsert(ConnectionRecord::dropbox(
                "conn-dbx-root".into(),
                "Dropbox".into(),
                "acct-1".into(),
                None,
                "remote-connection-v1:conn-dbx-root".into(),
            ))
            .unwrap();
        local
            .connections
            .upsert(ConnectionRecord::onedrive(
                "conn-od-root".into(),
                "OneDrive".into(),
                "acct-1".into(),
                "drive-1".into(),
                None,
                "remote-connection-v1:conn-od-root".into(),
            ))
            .unwrap();
        for (conn_id, expected_path) in [
            ("conn-dbx-root", "/Vault.kdbx"),
            ("conn-od-root", "/Vault.kdbx"),
        ] {
            let (_, path) = core
                .validate_remote_relocate_destination(conn_id, "", "Vault.kdbx")
                .unwrap();
            assert_eq!(path, expected_path);
            let (_, path_slash) = core
                .validate_remote_relocate_destination(conn_id, "/", "Vault.kdbx")
                .unwrap();
            assert_eq!(path_slash, expected_path);
        }
    }

    #[test]
    fn check_relocate_backup_conflict_detects_other_vault_backup() {
        let core = Core::new();
        core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        core.backups()
            .unwrap()
            .upsert(crate::backup::VaultBackupRecord {
                vault_id: "v-other".into(),
                target: crate::backup::BackupTarget::Local {
                    reference: "backup-other".into(),
                    identity: Some(FileIdentity {
                        scope: "vol".into(),
                        value: "ino-99".into(),
                    }),
                },
                display_directory: "/tmp/backups".into(),
                file_name: "Other.backup.kdbx".into(),
                status: crate::backup::BackupPersistedStatus::Synced,
                last_backed_up_ms: Some(1),
                last_backed_up_sha256: None,
                pending_primary_sha256: None,
            })
            .unwrap();
        let err = core.check_relocate_backup_conflict(
            "v-moving",
            &VaultSource::Local {
                reference: "dest".into(),
            },
            "/tmp/backups",
            Some("Other.backup.kdbx"),
            Some(&FileIdentity {
                scope: "vol".into(),
                value: "ino-99".into(),
            }),
        );
        assert_eq!(err, Err(RelocateError::BackupConflict));
    }
}
