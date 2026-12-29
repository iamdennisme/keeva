use super::http::Receipt;
use super::types::{ReadCondition, WritePhase};
use super::*;
use crate::diagnostics::{
    DiagnosticEvent, DiagnosticLevel, DiagnosticOp, DiagnosticOutcome, DiagnosticReason,
    DiagnosticStage,
};
use crate::http::{HttpError, HttpResponse};
use crate::remote::{
    OAuthSecret, RemoteBrowse, RemoteEntry, RemoteWriteError, VaultSource, dropbox, provider,
    webdav,
};

impl Core {
    pub(in crate::session) fn report_remote_receipt(&self, outcome: Outcome, now_ms: u64) -> Reply {
        let Ok(receipt) = Receipt::try_from(outcome) else {
            return Reply::default();
        };
        self.report_remote_fact(receipt, now_ms)
    }

    pub(in crate::session) fn report_remote_http(
        &self,
        token: Token,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        self.report_remote_fact(
            Receipt::HttpResponse {
                token,
                result,
                detail,
            },
            now_ms,
        )
    }

    fn report_remote_fact(&self, receipt: Receipt, now_ms: u64) -> Reply {
        let Some(token) = receipt_token(&receipt) else {
            return Reply::default();
        };
        if self.with(|state| {
            state
                .connections
                .remote
                .refreshes
                .values()
                .any(|refresh| refresh.token == token)
        }) {
            return self.report_remote_refresh(receipt, now_ms);
        }
        let Some(pending) = self.take_fact_pending(token) else {
            return Reply::default();
        };
        match receipt {
            Receipt::KeychainRead { result, .. } if !pending.http => {
                self.handle_keychain_read_fact(pending, result, now_ms)
            }
            Receipt::HttpResponse { result, detail, .. } if pending.http => {
                self.handle_http_response_fact(pending, result, detail, now_ms)
            }
            _ => Reply::default(),
        }
    }

    fn take_fact_pending(&self, token: Token) -> Option<PendingRemote> {
        let pending = self.with(|state| {
            if state
                .connections
                .remote
                .pending
                .get(&token)
                .is_some_and(|pending| pending.http)
                && state.connections.active_http_tasks.contains_key(&token)
            {
                return None;
            }
            let pending = state.connections.remote.pending.remove(&token);
            if pending.is_some() {
                state.tokens.remove(token);
            }
            pending
        })?;
        let invalid = self.with(|state| {
            (!pending.survives_lock && state.epoch != pending.epoch)
                || state.access.stopped
                || !state.is_connection_kind_enabled(pending.connection.kind)
        });
        (!invalid).then_some(pending)
    }

    fn handle_keychain_read_fact(
        &self,
        mut pending: PendingRemote,
        result: Result<Zeroizing<Vec<u8>>, KeychainError>,
        now_ms: u64,
    ) -> Reply {
        let bytes = match result {
            Ok(bytes) if bytes.len() <= dropbox::MAX_METADATA_BYTES => bytes,
            _ => return self.fail_remote(pending, RemoteError::AuthExpired, None, now_ms),
        };
        if pending.connection.kind.oauth_provider().is_some() {
            let Ok(secret) = serde_json::from_slice::<OAuthSecret>(&bytes) else {
                return self.fail_remote(pending, RemoteError::AuthExpired, None, now_ms);
            };
            return self.start_oauth_from_credential(pending, secret, now_ms);
        }
        let Ok(secret) = serde_json::from_slice::<WebDavSecret>(&bytes) else {
            return self.fail_remote(pending, RemoteError::AuthExpired, None, now_ms);
        };
        match Self::webdav_request(&mut pending, &secret) {
            Ok(request) => self.start_remote_http(pending, request),
            Err(error) => self.fail_remote(pending, error, None, now_ms),
        }
    }

