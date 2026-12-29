//! Epoch-bound public-client OAuth 2.0 PKCE authorization. No platform adapter owns this state.
use super::http::Receipt;
pub use super::*;
use crate::connections::OAuthProviderKind;
use crate::http::{HttpError, HttpRequest, HttpResponse};
use crate::remote::{
    OAuthSecret, ONEDRIVE_CALLBACK_SCHEME, ONEDRIVE_LOOPBACK_CALLBACK_SCHEME,
    ONEDRIVE_LOOPBACK_REDIRECT_URI, ONEDRIVE_REDIRECT_URI, dropbox, onedrive,
};

pub const OAUTH_WEB_AUTH_TIMEOUT_MS: u64 = 10 * 60 * 1000;
pub const DROPBOX_WEB_AUTH_TIMEOUT_MS: u64 = OAUTH_WEB_AUTH_TIMEOUT_MS;

#[derive(Default)]
pub(super) struct OAuthAuthState {
    pending: Option<PendingAuth>,
}

struct PendingAuth {
    provider: OAuthProviderKind,
    token: Token,
    epoch: u64,
    deadline_ms: Option<u64>,
    phase: AuthPhase,
    target: Option<ConnectionRecord>,
}

enum WebAuthorization {
    Dropbox(dropbox::Authorization),
    OneDrive(onedrive::Authorization),
}

impl WebAuthorization {
    fn new(
        provider: OAuthProviderKind,
        client_id: &str,
        redirect_uri: &'static str,
    ) -> Result<(Self, Zeroizing<String>), RemoteError> {
        match provider {
            OAuthProviderKind::Dropbox => {
                let (auth, url) = dropbox::Authorization::new(client_id, redirect_uri)?;
                Ok((Self::Dropbox(auth), url))
            }
            OAuthProviderKind::OneDrive => {
                let (auth, url) = onedrive::Authorization::new(client_id, redirect_uri)?;
                Ok((Self::OneDrive(auth), url))
            }
        }
    }

    fn exchange(self, client_id: &str, callback: &str) -> Result<HttpRequest, RemoteError> {
        match self {
            Self::Dropbox(auth) => auth.exchange(client_id, callback),
            Self::OneDrive(auth) => auth.exchange(client_id, callback),
        }
    }
}

enum AuthPhase {
    Web {
        authorization: WebAuthorization,
        redirect_uri: &'static str,
    },
    Exchange,
    Profile {
        secret: OAuthSecret,
    },
    Account {
        secret: OAuthSecret,
        token_account_id: Option<String>,
        onedrive_profile: Option<onedrive::OneDriveProfile>,
    },
}

impl OAuthAuthState {
    pub(super) fn active(&self) -> bool {
        self.pending.is_some()
    }

    pub(super) fn wake_at_ms(&self) -> Option<u64> {
        self.pending
            .as_ref()
            .and_then(|pending| pending.deadline_ms)
    }

    pub(super) fn reauthorizing(&self, connection_id: &str) -> bool {
        self.pending
            .as_ref()
            .and_then(|pending| pending.target.as_ref())
            .is_some_and(|record| record.connection_id == connection_id)
    }

    pub(super) fn revoke(&mut self, tokens: &mut TokenRegistry) -> Option<Token> {
        let token = self.pending.take().map(|pending| pending.token);
        if let Some(token) = token {
            tokens.remove(token);
        }
        token
    }

    pub(super) fn expire_if_due(&mut self, tokens: &mut TokenRegistry, now_ms: u64) -> bool {
        let due = self
            .pending
            .as_ref()
            .and_then(|pending| pending.deadline_ms)
            .is_some_and(|deadline| now_ms >= deadline);
        if due {
            self.revoke(tokens);
        }
        due
    }

    pub(super) fn revoke_disabled(
        &mut self,
        provider: OAuthProviderKind,
        tokens: &mut TokenRegistry,
    ) -> Option<Token> {
        if self
            .pending
            .as_ref()
            .is_some_and(|pending| pending.provider == provider)
        {
            self.revoke(tokens)
        } else {
            None
        }
    }

