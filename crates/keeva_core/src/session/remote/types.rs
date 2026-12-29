use super::http::Receipt;
use super::*;
use crate::connections::{ConnectionRecord, OAuthProviderKind};
use crate::http::HttpError;
use crate::remote::{OAuthSecret, RemoteBrowse, RemoteEntry, VaultSource, webdav::WebDavError};
use std::collections::HashMap;

#[derive(Default)]
pub(in crate::session) struct RemoteState {
    pub(super) pending: HashMap<Token, PendingRemote>,
    pub(super) refreshes: HashMap<String, PendingRefresh>,
    pub(in crate::session) relocate_refreshes: std::collections::HashSet<String>,
    pub(super) credentials: HashMap<String, Credential>,
    pub(super) browse: Option<RemoteBrowse>,
    pub(super) creation_connection: Option<String>,
}

#[derive(Clone)]
pub(super) struct Credential {
    pub(super) secret: OAuthSecret,
    pub(super) generation: u64,
}

pub(super) struct PendingRemote {
    pub(super) epoch: u64,
    pub(super) survives_lock: bool,
    pub(super) connection: ConnectionRecord,
    pub(super) kind: RemoteKind,
    pub(super) http: bool,
    pub(super) secret: Option<OAuthSecret>,
    pub(super) credential_generation: u64,
    pub(super) retried: bool,
}

pub(super) enum RemoteKind {
    Browse {
        folder_path: String,
        entries: Vec<RemoteEntry>,
        pages: usize,
        entry_count: usize,
        cursor: Option<Zeroizing<String>>,
    },
    Read {
        owner_token: Token,
        source: VaultSource,
        owner: ReadOwner,
        condition: ReadCondition,
    },
    CreateCheck {
        owner_token: Token,
        path: String,
    },
    CreateWrite {
        owner_token: Token,
        path: String,
        bytes: Zeroizing<Vec<u8>>,
        phase: WritePhase,
    },
    Write {
        owner_token: Token,
        source: VaultSource,
        version: Option<crate::remote::RemoteVersion>,
        bytes: Zeroizing<Vec<u8>>,
        phase: WritePhase,
    },
    BackupWrite {
        owner_token: Token,
        path: String,
        bytes: Zeroizing<Vec<u8>>,
        phase: WritePhase,
    },
}

#[derive(Clone, Default)]
pub(super) enum WritePhase {
    #[default]
    Initial,
    AwaitingSessionUrl,
    UploadingSession {
        upload_url: Zeroizing<String>,
    },
}

impl PendingRemote {
    pub(super) fn is_uploading_session(&self) -> bool {
        matches!(
            self.kind,
            RemoteKind::CreateWrite {
                phase: WritePhase::UploadingSession { .. },
                ..
            } | RemoteKind::Write {
                phase: WritePhase::UploadingSession { .. },
                ..
            } | RemoteKind::BackupWrite {
                phase: WritePhase::UploadingSession { .. },
                ..
            }
        )
    }

    pub(super) fn backup_owner(&self) -> Option<Token> {
        match self.kind {
            RemoteKind::BackupWrite { owner_token, .. }
            | RemoteKind::Read {
                owner_token,
                owner: ReadOwner::Backup,
                ..
            } => Some(owner_token),
            _ => None,
        }
    }
}

#[derive(Clone)]
pub(super) enum ReadCondition {
    Download {
        verified_version: Option<crate::remote::RemoteVersion>,
    },
    IfNoneMatch {
        vault_id: String,
        version: crate::remote::RemoteVersion,
    },
    MetadataFirst {
        cached: Option<(String, crate::remote::RemoteVersion)>,
    },
}

#[derive(Clone, Copy)]
pub(super) enum ReadOwner {
    Access,
    Save,
    Create,
    Backup,
}

pub(super) struct PendingRefresh {
    pub(super) token: Token,
    pub(super) op_id: u64,
    pub(super) epoch: u64,
    pub(super) previous: OAuthSecret,
    pub(super) waiting: Vec<PendingRemote>,
    pub(super) phase: RefreshPhase,
    pub(super) cancelled: bool,
}

impl PendingRefresh {
    pub(super) fn survives_lock(&self) -> bool {
        self.waiting.iter().any(|pending| pending.survives_lock)
    }
}