    fn handle_http_response_fact(
        &self,
        pending: PendingRemote,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        if pending.connection.kind.oauth_provider().is_some()
            && !pending.is_uploading_session()
            && result.as_ref().is_ok_and(|response| response.status == 401)
        {
            if pending.retried {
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
                return self.fail_remote(pending, RemoteError::AuthExpired, detail, now_ms);
            }
            return self.begin_remote_refresh(pending, now_ms);
        }
        self.complete_remote_http(pending, result, detail, now_ms)
    }

    fn complete_remote_http(
        &self,
        pending: PendingRemote,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        if matches!(pending.kind, RemoteKind::Browse { .. }) {
            return self.complete_browse_http(pending, result, detail, now_ms);
        }
        if matches!(pending.kind, RemoteKind::Read { .. }) {
            return self.complete_read_http(pending, result, detail, now_ms);
        }
        if matches!(pending.kind, RemoteKind::CreateWrite { .. }) {
            return self.complete_create_write_http(pending, result, now_ms);
        }
        if matches!(pending.kind, RemoteKind::Write { .. }) {
            return self.complete_write_http(pending, result, now_ms);
        }
        if matches!(pending.kind, RemoteKind::BackupWrite { .. }) {
            return self.complete_backup_write_http(pending, result, now_ms);
        }
        match &pending.kind {
            RemoteKind::Browse { .. }
            | RemoteKind::Read { .. }
            | RemoteKind::CreateWrite { .. }
            | RemoteKind::Write { .. }
            | RemoteKind::BackupWrite { .. } => unreachable!("handled above"),
            RemoteKind::CreateCheck { owner_token, .. } => {
                self.complete_create_check_http(*owner_token, result, now_ms)
            }
        }
    }

    fn complete_browse_http(
        &self,
        mut pending: PendingRemote,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        let folder_path = match &pending.kind {
            RemoteKind::Browse { folder_path, .. } => folder_path.clone(),
            _ => unreachable!("called only for RemoteKind::Browse"),
        };
        let remote_provider = provider::provider_for(pending.connection.kind);
        let parsed = result.map_err(transport_error).and_then(|response| {
            remote_provider.parse_browse(&pending.connection, &folder_path, response)
        });
        let page = match parsed {
            Ok(provider::ProviderBrowsePage::Complete(browse)) => {
                return self.publish_remote_browse(pending.epoch, browse);
            }
            Ok(provider::ProviderBrowsePage::Paginated(page)) => page,
            Err(error) => return self.fail_remote(pending, error, detail, now_ms),
        };
        let next_request = match &mut pending.kind {
            RemoteKind::Browse {
                folder_path,
                entries,
                pages,
                entry_count,
                cursor,
            } => {
                *pages += 1;
                *entry_count += page.entry_count;
                if *entry_count > 5000 || (*pages >= 20 && page.cursor.is_some()) {
                    Err(RemoteError::TooLarge)
                } else {
                    entries.extend(page.entries);
                    let mut ids = std::collections::HashSet::new();
                    if entries.iter().any(|e| !ids.insert(e.file_id.as_deref())) {
                        Err(RemoteError::InvalidResponse)
                    } else {
                        *cursor = page.cursor;
                        if cursor.is_some() {
                            Ok(None)
                        } else {
                            let breadcrumbs = crate::remote::webdav::dropbox_folder_breadcrumbs(
                                &pending.connection,
                                folder_path,
                            );
                            Ok(Some(RemoteBrowse {
                                connection_id: pending.connection.connection_id.clone(),
                                folder_path: folder_path.clone(),
                                display_path: folder_path.clone(),
                                breadcrumbs,
                                entries: std::mem::take(entries),
                            }))
                        }
                    }
                }
            }
            _ => unreachable!("called only for RemoteKind::Browse"),
        };
        match next_request {
            Err(error) => self.fail_remote(pending, error, detail, now_ms),
            Ok(Some(browse)) => self.publish_remote_browse(pending.epoch, browse),
            Ok(None) => match Self::oauth_request(&mut pending) {
                Ok(request) => self.start_remote_http(pending, request),
                Err(error) => self.fail_remote(pending, error, detail, now_ms),
            },
        }
    }