    pub(super) fn owns(&self, outcome: &Outcome) -> bool {
        self.pending
            .as_ref()
            .is_some_and(|pending| match (outcome, &pending.phase) {
                (Outcome::WebAuthOpened { token, .. }, AuthPhase::Web { .. }) => {
                    *token == pending.token
                }
                _ => false,
            })
    }

    pub(super) fn owns_http(&self, token: Token) -> bool {
        self.pending.as_ref().is_some_and(|pending| {
            matches!(
                pending.phase,
                AuthPhase::Exchange | AuthPhase::Profile { .. } | AuthPhase::Account { .. }
            ) && token == pending.token
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OAuthRedirectKind {
    CustomScheme,
    Loopback,
}

pub type DropboxRedirectKind = OAuthRedirectKind;

impl OAuthRedirectKind {
    pub const ALL: [Self; 2] = [Self::CustomScheme, Self::Loopback];

    pub const fn uri(self) -> &'static str {
        self.uri_for(OAuthProviderKind::Dropbox)
    }

    pub const fn uri_for(self, provider: OAuthProviderKind) -> &'static str {
        match (provider, self) {
            (OAuthProviderKind::Dropbox, Self::CustomScheme) => dropbox::REDIRECT_URI,
            (OAuthProviderKind::Dropbox, Self::Loopback) => dropbox::LOOPBACK_REDIRECT_URI,
            (OAuthProviderKind::OneDrive, Self::CustomScheme) => ONEDRIVE_REDIRECT_URI,
            (OAuthProviderKind::OneDrive, Self::Loopback) => ONEDRIVE_LOOPBACK_REDIRECT_URI,
        }
    }
}

fn callback_scheme_for(provider: OAuthProviderKind, redirect_uri: &'static str) -> &'static str {
    match provider {
        OAuthProviderKind::Dropbox => {
            if redirect_uri == dropbox::LOOPBACK_REDIRECT_URI {
                dropbox::LOOPBACK_CALLBACK_SCHEME
            } else {
                dropbox::CALLBACK_SCHEME
            }
        }
        OAuthProviderKind::OneDrive => {
            if redirect_uri == ONEDRIVE_LOOPBACK_REDIRECT_URI {
                ONEDRIVE_LOOPBACK_CALLBACK_SCHEME
            } else {
                ONEDRIVE_CALLBACK_SCHEME
            }
        }
    }
}

impl Core {
    pub fn oauth_redirect_uri(&self, provider: OAuthProviderKind) -> &'static str {
        match provider {
            OAuthProviderKind::Dropbox => self.dropbox_redirect_uri,
            OAuthProviderKind::OneDrive => self.onedrive_redirect_uri,
        }
    }

    pub fn dropbox_redirect_uri(&self) -> &'static str {
        self.oauth_redirect_uri(OAuthProviderKind::Dropbox)
    }

    pub fn copy_oauth_redirect_uri(&self, provider: OAuthProviderKind) -> Reply {
        self.queue_oauth_redirect_copy(self.oauth_redirect_uri(provider))
    }

    pub fn copy_oauth_redirect_uri_for(
        &self,
        provider: OAuthProviderKind,
        kind: OAuthRedirectKind,
    ) -> Reply {
        self.queue_oauth_redirect_copy(kind.uri_for(provider))
    }

    pub fn copy_dropbox_redirect_uri(&self) -> Reply {
        self.copy_oauth_redirect_uri(OAuthProviderKind::Dropbox)
    }

    pub fn copy_dropbox_redirect_uri_for(&self, kind: OAuthRedirectKind) -> Reply {
        self.copy_oauth_redirect_uri_for(OAuthProviderKind::Dropbox, kind)
    }

    fn queue_oauth_redirect_copy(&self, uri: &'static str) -> Reply {
        self.with(|state| {
            if state.access.stopped {
                return Reply::default();
            }
            state.queue_clipboard_write(
                Zeroizing::new(uri.to_owned()),
                ClipboardSource::Entry,
                ClipboardField::Custom("Redirect URI".to_owned()),
                None,
            )
        })
    }

    pub fn begin_oauth_auth(&self, provider: OAuthProviderKind) -> Result<Reply, RemoteError> {
        self.begin_oauth_auth_for(provider, None)
    }

    pub fn reauthorize_oauth_connection(
        &self,
        provider: OAuthProviderKind,
        connection_id: &str,
    ) -> Result<Reply, RemoteError> {
        self.begin_oauth_auth_for(provider, Some(connection_id))
    }

    pub fn begin_dropbox_auth(&self) -> Result<Reply, RemoteError> {
        self.begin_oauth_auth(OAuthProviderKind::Dropbox)
    }

    pub fn reauthorize_dropbox_connection(
        &self,
        connection_id: &str,
    ) -> Result<Reply, RemoteError> {
        self.reauthorize_oauth_connection(OAuthProviderKind::Dropbox, connection_id)
    }

    fn begin_oauth_auth_for(
        &self,
        provider: OAuthProviderKind,
        connection_id: Option<&str>,
    ) -> Result<Reply, RemoteError> {
        self.with(|state| self.begin_oauth_auth_locked(state, provider, connection_id))
    }

    pub(super) fn begin_oauth_auth_locked(
        &self,
        state: &mut State,
        provider: OAuthProviderKind,
        connection_id: Option<&str>,
    ) -> Result<Reply, RemoteError> {
        let client_id = state
            .oauth_client_id(provider)
            .ok_or_else(|| provider.not_configured_error())?
            .to_owned();
        if !state.access.started || state.access.stopped {
            return Err(RemoteError::NotStarted);
        }
        if state.connections.oauth_auth.active() || state.connections.pending.is_some() {
            return Err(RemoteError::Busy);
        }
        if !self
            .connections()
            .is_some_and(ConnectionsStore::is_complete)
        {
            return Err(RemoteError::Storage);
        }
        let target = connection_id
            .map(|id| {
                let record = self
                    .connections()
                    .and_then(|store| store.get(id))
                    .ok_or(RemoteError::NotFound)?;
                if record.kind.oauth_provider() != Some(provider) {
                    return Err(RemoteError::InvalidConnection);
                }
                if provider == OAuthProviderKind::Dropbox && record.dropbox_account_id().is_none() {
                    return Err(RemoteError::InvalidConnection);
                }
                if provider == OAuthProviderKind::OneDrive
                    && (record.onedrive_account_id().is_none()
                        || record.onedrive_drive_id().is_none())
                {
                    return Err(RemoteError::InvalidConnection);
                }
                state.revoke_background_restore(Some(id));
                if state.connections.remote.connection_is_active(id) {
                    return Err(RemoteError::Busy);
                }
                Ok(record)
            })
            .transpose()?;
        let redirect_uri = self.oauth_redirect_uri(provider);
        let callback_scheme = callback_scheme_for(provider, redirect_uri);
        let (authorization, auth_url) = WebAuthorization::new(provider, &client_id, redirect_uri)?;
        let token = state.tokens.issue(TokenOwner::OAuthAuth);
        let deadline_ms = self
            .clock
            .wall_ms()
            .saturating_add(OAUTH_WEB_AUTH_TIMEOUT_MS);
        state.connections.oauth_auth.pending = Some(PendingAuth {
            provider,
            token,
            epoch: state.epoch,
            deadline_ms: Some(deadline_ms),
            phase: AuthPhase::Web {
                authorization,
                redirect_uri,
            },
            target,
        });
        let mut effects = Vec::with_capacity(2);
        if let Some(wake) = state.wake() {
            effects.push(wake);
        }
        effects.push(Effect::OpenWebAuth {
            token,
            auth_url,
            callback_scheme: callback_scheme.into(),
        });
        Ok(Reply {
            effects,
            ..Default::default()
        })
    }

    pub fn oauth_auth_token_active(&self, token: Token) -> bool {
        self.oauth_auth_expected_redirect_uri(token).is_some()
    }

    pub fn oauth_auth_expected_redirect_uri(&self, token: Token) -> Option<&'static str> {
        self.with(|state| {
            if state.access.stopped {
                return None;
            }
            state
                .connections
                .oauth_auth
                .pending
                .as_ref()
                .and_then(|pending| match &pending.phase {
                    AuthPhase::Web { redirect_uri, .. } if pending.token == token => {
                        Some(*redirect_uri)
                    }
                    _ => None,
                })
        })
    }