pub(super) enum RefreshPhase {
    Request,
    Persist { secret: OAuthSecret, claimed: bool },
}

impl RemoteState {
    pub(in crate::session) fn create_write_owner(&self, token: Token) -> Option<Token> {
        match &self.pending.get(&token)?.kind {
            RemoteKind::CreateWrite { owner_token, .. } => Some(*owner_token),
            _ => None,
        }
    }

    pub(in crate::session) fn begin_create_connection(&mut self, connection_id: &str) {
        self.creation_connection = Some(connection_id.to_owned());
    }

    pub(in crate::session) fn finish_create_connection(&mut self) {
        self.creation_connection = None;
    }

    pub(in crate::session) fn disable_oauth_provider(
        &mut self,
        ids: &[String],
        tokens: &mut TokenRegistry,
    ) -> Vec<Token> {
        let mut removed_http = Vec::new();
        self.pending.retain(|token, pending| {
            let keep = !ids.contains(&pending.connection.connection_id);
            if !keep {
                tokens.remove(*token);
                if pending.http {
                    removed_http.push(*token);
                }
            }
            keep
        });
        self.refreshes.retain(|id, refresh| {
            if !ids.contains(id) {
                return true;
            }
            if matches!(refresh.phase, RefreshPhase::Request) {
                removed_http.push(refresh.token);
            }
            if matches!(refresh.phase, RefreshPhase::Persist { claimed: true, .. }) {
                refresh.cancelled = true;
                true
            } else {
                tokens.remove(refresh.token);
                false
            }
        });
        self.credentials.retain(|id, _| !ids.contains(id));
        if self
            .browse
            .as_ref()
            .is_some_and(|browse| ids.contains(&browse.connection_id))
        {
            self.browse = None;
        }
        if self
            .creation_connection
            .as_ref()
            .is_some_and(|id| ids.contains(id))
        {
            self.creation_connection = None;
        }
        removed_http
    }

    pub(in crate::session) fn write_owner(&self, token: Token) -> Option<Token> {
        match &self.pending.get(&token)?.kind {
            RemoteKind::Write { owner_token, .. } => Some(*owner_token),
            _ => None,
        }
    }

    pub(in crate::session) fn backup_write_owner(&self, token: Token) -> Option<Token> {
        match &self.pending.get(&token)?.kind {
            RemoteKind::BackupWrite { owner_token, .. } => Some(*owner_token),
            _ => None,
        }
    }

    pub(in crate::session) fn revoke_on_lock(&mut self, tokens: &mut TokenRegistry) {
        let mut surviving_connections = std::collections::HashSet::new();
        self.pending.retain(|token, pending| {
            if pending.survives_lock {
                surviving_connections.insert(pending.connection.connection_id.clone());
                true
            } else {
                tokens.remove(*token);
                false
            }
        });
        self.refreshes.retain(|connection_id, refresh| {
            refresh.waiting.retain(|pending| pending.survives_lock);
            if !refresh.waiting.is_empty() && !refresh.cancelled {
                surviving_connections.insert(connection_id.clone());
                true
            } else if matches!(refresh.phase, RefreshPhase::Persist { claimed: true, .. }) {
                // The OS can still finish this store. Keep its account owned until receipt.
                refresh.cancelled = true;
                true
            } else {
                tokens.remove(refresh.token);
                false
            }
        });
        self.credentials
            .retain(|id, _| surviving_connections.contains(id));
        self.browse = None;
        self.creation_connection = None;
    }

    pub(in crate::session) fn revoke_all(&mut self, tokens: &mut TokenRegistry) {
        for token in self.pending.keys().copied() {
            tokens.remove(token);
        }
        self.pending.clear();
        self.refreshes.retain(|_, refresh| {
            if matches!(refresh.phase, RefreshPhase::Persist { claimed: true, .. }) {
                refresh.cancelled = true;
                true
            } else {
                tokens.remove(refresh.token);
                false
            }
        });
        self.credentials.clear();
        self.browse = None;
        self.creation_connection = None;
    }