    fn complete_read_http(
        &self,
        pending: PendingRemote,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        let (owner_token, source, owner, condition) = match &pending.kind {
            RemoteKind::Read {
                owner_token,
                source,
                owner,
                condition,
            } => (*owner_token, source.clone(), *owner, condition.clone()),
            _ => unreachable!("called only for RemoteKind::Read"),
        };
        let response = match result {
            Ok(response) => response,
            Err(error) => {
                return self.report_remote_read_result(
                    owner_token,
                    source,
                    owner,
                    Err(transport_error(error)),
                    None,
                    now_ms,
                );
            }
        };
        let http_status = Some(response.status);
        let remote_provider = provider::provider_for(pending.connection.kind);
        let read = match condition {
            ReadCondition::MetadataFirst { cached } => {
                match remote_provider.parse_metadata_version(&pending.connection, &source, response)
                {
                    Err(error) => Err(error),
                    Ok(remote_version) => {
                        let verified_cached = cached
                            .filter(|(_, version)| *version == remote_version)
                            .and_then(|(vault_id, _)| {
                                self.local_data
                                    .get()
                                    .and_then(|local| local.cache.read_verified(&vault_id, &source))
                            })
                            .filter(|entry| entry.remote_version.as_ref() == Some(&remote_version));
                        match verified_cached {
                            Some(entry) => remote_provider.source_read_from_cached(
                                &pending.connection,
                                &source,
                                entry.bytes,
                                remote_version,
                            ),
                            None => {
                                return self.continue_remote_read_download(
                                    pending,
                                    Some(remote_version),
                                    detail,
                                    now_ms,
                                );
                            }
                        }
                    }
                }
            }
            ReadCondition::IfNoneMatch { vault_id, version } => {
                let VaultSource::WebDav { remote_path, .. } = &source else {
                    return self.fail_remote(pending, RemoteError::InvalidPath, detail, now_ms);
                };
                match webdav::parse_conditional_get_response(
                    &pending.connection,
                    remote_path,
                    response,
                    Some(&version),
                )
                .map_err(protocol_error)
                {
                    Err(error) => Err(error),
                    Ok(webdav::GetOutcome::Modified(read)) => Ok(read),
                    Ok(webdav::GetOutcome::NotModified { remote_version }) => {
                        let cached = self
                            .local_data
                            .get()
                            .and_then(|local| local.cache.read_verified(&vault_id, &source))
                            .filter(|cached| {
                                cached.remote_version.as_ref() == Some(&remote_version)
                            });
                        match cached {
                            Some(cached) => remote_provider.source_read_from_cached(
                                &pending.connection,
                                &source,
                                cached.bytes,
                                remote_version,
                            ),
                            None => {
                                return self
                                    .continue_remote_read_download(pending, None, detail, now_ms);
                            }
                        }
                    }
                }
            }
            ReadCondition::Download { verified_version } => remote_provider.parse_download(
                &pending.connection,
                &source,
                verified_version,
                response,
            ),
        };
        self.report_remote_read_result(owner_token, source, owner, read, http_status, now_ms)
    }

    fn continue_remote_read_download(
        &self,
        mut pending: PendingRemote,
        verified_version: Option<crate::remote::RemoteVersion>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        if let RemoteKind::Read { condition, .. } = &mut pending.kind {
            *condition = ReadCondition::Download { verified_version };
        }
        if pending.connection.kind.oauth_provider().is_some() {
            return match Self::oauth_request(&mut pending) {
                Ok(request) => self.start_remote_http(pending, request),
                Err(error) => self.fail_remote(pending, error, detail, now_ms),
            };
        }
        let (owner_token, source, owner) = match &pending.kind {
            RemoteKind::Read {
                owner_token,
                source,
                owner,
                ..
            } => (*owner_token, source.clone(), *owner),
            _ => unreachable!("called only for RemoteKind::Read"),
        };
        let reply = self.with(|state| {
            if (!pending.survives_lock && state.epoch != pending.epoch) || state.access.stopped {
                return Ok(Reply::default());
            }
            self.queue_remote_with_survival(
                state,
                pending.connection,
                pending.kind,
                pending.survives_lock,
            )
        });
        match reply {
            Ok(reply) => reply,
            Err(error) => {
                self.report_remote_read_result(owner_token, source, owner, Err(error), None, now_ms)
            }
        }
    }