    pub fn dropbox_auth_token_active(&self, token: Token) -> bool {
        self.oauth_auth_token_active(token)
    }

    pub fn cancel_oauth_auth(&self) -> Reply {
        self.track_access(|| {
            self.with(|state| {
                let Some(token) = state.connections.oauth_auth.revoke(&mut state.tokens) else {
                    return Reply::default();
                };
                state.connections.active_http_tasks.remove(&token);
                Reply {
                    events: vec![Event::OAuthAuthCancelled],
                    effects: state.wake().into_iter().collect(),
                    ..Default::default()
                }
            })
        })
    }

    pub fn cancel_dropbox_auth(&self) -> Reply {
        self.cancel_oauth_auth()
    }

    pub(super) fn report_oauth_auth(&self, outcome: Outcome, now_ms: u64) -> Reply {
        let Ok(receipt) = Receipt::try_from(outcome) else {
            return Reply::default();
        };
        self.report_oauth_receipt(receipt, now_ms)
    }

    pub(super) fn report_oauth_http(
        &self,
        token: Token,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        self.report_oauth_receipt(
            Receipt::HttpResponse {
                token,
                result,
                detail,
            },
            now_ms,
        )
    }

    fn report_oauth_receipt(&self, receipt: Receipt, now_ms: u64) -> Reply {
        let token = match &receipt {
            Receipt::WebAuthOpened { token, .. } | Receipt::HttpResponse { token, .. } => *token,
            _ => return Reply::default(),
        };
        // Bounded parsing and the next phase share one state lock.
        // No network, disk or KDF operation executes in this transition.
        self.with(|state| {
            if state.connections.active_http_tasks.contains_key(&token) {
                return Reply::default();
            }
            let Some(pending) = state
                .connections
                .oauth_auth
                .pending
                .take_if(|pending| pending.token == token)
            else {
                return Reply::default();
            };
            state.tokens.remove(token);
            if state.epoch != pending.epoch
                || state.access.stopped
                || state.oauth_client_id(pending.provider).is_none()
            {
                return Reply::default();
            }
            let provider = pending.provider;
            match (pending.phase, receipt) {
                (AuthPhase::Web { authorization, .. }, Receipt::WebAuthOpened { result, .. }) => {
                    let callback = match result {
                        Ok(callback) => callback,
                        Err(WebAuthError::Cancelled) => {
                            return Reply {
                                events: vec![Event::OAuthAuthCancelled],
                                ..Default::default()
                            };
                        }
                        Err(WebAuthError::Unsupported) => {
                            return Self::oauth_auth_failure(RemoteError::Unsupported, None);
                        }
                        Err(WebAuthError::Failed) => {
                            return Self::oauth_auth_failure(RemoteError::AuthExpired, None);
                        }
                    };
                    if pending
                        .deadline_ms
                        .is_some_and(|deadline| now_ms >= deadline)
                    {
                        return Self::oauth_auth_failure(RemoteError::AuthExpired, None);
                    }
                    let Some(client_id) = state.oauth_client_id(provider) else {
                        return Self::oauth_auth_failure(provider.not_configured_error(), None);
                    };
                    match authorization.exchange(client_id, &callback) {
                        Ok(request) => Self::queue_oauth_auth_http(
                            state,
                            provider,
                            pending.epoch,
                            pending.target,
                            AuthPhase::Exchange,
                            request,
                        ),
                        Err(error) => Self::oauth_auth_failure(error, None),
                    }
                }
                (AuthPhase::Exchange, Receipt::HttpResponse { result, detail, .. }) => {
                    match provider {
                        OAuthProviderKind::Dropbox => match result
                            .map_err(super::remote::transport_error)
                            .and_then(|response| dropbox::parse_tokens(response, now_ms, None))
                        {
                            Ok((secret, Some(account_id))) => {
                                if pending.target.as_ref().is_some_and(|record| {
                                    record.dropbox_account_id() != Some(account_id.as_str())
                                }) {
                                    return Self::oauth_auth_failure(
                                        RemoteError::AuthExpired,
                                        detail,
                                    );
                                }
                                let request = dropbox::current_account_request(&secret);
                                Self::queue_oauth_auth_http(
                                    state,
                                    provider,
                                    pending.epoch,
                                    pending.target,
                                    AuthPhase::Account {
                                        secret,
                                        token_account_id: Some(account_id),
                                        onedrive_profile: None,
                                    },
                                    request,
                                )
                            }
                            Ok((_, None)) => {
                                Self::oauth_auth_failure(RemoteError::InvalidResponse, detail)
                            }
                            Err(error) => Self::oauth_auth_failure(error, detail),
                        },
                        OAuthProviderKind::OneDrive => match result
                            .map_err(super::remote::transport_error)
                            .and_then(|response| onedrive::parse_tokens(response, now_ms, None))
                            .and_then(|(secret, _)| {
                                let request = onedrive::profile_request(&secret)?;
                                Ok((secret, request))
                            }) {
                            Ok((secret, request)) => Self::queue_oauth_auth_http(
                                state,
                                provider,
                                pending.epoch,
                                pending.target,
                                AuthPhase::Profile { secret },
                                request,
                            ),
                            Err(error) => Self::oauth_auth_failure(error, detail),
                        },
                    }
                }
                (AuthPhase::Profile { secret }, Receipt::HttpResponse { result, detail, .. }) => {
                    if provider != OAuthProviderKind::OneDrive {
                        return Self::oauth_auth_failure(RemoteError::InvalidResponse, detail);
                    }
                    match result
                        .map_err(super::remote::transport_error)
                        .and_then(onedrive::parse_profile)
                        .and_then(|profile| {
                            let request = onedrive::drive_request(&secret)?;
                            Ok((profile, request))
                        }) {
                        Ok((profile, request)) => Self::queue_oauth_auth_http(
                            state,
                            provider,
                            pending.epoch,
                            pending.target,
                            AuthPhase::Account {
                                secret,
                                token_account_id: None,
                                onedrive_profile: Some(profile),
                            },
                            request,
                        ),
                        Err(error) => Self::oauth_auth_failure(error, detail),
                    }
                }
                (
                    AuthPhase::Account {
                        secret,
                        token_account_id,
                        onedrive_profile,
                    },
                    Receipt::HttpResponse { result, detail, .. },
                ) => {
                    let record_and_mode = match provider {
                        OAuthProviderKind::Dropbox => {
                            let Some(account_id) = token_account_id else {
                                return Self::oauth_auth_failure(
                                    RemoteError::InvalidResponse,
                                    detail,
                                );
                            };
                            let account_info = match result
                                .map_err(super::remote::transport_error)
                                .and_then(|response| {
                                    dropbox::parse_current_account(response, &account_id)
                                }) {
                                Ok(info) => info,
                                Err(error) => return Self::oauth_auth_failure(error, detail),
                            };
                            if let Some(record) = pending.target {
                                if record.dropbox_account_id() != Some(account_id.as_str()) {
                                    return Self::oauth_auth_failure(
                                        RemoteError::AuthExpired,
                                        detail,
                                    );
                                }
                                (record, PendingConnectionMode::Update)
                            } else {
                                let connection_id = uuid::Uuid::new_v4().to_string();
                                let account = format!("remote-connection-v1:{connection_id}");
                                (
                                    ConnectionRecord::dropbox(
                                        connection_id,
                                        account_info.display_name,
                                        account_id,
                                        account_info.email,
                                        account,
                                    ),
                                    PendingConnectionMode::Create,
                                )
                            }
                        }
                        OAuthProviderKind::OneDrive => {
                            let profile = onedrive_profile.unwrap_or_default();
                            let drive_info =
                                match result.map_err(super::remote::transport_error).and_then(
                                    |response| onedrive::parse_current_drive(response, &profile),
                                ) {
                                    Ok(info) => info,
                                    Err(error) => return Self::oauth_auth_failure(error, detail),
                                };
                            if let Some(record) = pending.target {
                                let same_drive = record.onedrive_drive_id()
                                    == Some(drive_info.drive_id.as_str());
                                let same_account = matches!(
                                    record.onedrive_account_id(),
                                    Some(existing)
                                        if existing == drive_info.account_id
                                            || existing == drive_info.drive_id
                                );
                                if !same_drive || !same_account {
                                    return Self::oauth_auth_failure(
                                        RemoteError::AuthExpired,
                                        detail,
                                    );
                                }
                                (record, PendingConnectionMode::Update)
                            } else {
                                let connection_id = uuid::Uuid::new_v4().to_string();
                                let account = format!("remote-connection-v1:{connection_id}");
                                (
                                    ConnectionRecord::onedrive(
                                        connection_id,
                                        drive_info.display_name,
                                        drive_info.account_id,
                                        drive_info.drive_id,
                                        drive_info.email,
                                        account,
                                    ),
                                    PendingConnectionMode::Create,
                                )
                            }
                        }
                    };
                    let bytes = match serde_json::to_vec(&secret) {
                        Ok(bytes) => Zeroizing::new(bytes),
                        Err(_) => return Self::oauth_auth_failure(RemoteError::Storage, detail),
                    };
                    if state.connections.pending.is_some() {
                        return Reply::default();
                    }
                    let (record, mode) = record_and_mode;
                    let account = record.keychain_account.clone();
                    let token = state.tokens.issue(TokenOwner::ConnectionStore);
                    state.connections.pending = Some(PendingConnection {
                        token,
                        epoch: state.epoch,
                        claimed: false,
                        mode,
                        record,
                    });
                    Reply {
                        effects: vec![Effect::KeychainPut {
                            token,
                            account,
                            bytes,
                            policy: KeychainPolicy::DeviceUnlocked,
                        }],
                        ..Default::default()
                    }
                }
                _ => Reply::default(),
            }
        })
    }