    pub(in crate::session) fn cancel_backup_owner(
        &mut self,
        owner_token: Token,
        tokens: &mut TokenRegistry,
    ) -> Vec<Token> {
        let mut removed_http = Vec::new();
        self.pending.retain(|token, pending| {
            if pending.backup_owner() == Some(owner_token) {
                tokens.remove(*token);
                if pending.http {
                    removed_http.push(*token);
                }
                false
            } else {
                true
            }
        });
        self.refreshes.retain(|_, refresh| {
            refresh
                .waiting
                .retain(|pending| pending.backup_owner() != Some(owner_token));
            if !refresh.waiting.is_empty() {
                return true;
            }
            if matches!(refresh.phase, RefreshPhase::Request) {
                removed_http.push(refresh.token);
            }
            if matches!(refresh.phase, RefreshPhase::Persist { claimed: true, .. }) {
                refresh.cancelled = true;
                true
            } else {
                tokens.remove(refresh.token);
                false
            }
        });
        removed_http
    }

    pub(in crate::session) fn cancel_backups_for_connection(
        &mut self,
        connection_id: &str,
        tokens: &mut TokenRegistry,
    ) -> (Vec<Token>, Vec<Token>) {
        let mut removed_http = Vec::new();
        let mut cancelled_owners = Vec::new();
        self.pending.retain(|token, pending| {
            if pending.connection.connection_id == connection_id
                && let Some(owner) = pending.backup_owner()
            {
                cancelled_owners.push(owner);
                tokens.remove(*token);
                if pending.http {
                    removed_http.push(*token);
                }
                false
            } else {
                true
            }
        });
        self.refreshes.retain(|id, refresh| {
            if id != connection_id {
                return true;
            }
            refresh.waiting.retain(|pending| {
                if let Some(owner) = pending.backup_owner() {
                    cancelled_owners.push(owner);
                    false
                } else {
                    true
                }
            });
            if !refresh.waiting.is_empty() {
                return true;
            }
            if matches!(refresh.phase, RefreshPhase::Request) {
                removed_http.push(refresh.token);
            }
            if matches!(refresh.phase, RefreshPhase::Persist { claimed: true, .. }) {
                refresh.cancelled = true;
                true
            } else {
                tokens.remove(refresh.token);
                false
            }
        });
        (removed_http, cancelled_owners)
    }

    pub(in crate::session) fn forget_connection(&mut self, connection_id: &str) {
        self.credentials.remove(connection_id);
        if self
            .browse
            .as_ref()
            .is_some_and(|browse| browse.connection_id == connection_id)
        {
            self.browse = None;
        }
    }

    pub(in crate::session) fn cancel_access_reads(
        &mut self,
        owner_tokens: &std::collections::HashSet<Token>,
        tokens: &mut TokenRegistry,
    ) -> Vec<Token> {
        let mut removed_http = Vec::new();
        self.pending.retain(|token, pending| {
            let matches = matches!(
                pending.kind,
                RemoteKind::Read {
                    owner_token,
                    owner: ReadOwner::Access,
                    ..
                } if owner_tokens.contains(&owner_token)
            );
            if matches {
                tokens.remove(*token);
                if pending.http {
                    removed_http.push(*token);
                }
            }
            !matches
        });
        self.refreshes.retain(|_, refresh| {
            refresh.waiting.retain(|pending| {
                !matches!(
                    pending.kind,
                    RemoteKind::Read {
                        owner_token,
                        owner: ReadOwner::Access,
                        ..
                    } if owner_tokens.contains(&owner_token)
                )
            });
            if !refresh.waiting.is_empty() {
                return true;
            }
            if matches!(refresh.phase, RefreshPhase::Request) {
                removed_http.push(refresh.token);
            }
            if matches!(refresh.phase, RefreshPhase::Persist { claimed: true, .. }) {
                refresh.cancelled = true;
                true
            } else {
                tokens.remove(refresh.token);
                false
            }
        });
        removed_http
    }

    pub(in crate::session) fn has_refresh(&self, connection_id: &str) -> bool {
        self.refreshes.contains_key(connection_id)
    }

    #[cfg(test)]
    pub(in crate::session) fn has_credential(&self, connection_id: &str) -> bool {
        self.credentials.contains_key(connection_id)
    }

    #[cfg(test)]
    pub(in crate::session) fn insert_test_refresh(
        &mut self,
        connection_id: String,
        token: Token,
        epoch: u64,
    ) {
        self.refreshes.insert(
            connection_id,
            PendingRefresh {
                token,
                op_id: 1,
                epoch,
                previous: OAuthSecret {
                    access_token: Zeroizing::new("prev".into()),
                    refresh_token: Zeroizing::new("prev-ref".into()),
                    expires_at_ms: 1_000,
                },
                waiting: Vec::new(),
                phase: RefreshPhase::Request,
                cancelled: false,
            },
        );
    }