    fn report_remote_read_result(
        &self,
        owner_token: Token,
        source: VaultSource,
        owner: ReadOwner,
        result: Result<crate::remote::SourceRead, RemoteError>,
        http_status: Option<u16>,
        now_ms: u64,
    ) -> Reply {
        match owner {
            ReadOwner::Access => self.report_remote_access_read(owner_token, result, now_ms),
            ReadOwner::Save => self.report_remote_save_read(owner_token, result, now_ms),
            ReadOwner::Create => {
                self.report_remote_create_read(owner_token, source, result, http_status, now_ms)
            }
            ReadOwner::Backup => self.report_remote_backup_read(owner_token, result, now_ms),
        }
    }

    fn complete_create_check_http(
        &self,
        owner_token: Token,
        result: Result<HttpResponse, HttpError>,
        now_ms: u64,
    ) -> Reply {
        let http_status = result.as_ref().ok().map(|response| response.status);
        let mapped = result.map_err(transport_error).and_then(|response| {
            webdav::classify_exists_response(&response).map_err(protocol_error)
        });
        self.report_remote_create_check(owner_token, mapped, http_status, now_ms)
    }

    fn complete_create_write_http(
        &self,
        mut pending: PendingRemote,
        result: Result<HttpResponse, HttpError>,
        now_ms: u64,
    ) -> Reply {
        let (owner_token, path, awaiting_session) = match &pending.kind {
            RemoteKind::CreateWrite {
                owner_token,
                path,
                phase,
                ..
            } => (
                *owner_token,
                path.clone(),
                matches!(phase, WritePhase::AwaitingSessionUrl),
            ),
            _ => unreachable!("called only for RemoteKind::CreateWrite"),
        };
        let http_status = result.as_ref().ok().map(|response| response.status);
        let remote_provider = provider::provider_for(pending.connection.kind);
        if awaiting_session {
            let session_url = match result {
                Ok(response) => remote_provider.parse_upload_session(response),
                Err(error) => Err(RemoteWriteError::Failed(transport_error(error))),
            };
            let upload_url = match session_url {
                Ok(url) => url,
                Err(error) => {
                    return self.report_remote_create_write(
                        owner_token,
                        Err(error),
                        http_status,
                        now_ms,
                    );
                }
            };
            let request = match &mut pending.kind {
                RemoteKind::CreateWrite { bytes, phase, .. } => {
                    *phase = WritePhase::UploadingSession {
                        upload_url: upload_url.clone(),
                    };
                    remote_provider.build_upload_session_put(&upload_url, bytes.clone())
                }
                _ => unreachable!("called only for RemoteKind::CreateWrite"),
            };
            return match request {
                Ok(request) => self.start_session_upload_http(pending, owner_token, 1, request),
                Err(error) => self.report_remote_create_write(
                    owner_token,
                    Err(RemoteWriteError::Failed(error)),
                    None,
                    now_ms,
                ),
            };
        }
        let result = match result {
            Ok(response) => remote_provider
                .parse_create_file(&pending.connection, &path, response)
                .map(|created| (created.source, created.version)),
            Err(HttpError::Network | HttpError::Timeout | HttpError::OutcomeUncertain) => {
                Err(RemoteWriteError::OutcomeUncertain)
            }
            Err(error) => Err(RemoteWriteError::Failed(transport_error(error))),
        };
        self.report_remote_create_write(owner_token, result, http_status, now_ms)
    }