    fn queue_oauth_auth_http(
        state: &mut State,
        provider: OAuthProviderKind,
        epoch: u64,
        target: Option<ConnectionRecord>,
        phase: AuthPhase,
        request: HttpRequest,
    ) -> Reply {
        if state.epoch != epoch || state.access.stopped || state.oauth_client_id(provider).is_none()
        {
            return Reply::default();
        }
        let token = state.tokens.issue(TokenOwner::OAuthAuth);
        let spec = state.register_http_task(token, request);
        state.connections.oauth_auth.pending = Some(PendingAuth {
            provider,
            token,
            epoch,
            deadline_ms: None,
            phase,
            target,
        });
        Reply {
            http_tasks: vec![spec],
            ..Default::default()
        }
    }

    fn oauth_auth_failure(error: RemoteError, _detail: Option<SystemErrorDetail>) -> Reply {
        Reply {
            events: vec![Event::ConnectionFailed(error)],
            ..Default::default()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_platform::MemoryAppStorage;

    #[test]
    fn epoch_increment_revokes_inflight_oauth_authorization() {
        let storage = Arc::new(MemoryAppStorage::new());
        let core = Core::with_config(CoreConfig {
            dropbox_client_id: Some("synthetic-dropbox-id".into()),
            ..CoreConfig::default()
        });
        core.start(storage);
        let reply = core
            .begin_oauth_auth(OAuthProviderKind::Dropbox)
            .expect("start Dropbox OAuth");
        let [
            Effect::WakeAt { .. },
            Effect::OpenWebAuth {
                token, auth_url, ..
            },
        ] = reply.effects.as_slice()
        else {
            panic!("expected WakeAt + OpenWebAuth");
        };
        assert!(core.oauth_auth_token_active(*token));
        let parsed = url::Url::parse(auth_url).unwrap();
        let state_param = parsed
            .query_pairs()
            .find(|(k, _)| k == "state")
            .map(|(_, v)| v.into_owned())
            .unwrap();

        let _ = core.lock();
        assert!(
            !core.oauth_auth_token_active(*token),
            "locking must increment epoch and revoke pending OAuth web token"
        );
        let late = core.report(
            Outcome::WebAuthOpened {
                token: *token,
                result: Ok(Zeroizing::new(format!(
                    "keeva://auth/dropbox?code=synthetic-code&state={state_param}"
                ))),
            },
            100,
        );
        assert!(
            late.http_tasks.is_empty() && late.effects.is_empty() && late.events.is_empty(),
            "late OAuth callback from a prior epoch must be ignored"
        );
    }
}