    pub(in crate::session) fn cached_refreshed_secret(
        &self,
        connection_id: &str,
        previous_access_token: &str,
    ) -> Option<OAuthSecret> {
        let credential = self.credentials.get(connection_id)?;
        (credential.generation > 0
            && credential.secret.access_token.as_str() != previous_access_token)
            .then(|| credential.secret.clone())
    }

    pub(in crate::session) fn store_refreshed_credential(
        &mut self,
        connection_id: String,
        secret: OAuthSecret,
    ) -> bool {
        let Some(generation) = self
            .credentials
            .get(&connection_id)
            .map_or(Some(1), |credential| credential.generation.checked_add(1))
        else {
            return false;
        };
        self.credentials
            .insert(connection_id, Credential { secret, generation });
        true
    }

    pub(in crate::session) fn connection_is_active(&self, connection_id: &str) -> bool {
        self.pending
            .values()
            .any(|pending| pending.connection.connection_id == connection_id)
            || self.refreshes.contains_key(connection_id)
            || self.relocate_refreshes.contains(connection_id)
            || self.creation_connection.as_deref() == Some(connection_id)
    }

    pub(in crate::session) fn connection_is_active_non_backup(&self, connection_id: &str) -> bool {
        self.pending.values().any(|pending| {
            pending.connection.connection_id == connection_id
                && !matches!(pending.kind, RemoteKind::BackupWrite { .. })
        }) || self.refreshes.get(connection_id).is_some_and(|refresh| {
            matches!(refresh.phase, RefreshPhase::Persist { claimed: true, .. })
                || refresh
                    .waiting
                    .iter()
                    .any(|pending| !matches!(pending.kind, RemoteKind::BackupWrite { .. }))
        }) || self.relocate_refreshes.contains(connection_id)
            || self.creation_connection.as_deref() == Some(connection_id)
    }

    pub(in crate::session) fn http_task_survives_lock(&self, token: Token) -> bool {
        self.pending
            .get(&token)
            .is_some_and(|pending| pending.survives_lock)
            || self.refreshes.values().any(|refresh| {
                refresh.token == token
                    && !refresh.cancelled
                    && refresh.waiting.iter().any(|pending| pending.survives_lock)
            })
    }

    pub(in crate::session) fn owns(&self, outcome: &Outcome) -> bool {
        match outcome {
            Outcome::KeychainRead { token, .. } => {
                self.pending.get(token).is_some_and(|pending| !pending.http)
            }
            Outcome::KeychainStored { token, .. } => self.refreshes.values().any(|refresh| {
                refresh.token == *token && matches!(refresh.phase, RefreshPhase::Persist { .. })
            }),
            _ => false,
        }
    }

    pub(in crate::session) fn owns_http(&self, token: Token) -> bool {
        self.pending.get(&token).is_some_and(|pending| pending.http)
            || self.refreshes.values().any(|refresh| {
                refresh.token == token && matches!(refresh.phase, RefreshPhase::Request)
            })
    }

    pub(in crate::session) fn claim_refresh(&mut self, token: Token, epoch: u64) -> Option<bool> {
        let refresh = self
            .refreshes
            .values_mut()
            .find(|refresh| refresh.token == token)?;
        let survives = refresh.survives_lock();
        let refresh_epoch = refresh.epoch;
        let cancelled = refresh.cancelled;
        Some(match &mut refresh.phase {
            RefreshPhase::Persist { claimed, .. }
                if (survives || refresh_epoch == epoch) && !cancelled && !*claimed =>
            {
                *claimed = true;
                true
            }
            _ => false,
        })
    }
}

pub(in crate::session) fn protocol_error(error: WebDavError) -> RemoteError {
    match error {
        WebDavError::InvalidPath => RemoteError::InvalidPath,
        WebDavError::InvalidConnection => RemoteError::InvalidConnection,
        WebDavError::InvalidResponse => RemoteError::InvalidResponse,
        WebDavError::TooLarge => RemoteError::TooLarge,
        WebDavError::AuthExpired => RemoteError::AuthExpired,
        WebDavError::NotFound => RemoteError::NotFound,
        WebDavError::NetworkUnavailable | WebDavError::OutcomeUncertain => {
            RemoteError::NetworkUnavailable
        }
        WebDavError::Conflict | WebDavError::Unsupported => RemoteError::Unsupported,
    }
}

