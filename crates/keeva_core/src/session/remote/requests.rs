use super::types::{ReadCondition, WritePhase};
use super::*;
use crate::http::HttpRequest;
use crate::remote::{
    OAuthSecret,
    provider::{self, ProviderWritePlan},
    webdav,
};

fn resolve_write_plan(plan: ProviderWritePlan, phase: &mut WritePhase) -> HttpRequest {
    match plan {
        ProviderWritePlan::Single(request) => {
            *phase = WritePhase::Initial;
            request
        }
        ProviderWritePlan::SessionStart(request) => {
            *phase = WritePhase::AwaitingSessionUrl;
            request
        }
    }
}

impl Core {
    pub(super) fn webdav_request(
        pending: &mut PendingRemote,
        secret: &WebDavSecret,
    ) -> Result<HttpRequest, RemoteError> {
        let remote_provider = provider::provider_for(pending.connection.kind);
        let secret_ref = provider::ProviderSecret::WebDav(secret);
        match &mut pending.kind {
            RemoteKind::Browse { folder_path, .. } => {
                remote_provider.build_browse(&pending.connection, secret_ref, folder_path, None)
            }
            RemoteKind::Read {
                source, condition, ..
            } => {
                let expected = match condition {
                    ReadCondition::IfNoneMatch { version, .. } => Some(&*version),
                    _ => None,
                };
                remote_provider.build_download(&pending.connection, secret_ref, source, expected)
            }
            RemoteKind::CreateCheck { path, .. } => {
                webdav::build_exists_request(&pending.connection, secret, path)
                    .map_err(protocol_error)
            }
            RemoteKind::CreateWrite {
                path, bytes, phase, ..
            } => match phase {
                WritePhase::UploadingSession { upload_url } => {
                    remote_provider.build_upload_session_put(upload_url, bytes.clone())
                }
                WritePhase::Initial | WritePhase::AwaitingSessionUrl => remote_provider
                    .build_create_file(&pending.connection, secret_ref, path, bytes.clone())
                    .map(|plan| resolve_write_plan(plan, phase)),
            },
            RemoteKind::Write {
                source,
                version,
                bytes,
                phase,
                ..
            } => match phase {
                WritePhase::UploadingSession { upload_url } => {
                    remote_provider.build_upload_session_put(upload_url, bytes.clone())
                }
                WritePhase::Initial | WritePhase::AwaitingSessionUrl => {
                    let plan = if let Some(expected) = version.as_ref() {
                        remote_provider.build_upload_if_match(
                            &pending.connection,
                            secret_ref,
                            source,
                            expected,
                            bytes.clone(),
                        )
                    } else {
                        let crate::remote::VaultSource::WebDav { remote_path, .. } = source else {
                            return Err(RemoteError::InvalidPath);
                        };
                        remote_provider.build_overwrite_file(
                            &pending.connection,
                            secret_ref,
                            remote_path,
                            bytes.clone(),
                        )
                    };
                    plan.map(|plan| resolve_write_plan(plan, phase))
                }
            },
            RemoteKind::BackupWrite {
                path, bytes, phase, ..
            } => match phase {
                WritePhase::UploadingSession { upload_url } => {
                    remote_provider.build_upload_session_put(upload_url, bytes.clone())
                }
                WritePhase::Initial | WritePhase::AwaitingSessionUrl => remote_provider
                    .build_overwrite_file(&pending.connection, secret_ref, path, bytes.clone())
                    .map(|plan| resolve_write_plan(plan, phase)),
            },
        }
    }

