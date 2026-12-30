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
use crate::diagnostics::{
    DiagnosticEvent, DiagnosticLevel, DiagnosticOp, DiagnosticOutcome, DiagnosticReason,
    DiagnosticStage, reason_from_keychain_error, reason_from_remote_error,
};
use crate::remote::{LocalDirError, RemoteError, RemoteVersion, VaultSource, provider};
use sha2::{Digest as _, Sha256};

struct RelocateRefreshGuard<'a> {
    core: &'a Core,
    connection_id: String,
    released: bool,
}

impl Drop for RelocateRefreshGuard<'_> {
    fn drop(&mut self) {
        if !self.released {
            self.core.with(|state| {
                state
                    .connections
                    .remote
                    .relocate_refreshes
                    .remove(&self.connection_id);
            });
        }
    }
}

/// Parsed bytes, remote version, and file identity downloaded during relocation.
pub type RelocateDownload = (
    Zeroizing<Vec<u8>>,
    Option<RemoteVersion>,
    Option<FileIdentity>,
);

/// Callback persisting rotated OAuth credentials into SecureStore during relocation.
pub type RelocateSecretPersister<'a> = dyn FnMut(&str, &[u8]) -> Result<(), KeychainError> + 'a;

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
            if self.sensitive_settings_locked_in(state) || state.save.pending.is_some() {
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

    fn record_relocate_retry_unauthorized(&self, detail: Option<SystemErrorDetail>) {
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::WARN,
                DiagnosticOp::RemoteRefresh,
                DiagnosticStage::RustVerify,
                DiagnosticOutcome::Failed,
                self.diagnostics.next_op_id(),
            )
            .reason(Some(DiagnosticReason::RemoteRetryUnauthorized))
            .system_error(detail),
        );
    }

    fn refresh_relocate_oauth_secret(
        &self,
        connection: &ConnectionRecord,
        secret_json: &mut Zeroizing<Vec<u8>>,
        transport: &dyn crate::http::HttpTransport,
        clock: &dyn crate::Clock,
        persist_secret: &mut RelocateSecretPersister<'_>,
    ) -> Result<(), RelocateError> {
        let previous: crate::remote::OAuthSecret = serde_json::from_slice(secret_json)
            .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
        let oauth = connection
            .kind
            .oauth_provider()
            .ok_or(RelocateError::Remote(RemoteError::Unsupported))?;
        enum Prep {
            Reuse(Zeroizing<Vec<u8>>),
            Run {
                client_id: String,
                request: HttpRequest,
                op_id: u64,
                epoch: u64,
            },
        }
        let prep = self.with(|state| {
            if state.access.stopped {
                return Err(RelocateError::Remote(RemoteError::NotStarted));
            }
            if state.connection_credentials_busy(&connection.connection_id)
                || state
                    .connections
                    .remote
                    .has_refresh(&connection.connection_id)
                || state
                    .connections
                    .remote
                    .relocate_refreshes
                    .contains(&connection.connection_id)
            {
                return Err(RelocateError::Busy);
            }
            let Some(client_id) = state.oauth_client_id(oauth).map(str::to_owned) else {
                return Err(RelocateError::Remote(oauth.not_configured_error()));
            };
            if let Some(cached) = state
                .connections
                .remote
                .cached_refreshed_secret(&connection.connection_id, &previous.access_token)
            {
                let bytes = serde_json::to_vec(&cached)
                    .map(Zeroizing::new)
                    .map_err(|_| RelocateError::Remote(RemoteError::AuthExpired))?;
                return Ok(Prep::Reuse(bytes));
            }
            let request = provider::provider_for(connection.kind)
                .build_refresh(&client_id, &previous)
                .map_err(RelocateError::Remote)?;
            let op_id = self.diagnostics.next_op_id();
            self.diagnostics.record(DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                DiagnosticOp::RemoteRefresh,
                DiagnosticStage::Request,
                DiagnosticOutcome::Started,
                op_id,
            ));
            state
                .connections
                .remote
                .relocate_refreshes
                .insert(connection.connection_id.clone());
            Ok(Prep::Run {
                client_id,
                request,
                op_id,
                epoch: state.epoch,
            })
        })?;
        let (client_id, request, op_id, epoch) = match prep {
            Prep::Reuse(bytes) => {
                *secret_json = bytes;
                return Ok(());
            }
            Prep::Run {
                client_id,
                request,
                op_id,
                epoch,
            } => (client_id, request, op_id, epoch),
        };
        let mut guard = RelocateRefreshGuard {
            core: self,
            connection_id: connection.connection_id.clone(),
            released: false,
        };
        let (resp, detail) = crate::http::execute(request, transport, clock);
        let resp = match resp {
            Ok(resp) => resp,
            Err(http_err) => {
                let remote_err = super::remote::transport_error(http_err);
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        DiagnosticOp::RemoteRefresh,
                        DiagnosticStage::RustVerify,
                        DiagnosticOutcome::Failed,
                        op_id,
                    )
                    .reason(Some(reason_from_remote_error(remote_err)))
                    .system_error(detail),
                );
                return Err(RelocateError::Remote(remote_err));
            }
        };
        let (new_secret, account_id) = match provider::provider_for(connection.kind).parse_refresh(
            resp,
            clock.wall_ms(),
            &previous,
        ) {
            Ok(tokens) => tokens,
            Err(err) => {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        DiagnosticOp::RemoteRefresh,
                        DiagnosticStage::RustVerify,
                        DiagnosticOutcome::Failed,
                        op_id,
                    )
                    .reason(Some(reason_from_remote_error(err)))
                    .system_error(detail),
                );
                return Err(RelocateError::Remote(err));
            }
        };
        if account_id
            .as_deref()
            .is_some_and(|acct| Some(acct) != connection.oauth_account_id())
        {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::WARN,
                    DiagnosticOp::RemoteRefresh,
                    DiagnosticStage::RustVerify,
                    DiagnosticOutcome::Failed,
                    op_id,
                )
                .reason(Some(reason_from_remote_error(RemoteError::AuthExpired)))
                .system_error(detail),
            );
            return Err(RelocateError::Remote(RemoteError::AuthExpired));
        }
        let new_secret_bytes = serde_json::to_vec(&new_secret)
            .map(Zeroizing::new)
            .map_err(|_| {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        DiagnosticOp::RemoteRefresh,
                        DiagnosticStage::RustVerify,
                        DiagnosticOutcome::Failed,
                        op_id,
                    )
                    .reason(Some(reason_from_remote_error(RemoteError::AuthExpired)))
                    .system_error(detail),
                );
                RelocateError::Remote(RemoteError::AuthExpired)
            })?;
        let still_enabled = self.with(|state| {
            !state.access.stopped && state.oauth_client_id(oauth) == Some(client_id.as_str())
        });
        if !still_enabled {
            return Err(RelocateError::Remote(RemoteError::AuthExpired));
        }
        if let Err(keychain_err) = persist_secret(&connection.keychain_account, &new_secret_bytes) {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::WARN,
                    DiagnosticOp::RemoteRefresh,
                    DiagnosticStage::OsOutcome,
                    DiagnosticOutcome::Failed,
                    op_id,
                )
                .reason(Some(reason_from_keychain_error(keychain_err))),
            );
            return Err(RelocateError::Remote(RemoteError::AuthExpired));
        }
        self.with(|state| {
            state
                .connections
                .remote
                .relocate_refreshes
                .remove(&guard.connection_id);
            guard.released = true;
            if !state.access.stopped
                && state.oauth_client_id(oauth) == Some(client_id.as_str())
                && state.epoch == epoch
            {
                let _ = state
                    .connections
                    .remote
                    .store_refreshed_credential(connection.connection_id.clone(), new_secret);
            }
            self.diagnostics.record(DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                DiagnosticOp::RemoteRefresh,
                DiagnosticStage::OsOutcome,
                DiagnosticOutcome::Succeeded,
                op_id,
            ));
        });
        *secret_json = new_secret_bytes;
        Ok(())
    }

    /// Execute a full remote create (1-step or 2-step upload session) for relocation Step 2.
    #[allow(clippy::too_many_arguments)]
    pub fn execute_relocate_remote_create(
        &self,
        connection: &ConnectionRecord,
        secret_json: &mut Zeroizing<Vec<u8>>,
        remote_path: &str,
        bytes: Zeroizing<Vec<u8>>,
        transport: &dyn crate::http::HttpTransport,
        clock: &dyn crate::Clock,
        persist_secret: &mut RelocateSecretPersister<'_>,
    ) -> Result<(VaultSource, Option<RemoteVersion>, Option<FileIdentity>), RelocateError> {
        let remote_provider = provider::provider_for(connection.kind);
        let mut retried = false;
        let create_resp = loop {
            let plan = match connection.kind {
                ConnectionKind::WebDav => {
                    let secret: crate::remote::WebDavSecret =
                        serde_json::from_slice(secret_json)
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
            match plan {
                provider::ProviderWritePlan::Single(req) => {
                    let (resp, detail) = crate::http::execute(req, transport, clock);
                    let resp = resp.map_err(|_| RelocateError::WriteFailed)?;
                    if connection.kind.oauth_provider().is_some() && resp.status == 401 {
                        if !retried {
                            self.refresh_relocate_oauth_secret(
                                connection,
                                secret_json,
                                transport,
                                clock,
                                persist_secret,
                            )?;
                            retried = true;
                            continue;
                        }
                        self.record_relocate_retry_unauthorized(detail);
                    }
                    break resp;
                }
                provider::ProviderWritePlan::SessionStart(start_req) => {
                    let (start_resp, detail) = crate::http::execute(start_req, transport, clock);
                    let start_resp = start_resp.map_err(|_| RelocateError::WriteFailed)?;
                    if connection.kind.oauth_provider().is_some() && start_resp.status == 401 {
                        if !retried {
                            self.refresh_relocate_oauth_secret(
                                connection,
                                secret_json,
                                transport,
                                clock,
                                persist_secret,
                            )?;
                            retried = true;
                            continue;
                        }
                        self.record_relocate_retry_unauthorized(detail);
                    }
                    let upload_url = remote_provider.parse_upload_session(start_resp).map_err(
                        |err| match err {
                            crate::remote::RemoteWriteError::Failed(remote) => {
                                RelocateError::Remote(remote)
                            }
                            _ => RelocateError::WriteFailed,
                        },
                    )?;
                    let put_req = remote_provider
                        .build_upload_session_put(&upload_url, bytes)
                        .map_err(RelocateError::Remote)?;
                    let (put_resp, _) = crate::http::execute(put_req, transport, clock);
                    break put_resp.map_err(|_| RelocateError::WriteFailed)?;
                }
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
        secret_json: &mut Zeroizing<Vec<u8>>,
        source: &VaultSource,
        transport: &dyn crate::http::HttpTransport,
        clock: &dyn crate::Clock,
        persist_secret: &mut RelocateSecretPersister<'_>,
    ) -> Result<RelocateDownload, RelocateError> {
        let remote_provider = provider::provider_for(connection.kind);
        let mut retried = false;
        let verified_version = if connection.kind == ConnectionKind::OneDrive {
            let meta_resp = loop {
                let secret: crate::remote::OAuthSecret = serde_json::from_slice(secret_json)
                    .map_err(|_| RelocateError::Remote(RemoteError::Keychain))?;
                let meta_req = remote_provider
                    .build_metadata(connection, provider::ProviderSecret::OAuth(&secret), source)
                    .map_err(RelocateError::Remote)?;
                let (meta_resp, detail) = crate::http::execute(meta_req, transport, clock);
                let meta_resp = meta_resp.map_err(|_| RelocateError::VerifyFailed)?;
                if meta_resp.status == 401 {
                    if !retried {
                        self.refresh_relocate_oauth_secret(
                            connection,
                            secret_json,
                            transport,
                            clock,
                            persist_secret,
                        )?;
                        retried = true;
                        continue;
                    }
                    self.record_relocate_retry_unauthorized(detail);
                }
                break meta_resp;
            };
            let version = remote_provider
                .parse_metadata_version(connection, source, meta_resp)
                .map_err(RelocateError::Remote)?;
            Some(version)
        } else {
            None
        };
        let dl_resp = loop {
            let dl_req = self.build_relocate_remote_download(connection, secret_json, source)?;
            let (dl_resp, detail) = crate::http::execute(dl_req, transport, clock);
            let dl_resp = dl_resp.map_err(|_| RelocateError::VerifyFailed)?;
            if connection.kind.oauth_provider().is_some() && dl_resp.status == 401 {
                if !retried {
                    self.refresh_relocate_oauth_secret(
                        connection,
                        secret_json,
                        transport,
                        clock,
                        persist_secret,
                    )?;
                    retried = true;
                    continue;
                }
                self.record_relocate_retry_unauthorized(detail);
            }
            break dl_resp;
        };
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

        // Check locked / busy / dirty draft before committing.
        self.with(|state| {
            if self.sensitive_settings_locked_in(state) || state.save.pending.is_some() {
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
        if self.sensitive_settings_locked() {
            return Err(RelocateError::Busy);
        }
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

        // Locked state blocks committing relocation.
        assert_eq!(
            core.commit_relocated_vault(tx.clone(), &bytes).unwrap_err(),
            RelocateError::Busy
        );

        let dir = tempfile::tempdir().unwrap();
        crate::session::tests::unlock_fixture(
            &core,
            dir.path(),
            &bytes,
            crate::session::tests::PASSWORD,
            0,
        );
        core.with(|s| s.access.target = Some(vault.clone()));

        // Step 3 mismatch must fail and leave original vault untouched.
        let mut corrupted = bytes.clone();
        corrupted[0] ^= 0xFF;
        assert_eq!(
            core.commit_relocated_vault(tx.clone(), &corrupted)
                .unwrap_err(),
            RelocateError::VerifyFailed
        );
        assert_eq!(
            core.recent()
                .unwrap()
                .list()
                .iter()
                .find(|v| v.id == "v1")
                .unwrap()
                .directory,
            "/Users/test/Documents/Keeva"
        );

        // Matching readback commits atomically and updates last_local_vault_dir.
        let (outcome, reply) = core.commit_relocated_vault(tx, &bytes).unwrap();
        assert_eq!(outcome.vault_id, "v1");
        assert_eq!(outcome.new_directory, "/Users/test/CloudSync");
        assert!(reply.events.contains(&Event::AccessChanged));
        assert_eq!(
            core.recent()
                .unwrap()
                .list()
                .iter()
                .find(|v| v.id == "v1")
                .unwrap()
                .directory,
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

        assert_eq!(
            core.begin_relocate_local_pick("v1").unwrap_err(),
            RelocateError::Busy
        );

        let dir = tempfile::tempdir().unwrap();
        crate::session::tests::unlock_fixture(
            &core,
            dir.path(),
            &fixture(),
            crate::session::tests::PASSWORD,
            0,
        );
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

    struct ScriptedTransport {
        responses: std::sync::Mutex<
            std::collections::VecDeque<Result<crate::http::HttpResponse, crate::http::HttpError>>,
        >,
        requests: std::sync::Mutex<Vec<(String, Option<String>)>>,
    }

    impl ScriptedTransport {
        fn new(responses: Vec<Result<crate::http::HttpResponse, crate::http::HttpError>>) -> Self {
            Self {
                responses: std::sync::Mutex::new(responses.into()),
                requests: std::sync::Mutex::new(Vec::new()),
            }
        }

        fn recorded(&self) -> Vec<(String, Option<String>)> {
            self.requests.lock().unwrap().clone()
        }
    }

    impl crate::http::HttpTransport for ScriptedTransport {
        fn send_once(
            &self,
            req: &crate::http::HttpWireRequest<'_>,
        ) -> Result<crate::http::HttpWireResponse, crate::http::HttpWireFailure> {
            let auth = req
                .headers
                .iter()
                .find(|(name, _)| name.eq_ignore_ascii_case("authorization"))
                .map(|(_, value)| value.as_str().to_owned());
            self.requests
                .lock()
                .unwrap()
                .push((req.url.to_owned(), auth));
            let resp = self
                .responses
                .lock()
                .unwrap()
                .pop_front()
                .expect("scripted HTTP response")
                .map_err(|kind| crate::http::HttpWireFailure::BeforeSend { kind, detail: None })?;
            Ok(crate::http::HttpWireResponse {
                status: resp.status,
                headers: resp
                    .headers
                    .into_iter()
                    .map(|h| (h.name, Zeroizing::new(h.value.as_bytes().to_vec())))
                    .collect(),
                body: Box::new(crate::http::SliceWireBody::new(resp.body)),
            })
        }
    }

    struct FixedClock(u64);

    impl crate::Clock for FixedClock {
        fn wall_ms(&self) -> u64 {
            self.0
        }

        fn monotonic_ms(&self) -> u64 {
            self.0
        }
    }

    fn http_resp(
        status: u16,
        headers: Vec<(&str, &str)>,
        body: &[u8],
    ) -> crate::http::HttpResponse {
        crate::http::HttpResponse {
            status,
            headers: headers
                .into_iter()
                .map(|(name, value)| crate::http::HttpHeader {
                    name: name.into(),
                    value: Zeroizing::new(value.into()),
                })
                .collect(),
            body: Zeroizing::new(body.to_vec()),
        }
    }

    fn oauth_core() -> Core {
        let core = Core::with_config(CoreConfig {
            dropbox_client_id: Some("synthetic-dbx-id".into()),
            onedrive_client_id: Some("synthetic-od-id".into()),
            ..CoreConfig::default()
        });
        core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        core
    }

    fn onedrive_conn(id: &str) -> ConnectionRecord {
        ConnectionRecord::onedrive(
            id.into(),
            "OneDrive".into(),
            "acct-od".into(),
            "drive-1".into(),
            None,
            format!("remote-connection-v1:{id}"),
        )
    }

    fn dropbox_conn(id: &str) -> ConnectionRecord {
        ConnectionRecord::dropbox(
            id.into(),
            "Dropbox".into(),
            "acct-dbx".into(),
            None,
            format!("remote-connection-v1:{id}"),
        )
    }

    fn secret_json(access: &str, refresh: &str) -> Zeroizing<Vec<u8>> {
        let secret = crate::remote::OAuthSecret {
            access_token: Zeroizing::new(access.into()),
            refresh_token: Zeroizing::new(refresh.into()),
            expires_at_ms: 1_000,
        };
        Zeroizing::new(serde_json::to_vec(&secret).unwrap())
    }

    #[test]
    fn onedrive_relocate_create_refreshes_persists_retries_and_reuses_token_on_readback() {
        let core = oauth_core();
        let conn = onedrive_conn("conn-od");
        let mut secret = secret_json("old-access", "old-refresh");
        let payload = Zeroizing::new(fixture());
        let transport = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":3600,"access_token":"new-access","refresh_token":"new-refresh"}"#,
            )),
            Ok(http_resp(
                200,
                vec![],
                br#"{"uploadUrl":"https://sn3302.up.1drv.com/up/synthetic-session"}"#,
            )),
            Ok(http_resp(
                201,
                vec![],
                br#"{"id":"ITEM!1","name":"Vault.kdbx","eTag":"\"etag-1\""}"#,
            )),
            Ok(http_resp(
                200,
                vec![],
                format!(
                    r#"{{"id":"ITEM!1","eTag":"\"etag-1\"","size":{},"file":{{}}}}"#,
                    payload.len()
                )
                .as_bytes(),
            )),
            Ok(http_resp(200, vec![], &payload)),
        ]);
        let persisted: std::cell::RefCell<Vec<(String, crate::remote::OAuthSecret)>> =
            std::cell::RefCell::new(Vec::new());
        let mut persist = |account: &str, bytes: &[u8]| {
            let parsed: crate::remote::OAuthSecret = serde_json::from_slice(bytes).unwrap();
            persisted.borrow_mut().push((account.to_owned(), parsed));
            Ok(())
        };
        let clock = FixedClock(10_000);
        let (source, version, _) = core
            .execute_relocate_remote_create(
                &conn,
                &mut secret,
                "/Vault.kdbx",
                payload.clone(),
                &transport,
                &clock,
                &mut persist,
            )
            .unwrap();
        assert_eq!(
            version,
            Some(crate::remote::RemoteVersion("\"etag-1\"".into()))
        );
        {
            let entries = persisted.borrow();
            assert_eq!(entries.len(), 1);
            assert_eq!(entries[0].0, conn.keychain_account);
            assert_eq!(entries[0].1.access_token.as_str(), "new-access");
            assert_eq!(entries[0].1.refresh_token.as_str(), "new-refresh");
        }
        assert_eq!(
            serde_json::from_slice::<crate::remote::OAuthSecret>(&secret)
                .unwrap()
                .access_token
                .as_str(),
            "new-access"
        );
        let (downloaded, read_version, _) = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret,
                &source,
                &transport,
                &clock,
                &mut persist,
            )
            .unwrap();
        assert_eq!(downloaded.as_slice(), payload.as_slice());
        assert_eq!(
            read_version,
            Some(crate::remote::RemoteVersion("\"etag-1\"".into()))
        );
        assert_eq!(persisted.borrow().len(), 1);

        let recorded = transport.recorded();
        assert_eq!(recorded.len(), 6);
        assert_eq!(recorded[0].1.as_deref(), Some("Bearer old-access"));
        assert!(recorded[1].0.contains("oauth2/v2.0/token"));
        assert_eq!(recorded[2].1.as_deref(), Some("Bearer new-access"));
        assert_eq!(recorded[3].1, None);
        assert_eq!(recorded[4].1.as_deref(), Some("Bearer new-access"));
        assert_eq!(recorded[5].1.as_deref(), Some("Bearer new-access"));
        assert!(core.with(|s| !s.connections.remote.relocate_refreshes.contains("conn-od")));
    }

    #[test]
    fn dropbox_relocate_create_and_download_refresh_once_and_fail_on_double_401() {
        let core = oauth_core();
        let conn = dropbox_conn("conn-dbx");
        let mut secret = secret_json("old-access", "old-refresh");
        let payload = Zeroizing::new(fixture());
        let create_transport = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":14400,"access_token":"dbx-new-1","account_id":"acct-dbx"}"#,
            )),
            Ok(http_resp(
                200,
                vec![],
                br#"{"id":"id:created","path_display":"/Vault.kdbx","rev":"rev-1"}"#,
            )),
        ]);
        let persisted_count = std::cell::Cell::new(0);
        let mut persist = |_account: &str, _bytes: &[u8]| {
            persisted_count.set(persisted_count.get() + 1);
            Ok(())
        };
        let clock = FixedClock(10_000);
        let (source, _, _) = core
            .execute_relocate_remote_create(
                &conn,
                &mut secret,
                "/Vault.kdbx",
                payload.clone(),
                &create_transport,
                &clock,
                &mut persist,
            )
            .unwrap();
        assert_eq!(persisted_count.get(), 1);

        let dl_transport = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":14400,"access_token":"dbx-new-2","account_id":"acct-dbx"}"#,
            )),
            Ok(http_resp(
                200,
                vec![(
                    "Dropbox-API-Result",
                    r#"{"id":"id:created","rev":"rev-1","path_display":"/Vault.kdbx"}"#,
                )],
                &payload,
            )),
        ]);
        let (bytes, _, _) = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret,
                &source,
                &dl_transport,
                &clock,
                &mut persist,
            )
            .unwrap();
        assert_eq!(bytes.as_slice(), payload.as_slice());
        assert_eq!(persisted_count.get(), 2);

        let double_401 = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":14400,"access_token":"dbx-new-3","account_id":"acct-dbx"}"#,
            )),
            Ok(http_resp(401, vec![], b"")),
        ]);
        let err = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret,
                &source,
                &double_401,
                &clock,
                &mut persist,
            )
            .unwrap_err();
        assert_eq!(err, RelocateError::Remote(RemoteError::AuthExpired));
        assert_eq!(double_401.recorded().len(), 3);
    }

    #[test]
    fn onedrive_relocate_download_refreshes_on_metadata_or_content_401() {
        let core = oauth_core();
        let conn = onedrive_conn("conn-od-dl");
        let source = VaultSource::OneDrive {
            connection_id: "conn-od-dl".into(),
            drive_id: "drive-1".into(),
            item_id: "ITEM!1".into(),
            path_display: "/Vault.kdbx".into(),
        };
        let payload = Zeroizing::new(fixture());
        let meta_body = format!(
            r#"{{"id":"ITEM!1","eTag":"\"etag-1\"","size":{},"file":{{}}}}"#,
            payload.len()
        );
        let clock = FixedClock(10_000);
        let persisted = std::cell::Cell::new(0);
        let mut persist = |_account: &str, _bytes: &[u8]| {
            persisted.set(persisted.get() + 1);
            Ok(())
        };

        // Case 1: 401 on metadata request.
        let mut secret1 = secret_json("old-1", "ref-1");
        let t1 = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":3600,"access_token":"new-1","refresh_token":"ref-1b"}"#,
            )),
            Ok(http_resp(200, vec![], meta_body.as_bytes())),
            Ok(http_resp(200, vec![], &payload)),
        ]);
        let (bytes1, _, _) = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret1,
                &source,
                &t1,
                &clock,
                &mut persist,
            )
            .unwrap();
        assert_eq!(bytes1.as_slice(), payload.as_slice());
        assert_eq!(persisted.get(), 1);

        // Case 2: 200 on metadata request, 401 on download request (fresh core so Case 1's cache is not reused).
        let core2 = oauth_core();
        let mut secret2 = secret_json("old-2", "ref-2");
        let t2 = ScriptedTransport::new(vec![
            Ok(http_resp(200, vec![], meta_body.as_bytes())),
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":3600,"access_token":"new-2","refresh_token":"ref-2b"}"#,
            )),
            Ok(http_resp(200, vec![], &payload)),
        ]);
        let (bytes2, _, _) = core2
            .execute_relocate_remote_download(
                &conn,
                &mut secret2,
                &source,
                &t2,
                &clock,
                &mut persist,
            )
            .unwrap();
        assert_eq!(bytes2.as_slice(), payload.as_slice());
        assert_eq!(persisted.get(), 2);
    }

    #[test]
    fn relocate_refresh_rejects_account_mismatch_without_persisting_and_clears_guard() {
        let core = oauth_core();
        let conn = dropbox_conn("conn-mismatch");
        let source = VaultSource::Dropbox {
            connection_id: "conn-mismatch".into(),
            file_id: "id:f1".into(),
            path_display: "/Vault.kdbx".into(),
        };
        let mut secret = secret_json("old-access", "old-refresh");
        let transport = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":14400,"access_token":"wrong-acct-token","account_id":"other-acct"}"#,
            )),
        ]);
        let mut persisted = false;
        let mut persist = |_account: &str, _bytes: &[u8]| {
            persisted = true;
            Ok(())
        };
        let err = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret,
                &source,
                &transport,
                &FixedClock(10_000),
                &mut persist,
            )
            .unwrap_err();
        assert_eq!(err, RelocateError::Remote(RemoteError::AuthExpired));
        assert!(!persisted);
        assert!(core.with(|s| {
            !s.connections
                .remote
                .relocate_refreshes
                .contains("conn-mismatch")
        }));
        assert!(core.with(|s| { !s.connections.remote.has_credential("conn-mismatch") }));
    }

    #[test]
    fn relocate_refresh_keychain_failure_does_not_poison_credentials_and_clears_guard() {
        let core = oauth_core();
        let conn = onedrive_conn("conn-kc-fail");
        let source = VaultSource::OneDrive {
            connection_id: "conn-kc-fail".into(),
            drive_id: "drive-1".into(),
            item_id: "ITEM!1".into(),
            path_display: "/Vault.kdbx".into(),
        };
        let mut secret = secret_json("old-access", "old-refresh");
        let transport = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![],
                br#"{"token_type":"Bearer","expires_in":3600,"access_token":"new-access","refresh_token":"new-refresh"}"#,
            )),
        ]);
        let mut persist = |_account: &str, _bytes: &[u8]| Err(KeychainError::Unavailable);
        let err = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret,
                &source,
                &transport,
                &FixedClock(10_000),
                &mut persist,
            )
            .unwrap_err();
        assert_eq!(err, RelocateError::Remote(RemoteError::AuthExpired));
        assert!(core.with(|s| {
            !s.connections
                .remote
                .relocate_refreshes
                .contains("conn-kc-fail")
        }));
        assert!(core.with(|s| { !s.connections.remote.has_credential("conn-kc-fail") }));
    }

    #[test]
    fn relocate_refresh_returns_busy_when_async_refresh_is_active() {
        let core = oauth_core();
        let conn = onedrive_conn("conn-busy");
        let source = VaultSource::OneDrive {
            connection_id: "conn-busy".into(),
            drive_id: "drive-1".into(),
            item_id: "ITEM!1".into(),
            path_display: "/Vault.kdbx".into(),
        };
        core.with(|state| {
            let token = state.tokens.issue(TokenOwner::Remote);
            let epoch = state.epoch;
            state
                .connections
                .remote
                .insert_test_refresh("conn-busy".into(), token, epoch);
        });
        let mut secret = secret_json("old-access", "old-refresh");
        let transport = ScriptedTransport::new(vec![Ok(http_resp(401, vec![], b""))]);
        let mut persist = |_account: &str, _bytes: &[u8]| Ok(());
        let err = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret,
                &source,
                &transport,
                &FixedClock(10_000),
                &mut persist,
            )
            .unwrap_err();
        assert_eq!(err, RelocateError::Busy);
        assert_eq!(transport.recorded().len(), 1);
    }

    #[test]
    fn relocate_refresh_reuses_already_refreshed_credential_without_token_request() {
        let core = oauth_core();
        let conn = dropbox_conn("conn-reuse");
        let source = VaultSource::Dropbox {
            connection_id: "conn-reuse".into(),
            file_id: "id:f1".into(),
            path_display: "/Vault.kdbx".into(),
        };
        let payload = Zeroizing::new(fixture());
        core.with(|state| {
            state.connections.remote.store_refreshed_credential(
                "conn-reuse".into(),
                crate::remote::OAuthSecret {
                    access_token: Zeroizing::new("cached-new-access".into()),
                    refresh_token: Zeroizing::new("cached-new-refresh".into()),
                    expires_at_ms: 99_000,
                },
            );
        });
        let mut secret = secret_json("stale-access", "stale-refresh");
        let transport = ScriptedTransport::new(vec![
            Ok(http_resp(401, vec![], b"")),
            Ok(http_resp(
                200,
                vec![(
                    "Dropbox-API-Result",
                    r#"{"id":"id:f1","rev":"rev-1","path_display":"/Vault.kdbx"}"#,
                )],
                &payload,
            )),
        ]);
        let mut persisted = false;
        let mut persist = |_account: &str, _bytes: &[u8]| {
            persisted = true;
            Ok(())
        };
        let (bytes, _, _) = core
            .execute_relocate_remote_download(
                &conn,
                &mut secret,
                &source,
                &transport,
                &FixedClock(10_000),
                &mut persist,
            )
            .unwrap();
        assert_eq!(bytes.as_slice(), payload.as_slice());
        assert!(!persisted);
        let recorded = transport.recorded();
        assert_eq!(recorded.len(), 2);
        assert_eq!(recorded[0].1.as_deref(), Some("Bearer stale-access"));
        assert_eq!(recorded[1].1.as_deref(), Some("Bearer cached-new-access"));
    }
}