pub(in crate::session) fn transport_error(error: HttpError) -> RemoteError {
    match error {
        HttpError::InvalidUrl => RemoteError::InvalidUrl,
        HttpError::PlaintextDisallowed => RemoteError::InsecureTransport,
        HttpError::Tls => RemoteError::TlsFailed,
        HttpError::TooLarge => RemoteError::TooLarge,
        HttpError::Network
        | HttpError::Timeout
        | HttpError::TooManyRedirects
        | HttpError::OutcomeUncertain => RemoteError::NetworkUnavailable,
        HttpError::Unsupported => RemoteError::Unsupported,
    }
}

pub(in crate::session) fn open_error(error: RemoteError) -> OpenError {
    match error {
        RemoteError::NotFound => OpenError::NotFound,
        RemoteError::AuthExpired => OpenError::PermissionDenied,
        RemoteError::TooLarge => OpenError::Read(ReadError::TooLarge),
        RemoteError::Unsupported => OpenError::Unsupported,
        RemoteError::NetworkUnavailable => OpenError::NetworkUnavailable,
        RemoteError::TlsFailed => OpenError::TlsFailed,
        RemoteError::InvalidResponse
        | RemoteError::InvalidPath
        | RemoteError::InvalidUrl
        | RemoteError::InsecureTransport
        | RemoteError::InvalidConnection => OpenError::InvalidResponse,
        _ => OpenError::Io,
    }
}

pub(in crate::session) fn file_error(error: RemoteError) -> FileError {
    match error {
        RemoteError::NotFound => FileError::NotFound,
        RemoteError::AuthExpired => FileError::PermissionDenied,
        RemoteError::TooLarge => FileError::TooLarge,
        RemoteError::Unsupported => FileError::Unsupported,
        _ => FileError::Io,
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RemoteSubmitError {
    Remote(RemoteError),
    AccessIssue {
        issue: AccessIssue,
        unavailable_reason: Option<crate::UnavailableReason>,
    },
    OAuthDisabled {
        provider: OAuthProviderKind,
    },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RemoteSubmitKind {
    AddWebDav,
    ReauthorizeWebDav {
        connection_id: String,
        from_browser: bool,
        browse_folder: String,
        modal_reauthorize: bool,
    },
    ConnectOAuth {
        provider: OAuthProviderKind,
    },
    ReauthorizeOAuth {
        provider: OAuthProviderKind,
        connection_id: String,
        from_browser: bool,
        browse_folder: String,
    },
    BrowseFolder {
        connection_id: String,
        folder_path: String,
    },
    OpenVault,
    RecoverAccess {
        action: AccessActionKind,
    },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RemoteSubmitNavigation {
    Unchanged,
    Connections,
    Browser {
        connection_id: String,
        browse_folder: String,
    },
    Close,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RemoteSubmitOutcome {
    pub navigation: RemoteSubmitNavigation,
    pub error: Option<RemoteSubmitError>,
    pub clear_credentials: bool,
    pub connections_changed: bool,
    pub needs_access_refresh: bool,
    pub cancelled: bool,
}

/// Maps a persisted vault unavailability reason to the controller's remote error domain.
pub fn remote_error_for_unavailable(reason: crate::UnavailableReason) -> RemoteError {
    match reason {
        crate::UnavailableReason::AuthExpired => RemoteError::AuthExpired,
        crate::UnavailableReason::NetworkUnavailable => RemoteError::NetworkUnavailable,
        crate::UnavailableReason::NotFound => RemoteError::NotFound,
        crate::UnavailableReason::PermissionDenied | crate::UnavailableReason::Unreadable => {
            RemoteError::InvalidResponse
        }
    }
}

pub(super) fn receipt_token(receipt: &Receipt) -> Option<Token> {
    match receipt {
        Receipt::KeychainRead { token, .. }
        | Receipt::HttpResponse { token, .. }
        | Receipt::KeychainStored { token, .. } => Some(*token),
        _ => None,
    }
}