    pub(super) fn oauth_request(pending: &mut PendingRemote) -> Result<HttpRequest, RemoteError> {
        let secret = pending.secret.as_ref().ok_or(RemoteError::AuthExpired)?;
        let remote_provider = provider::provider_for(pending.connection.kind);
        let secret_ref = provider::ProviderSecret::OAuth(secret);
        match &mut pending.kind {
            RemoteKind::Browse {
                folder_path,
                cursor,
                ..
            } => remote_provider.build_browse(
                &pending.connection,
                secret_ref,
                folder_path,
                cursor.as_deref().map(String::as_str),
            ),
            RemoteKind::Read {
                source, condition, ..
            } => match condition {
                ReadCondition::MetadataFirst { .. } => {
                    remote_provider.build_metadata(&pending.connection, secret_ref, source)
                }
                ReadCondition::Download { .. } => {
                    remote_provider.build_download(&pending.connection, secret_ref, source, None)
                }
                ReadCondition::IfNoneMatch { .. } => Err(RemoteError::Unsupported),
            },
            RemoteKind::CreateCheck { .. } => Err(RemoteError::Unsupported),
            RemoteKind::CreateWrite {
                path, bytes, phase, ..
            } => match phase {
                WritePhase::UploadingSession { upload_url } => {
                    remote_provider.build_upload_session_put(upload_url, bytes.clone())
                }
                WritePhase::Initial | WritePhase::AwaitingSessionUrl => remote_provider
                    .build_create_file(&pending.connection, secret_ref, path, bytes.clone())
                    .map(|plan| resolve_write_plan(plan, phase)),
            },
            RemoteKind::Write {
                source,
                version,
                bytes,
                phase,
                ..
            } => match phase {
                WritePhase::UploadingSession { upload_url } => {
                    remote_provider.build_upload_session_put(upload_url, bytes.clone())
                }
                WritePhase::Initial | WritePhase::AwaitingSessionUrl => {
                    let Some(expected) = version.as_ref() else {
                        return Err(RemoteError::Unsupported);
                    };
                    remote_provider
                        .build_upload_if_match(
                            &pending.connection,
                            secret_ref,
                            source,
                            expected,
                            bytes.clone(),
                        )
                        .map(|plan| resolve_write_plan(plan, phase))
                }
            },
            RemoteKind::BackupWrite {
                path, bytes, phase, ..
            } => match phase {
                WritePhase::UploadingSession { upload_url } => {
                    remote_provider.build_upload_session_put(upload_url, bytes.clone())
                }
                WritePhase::Initial | WritePhase::AwaitingSessionUrl => remote_provider
                    .build_overwrite_file(&pending.connection, secret_ref, path, bytes.clone())
                    .map(|plan| resolve_write_plan(plan, phase)),
            },
        }
    }

    pub(super) fn start_oauth_from_credential(
        &self,
        mut pending: PendingRemote,
        secret: OAuthSecret,
        now_ms: u64,
    ) -> Reply {
        enum StartOAuthNext {
            Skip,
            Busy(PendingRemote),
            Ready(PendingRemote),
        }
        let next = self.with(|state| {
            if (!pending.survives_lock && state.epoch != pending.epoch)
                || state.access.stopped
                || !state.is_connection_kind_enabled(pending.connection.kind)
            {
                return StartOAuthNext::Skip;
            }
            let connection_id = pending.connection.connection_id.clone();
            if state
                .connections
                .remote
                .relocate_refreshes
                .contains(&connection_id)
            {
                return StartOAuthNext::Busy(pending);
            }
            if let Some(refresh) = state.connections.remote.refreshes.get_mut(&connection_id) {
                let refresh_token = refresh.token;
                let upgrade = pending.survives_lock;
                refresh.waiting.push(pending);
                if upgrade
                    && let Some(task) = state.connections.active_http_tasks.get_mut(&refresh_token)
                {
                    task.survives_lock = true;
                }
                return StartOAuthNext::Skip;
            }
            let credential = state
                .connections
                .remote
                .credentials
                .entry(connection_id)
                .or_insert(Credential {
                    secret,
                    generation: 0,
                })
                .clone();
            pending.secret = Some(credential.secret);
            pending.credential_generation = credential.generation;
            StartOAuthNext::Ready(pending)
        });
        let mut pending = match next {
            StartOAuthNext::Skip => return Reply::default(),
            StartOAuthNext::Busy(pending) => {
                return self.fail_remote(pending, RemoteError::Busy, None, now_ms);
            }
            StartOAuthNext::Ready(pending) => pending,
        };
        match Self::oauth_request(&mut pending) {
            Ok(request) => self.start_remote_http(pending, request),
            Err(error) => self.fail_remote(pending, error, None, now_ms),
        }
    }

    pub(super) fn start_remote_http(
        &self,
        mut pending: PendingRemote,
        request: HttpRequest,
    ) -> Reply {
        self.with(|state| {
            if (!pending.survives_lock && pending.epoch != state.epoch)
                || state.access.stopped
                || !state.is_connection_kind_enabled(pending.connection.kind)
            {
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
}