    fn complete_write_http(
        &self,
        mut pending: PendingRemote,
        result: Result<HttpResponse, HttpError>,
        now_ms: u64,
    ) -> Reply {
        let (owner_token, awaiting_session) = match &pending.kind {
            RemoteKind::Write {
                owner_token, phase, ..
            } => (
                *owner_token,
                matches!(phase, WritePhase::AwaitingSessionUrl),
            ),
            _ => unreachable!("called only for RemoteKind::Write"),
        };
        let http_status = result.as_ref().ok().map(|response| response.status);
        let remote_provider = provider::provider_for(pending.connection.kind);
        if awaiting_session {
            let response = match result {
                Ok(response) => response,
                Err(error) => {
                    return self.report_remote_save_failure(owner_token, transport_error(error));
                }
            };
            let upload_url = match remote_provider.parse_upload_session(response) {
                Ok(url) => url,
                Err(RemoteWriteError::Failed(error)) => {
                    return self.report_remote_save_failure(owner_token, error);
                }
                Err(error) => {
                    return self.report_remote_save_write(
                        owner_token,
                        Err(error),
                        http_status,
                        now_ms,
                    );
                }
            };
            let request = match &mut pending.kind {
                RemoteKind::Write { bytes, phase, .. } => {
                    *phase = WritePhase::UploadingSession {
                        upload_url: upload_url.clone(),
                    };
                    remote_provider.build_upload_session_put(&upload_url, bytes.clone())
                }
                _ => unreachable!("called only for RemoteKind::Write"),
            };
            return match request {
                Ok(request) => self.start_session_upload_http(pending, owner_token, 0, request),
                Err(error) => self.report_remote_save_failure(owner_token, error),
            };
        }
        let result = match result {
            Ok(response) => remote_provider.classify_upload(&response),
            Err(HttpError::Network | HttpError::Timeout | HttpError::OutcomeUncertain) => {
                Err(RemoteWriteError::OutcomeUncertain)
            }
            Err(error) => {
                return self.report_remote_save_failure(owner_token, transport_error(error));
            }
        };
        self.report_remote_save_write(owner_token, result, http_status, now_ms)
    }

    fn complete_backup_write_http(
        &self,
        mut pending: PendingRemote,
        result: Result<HttpResponse, HttpError>,
        now_ms: u64,
    ) -> Reply {
        let (owner_token, awaiting_session) = match &pending.kind {
            RemoteKind::BackupWrite {
                owner_token, phase, ..
            } => (
                *owner_token,
                matches!(phase, WritePhase::AwaitingSessionUrl),
            ),
            _ => unreachable!("called only for RemoteKind::BackupWrite"),
        };
        let remote_provider = provider::provider_for(pending.connection.kind);
        if awaiting_session {
            let response = match result {
                Ok(response) => response,
                Err(error) => {
                    return self.report_remote_backup_write(
                        owner_token,
                        Err(transport_error(error)),
                        now_ms,
                    );
                }
            };
            let upload_url = match remote_provider.parse_upload_session(response) {
                Ok(url) => url,
                Err(RemoteWriteError::Failed(error)) => {
                    return self.report_remote_backup_write(owner_token, Err(error), now_ms);
                }
                Err(_) => {
                    return self.report_remote_backup_write(
                        owner_token,
                        Err(RemoteError::NetworkUnavailable),
                        now_ms,
                    );
                }
            };
            let request = match &mut pending.kind {
                RemoteKind::BackupWrite { bytes, phase, .. } => {
                    *phase = WritePhase::UploadingSession {
                        upload_url: upload_url.clone(),
                    };
                    remote_provider.build_upload_session_put(&upload_url, bytes.clone())
                }
                _ => unreachable!("called only for RemoteKind::BackupWrite"),
            };
            return match request {
                Ok(request) => self.start_session_upload_http(pending, owner_token, 2, request),
                Err(error) => self.report_remote_backup_write(owner_token, Err(error), now_ms),
            };
        }
        let outcome = match result {
            Ok(response) => match remote_provider.classify_upload(&response) {
                Ok(()) => Ok(()),
                Err(RemoteWriteError::Failed(error)) => Err(error),
                Err(RemoteWriteError::Conflict | RemoteWriteError::OutcomeUncertain) => {
                    Err(RemoteError::NetworkUnavailable)
                }
            },
            Err(error) => Err(transport_error(error)),
        };
        self.report_remote_backup_write(owner_token, outcome, now_ms)
    }

    fn start_session_upload_http(
        &self,
        mut pending: PendingRemote,
        owner_token: Token,
        owner_kind: u8,
        request: crate::http::HttpRequest,
    ) -> Reply {
        self.with(|state| {
            if (!pending.survives_lock && pending.epoch != state.epoch)
                || state.access.stopped
                || !state.is_connection_kind_enabled(pending.connection.kind)
            {
                return Reply::default();
            }
            let ready = match owner_kind {
                1 => state.prepare_remote_create_write_retry(owner_token),
                2 => state.backups.is_active_owner(owner_token),
                _ => state.prepare_remote_write_retry(owner_token),
            };
            if !ready {
                return Reply::default();
            }
            let token = state.tokens.issue(TokenOwner::Remote);
            pending.http = true;
            let spec =
                state.register_http_task_with_lock_survival(token, request, pending.survives_lock);
            state.connections.remote.pending.insert(token, pending);
            Reply {
                http_tasks: vec![spec],
                ..Default::default()
            }
        })
    }

    fn publish_remote_browse(&self, epoch: u64, mut browse: RemoteBrowse) -> Reply {
        let conn_kind = self
            .local_data
            .get()
            .and_then(|local| local.connections.get(&browse.connection_id))
            .map(|connection| connection.kind);
        browse.entries.sort_by(|a, b| {
            let priority = |entry: &RemoteEntry| {
                if entry.kind == crate::remote::RemoteEntryKind::Vault {
                    0
                } else {
                    1
                }
            };
            priority(a)
                .cmp(&priority(b))
                .then_with(|| {
                    a.display_name
                        .to_lowercase()
                        .cmp(&b.display_name.to_lowercase())
                })
                .then_with(|| a.path.to_lowercase().cmp(&b.path.to_lowercase()))
                .then_with(|| a.path.cmp(&b.path))
        });
        self.with(|state| {
            if state.epoch != epoch
                || state.access.stopped
                || conn_kind.is_some_and(|kind| !state.is_connection_kind_enabled(kind))
            {
                return Reply::default();
            }
            state.connections.remote.browse = Some(browse);
            Reply {
                events: vec![Event::RemoteBrowseChanged],
                ..Default::default()
            }
        })
    }

    pub(super) fn fail_remote(
        &self,
        pending: PendingRemote,
        error: RemoteError,
        _detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        match pending.kind {
            RemoteKind::Browse { .. } => self.with(|state| {
                if state.epoch != pending.epoch
                    || state.access.stopped
                    || !state.is_connection_kind_enabled(pending.connection.kind)
                {
                    return Reply::default();
                }
                Reply {
                    events: vec![Event::RemoteBrowseFailed(error)],
                    ..Default::default()
                }
            }),
            RemoteKind::Read {
                owner_token,
                owner,
                source,
                ..
            } => match owner {
                ReadOwner::Access => {
                    self.report_remote_access_read(owner_token, Err(error), now_ms)
                }
                ReadOwner::Save => self.report_remote_save_read(owner_token, Err(error), now_ms),
                ReadOwner::Create => {
                    self.report_remote_create_read(owner_token, source, Err(error), None, now_ms)
                }
                ReadOwner::Backup => {
                    self.report_remote_backup_read(owner_token, Err(error), now_ms)
                }
            },
            RemoteKind::CreateCheck { owner_token, .. } => {
                self.report_remote_create_check(owner_token, Err(error), None, now_ms)
            }
            RemoteKind::CreateWrite { owner_token, .. } => self.report_remote_create_write(
                owner_token,
                Err(RemoteWriteError::Failed(error)),
                None,
                now_ms,
            ),
            RemoteKind::Write { owner_token, .. } => {
                self.report_remote_save_failure(owner_token, error)
            }
            RemoteKind::BackupWrite { owner_token, .. } => {
                self.report_remote_backup_write(owner_token, Err(error), now_ms)
            }
        }
    }
}
