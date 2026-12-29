//! Remote selection projections. HTTP requests, credentials and versions stay in Rust.

use keeva_core::{self as domain, connections::ConnectionKind, remote};

use super::access::AccessIssue;
use super::session::core;
use super::ui::dispatch_reply_wait_events;
use super::vault::UnavailableReasonView;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum VaultSourceKindView {
    Local,
    WebDav,
    Dropbox,
    OneDrive,
}

impl From<domain::VaultSourceKind> for VaultSourceKindView {
    fn from(value: domain::VaultSourceKind) -> Self {
        match value {
            domain::VaultSourceKind::Local => Self::Local,
            domain::VaultSourceKind::WebDav => Self::WebDav,
            domain::VaultSourceKind::Dropbox => Self::Dropbox,
            domain::VaultSourceKind::OneDrive => Self::OneDrive,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConnectionKindView {
    WebDav,
    Dropbox,
    OneDrive,
}

impl From<ConnectionKind> for ConnectionKindView {
    fn from(value: ConnectionKind) -> Self {
        match value {
            ConnectionKind::WebDav => Self::WebDav,
            ConnectionKind::Dropbox => Self::Dropbox,
            ConnectionKind::OneDrive => Self::OneDrive,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OAuthProviderKindView {
    Dropbox,
    OneDrive,
}

impl From<domain::OAuthProviderKind> for OAuthProviderKindView {
    fn from(value: domain::OAuthProviderKind) -> Self {
        match value {
            domain::OAuthProviderKind::Dropbox => Self::Dropbox,
            domain::OAuthProviderKind::OneDrive => Self::OneDrive,
        }
    }
}

impl From<OAuthProviderKindView> for domain::OAuthProviderKind {
    fn from(value: OAuthProviderKindView) -> Self {
        match value {
            OAuthProviderKindView::Dropbox => Self::Dropbox,
            OAuthProviderKindView::OneDrive => Self::OneDrive,
        }
    }
}

pub struct ConnectionSummaryView {
    pub id: String,
    pub kind: ConnectionKindView,
    pub display_name: String,
    pub subtitle: Option<String>,
    pub auth_expired: bool,
    pub lan_http: Option<bool>,
}

impl From<domain::ConnectionSummary> for ConnectionSummaryView {
    fn from(value: domain::ConnectionSummary) -> Self {
        Self {
            id: value.id,
            kind: value.kind.into(),
            display_name: value.display_name,
            subtitle: value.subtitle,
            auth_expired: value.auth_expired,
            lan_http: value.lan_http.then_some(true),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RemoteEntryKindView {
    Folder,
    Vault,
}

impl From<remote::RemoteEntryKind> for RemoteEntryKindView {
    fn from(value: remote::RemoteEntryKind) -> Self {
        match value {
            remote::RemoteEntryKind::Folder => Self::Folder,
            remote::RemoteEntryKind::Vault => Self::Vault,
        }
    }
}

pub struct RemoteEntryView {
    pub path: String,
    pub display_name: String,
    pub kind: RemoteEntryKindView,
    pub file_id: Option<String>,
}

impl From<remote::RemoteEntry> for RemoteEntryView {
    fn from(value: remote::RemoteEntry) -> Self {
        Self {
            path: value.path,
            display_name: value.display_name,
            kind: value.kind.into(),
            file_id: value.file_id,
        }
    }
}

pub struct RemoteBreadcrumbView {
    pub label: String,
    pub path: String,
}

impl From<remote::RemoteBreadcrumb> for RemoteBreadcrumbView {
    fn from(value: remote::RemoteBreadcrumb) -> Self {
        Self {
            label: value.label,
            path: value.path,
        }
    }
}

pub struct RemoteBrowseView {
    pub connection_id: String,
    pub folder_path: String,
    pub display_path: String,
    pub breadcrumbs: Vec<RemoteBreadcrumbView>,
    pub entries: Vec<RemoteEntryView>,
}

impl From<remote::RemoteBrowse> for RemoteBrowseView {
    fn from(value: remote::RemoteBrowse) -> Self {
        Self {
            connection_id: value.connection_id,
            folder_path: value.folder_path,
            display_path: value.display_path,
            breadcrumbs: value.breadcrumbs.into_iter().map(Into::into).collect(),
            entries: value.entries.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RemoteErrorView {
    InvalidUrl,
    InvalidPath,
    InvalidResponse,
    TooLarge,
    TlsFailed,
    InsecureTransport,
    InvalidConnection,
    NotStarted,
    Busy,
    Keychain,
    Storage,
    NotFound,
    Unsupported,
    DropboxNotConfigured,
    OneDriveNotConfigured,
    AuthExpired,
    NetworkUnavailable,
}

impl From<domain::RemoteError> for RemoteErrorView {
    fn from(value: domain::RemoteError) -> Self {
        match value {
            domain::RemoteError::InvalidUrl => Self::InvalidUrl,
            domain::RemoteError::InvalidPath => Self::InvalidPath,
            domain::RemoteError::InvalidResponse => Self::InvalidResponse,
            domain::RemoteError::TooLarge => Self::TooLarge,
            domain::RemoteError::TlsFailed => Self::TlsFailed,
            domain::RemoteError::InsecureTransport => Self::InsecureTransport,
            domain::RemoteError::InvalidConnection => Self::InvalidConnection,
            domain::RemoteError::NotStarted => Self::NotStarted,
            domain::RemoteError::Busy => Self::Busy,
            domain::RemoteError::Keychain => Self::Keychain,
            domain::RemoteError::Storage => Self::Storage,
            domain::RemoteError::NotFound => Self::NotFound,
            domain::RemoteError::Unsupported => Self::Unsupported,
            domain::RemoteError::DropboxNotConfigured => Self::DropboxNotConfigured,
            domain::RemoteError::OneDriveNotConfigured => Self::OneDriveNotConfigured,
            domain::RemoteError::AuthExpired => Self::AuthExpired,
            domain::RemoteError::NetworkUnavailable => Self::NetworkUnavailable,
        }
    }
}

impl From<RemoteErrorView> for domain::RemoteError {
    fn from(value: RemoteErrorView) -> Self {
        match value {
            RemoteErrorView::InvalidUrl => Self::InvalidUrl,
            RemoteErrorView::InvalidPath => Self::InvalidPath,
            RemoteErrorView::InvalidResponse => Self::InvalidResponse,
            RemoteErrorView::TooLarge => Self::TooLarge,
            RemoteErrorView::TlsFailed => Self::TlsFailed,
            RemoteErrorView::InsecureTransport => Self::InsecureTransport,
            RemoteErrorView::InvalidConnection => Self::InvalidConnection,
            RemoteErrorView::NotStarted => Self::NotStarted,
            RemoteErrorView::Busy => Self::Busy,
            RemoteErrorView::Keychain => Self::Keychain,
            RemoteErrorView::Storage => Self::Storage,
            RemoteErrorView::NotFound => Self::NotFound,
            RemoteErrorView::Unsupported => Self::Unsupported,
            RemoteErrorView::DropboxNotConfigured => Self::DropboxNotConfigured,
            RemoteErrorView::OneDriveNotConfigured => Self::OneDriveNotConfigured,
            RemoteErrorView::AuthExpired => Self::AuthExpired,
            RemoteErrorView::NetworkUnavailable => Self::NetworkUnavailable,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RemoteSubmitErrorView {
    Remote {
        error: RemoteErrorView,
    },
    AccessIssue {
        issue: AccessIssue,
        unavailable_reason: Option<UnavailableReasonView>,
    },
    OAuthDisabled {
        provider: OAuthProviderKindView,
    },
}

impl From<domain::RemoteSubmitError> for RemoteSubmitErrorView {
    fn from(value: domain::RemoteSubmitError) -> Self {
        match value {
            domain::RemoteSubmitError::Remote(error) => Self::Remote {
                error: error.into(),
            },
            domain::RemoteSubmitError::AccessIssue {
                issue,
                unavailable_reason,
            } => Self::AccessIssue {
                issue: issue.into(),
                unavailable_reason: unavailable_reason.map(Into::into),
            },
            domain::RemoteSubmitError::OAuthDisabled { provider } => Self::OAuthDisabled {
                provider: provider.into(),
            },
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RemoteSubmitNavigationView {
    Unchanged,
    Connections,
    Browser {
        connection_id: String,
        browse_folder: String,
    },
    Close,
}

impl From<domain::RemoteSubmitNavigation> for RemoteSubmitNavigationView {
    fn from(value: domain::RemoteSubmitNavigation) -> Self {
        match value {
            domain::RemoteSubmitNavigation::Unchanged => Self::Unchanged,
            domain::RemoteSubmitNavigation::Connections => Self::Connections,
            domain::RemoteSubmitNavigation::Browser {
                connection_id,
                browse_folder,
            } => Self::Browser {
                connection_id,
                browse_folder,
            },
            domain::RemoteSubmitNavigation::Close => Self::Close,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DeleteConnectionOutcomeView {
    Deleted,
    Failed { error: RemoteErrorView },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RemoteSubmitOutcomeView {
    pub navigation: RemoteSubmitNavigationView,
    pub error: Option<RemoteSubmitErrorView>,
    pub clear_credentials: bool,
    pub connections_changed: bool,
    pub needs_access_refresh: bool,
    pub cancelled: bool,
    pub remote_browse_changed: bool,
}

impl From<domain::RemoteSubmitOutcome> for RemoteSubmitOutcomeView {
    fn from(value: domain::RemoteSubmitOutcome) -> Self {
        Self {
            navigation: value.navigation.into(),
            error: value.error.map(Into::into),
            clear_credentials: value.clear_credentials,
            connections_changed: value.connections_changed,
            needs_access_refresh: value.needs_access_refresh,
            cancelled: value.cancelled,
            remote_browse_changed: false,
        }
    }
}

pub(crate) fn resolve_remote_events(
    target: &domain::Core,
    kind: &domain::RemoteSubmitKind,
    events: &[domain::Event],
) -> RemoteSubmitOutcomeView {
    let mut outcome = RemoteSubmitOutcomeView::from(target.resolve_remote_submit(kind, events));
    outcome.remote_browse_changed = events
        .iter()
        .any(|e| matches!(e, domain::Event::RemoteBrowseChanged));
    outcome
}

#[flutter_rust_bridge::frb(sync)]
pub fn is_lan_http_webdav_url(url: String) -> bool {
    remote::normalize_webdav_base_url(&url).is_ok_and(|u| u.starts_with("http://"))
}

#[flutter_rust_bridge::frb(sync)]
pub fn list_connections() -> Vec<ConnectionSummaryView> {
    core()
        .list_connections()
        .into_iter()
        .map(Into::into)
        .collect()
}

/// The form values are transient. No credential or server URL is projected back to Dart.
pub fn add_webdav_connection(
    display_name: String,
    base_url: String,
    username: String,
    password: String,
) -> Result<RemoteSubmitOutcomeView, RemoteErrorView> {
    let events = dispatch_reply_wait_events(
        core()
            .add_webdav_connection(
                display_name,
                base_url,
                domain::Zeroizing::new(username),
                domain::Zeroizing::new(password),
            )
            .map_err(RemoteErrorView::from)?,
    );
    Ok(resolve_remote_events(
        core(),
        &domain::RemoteSubmitKind::AddWebDav,
        &events,
    ))
}

pub fn update_webdav_credentials(
    connection_id: String,
    username: String,
    password: String,
    from_browser: bool,
    browse_folder: String,
    modal_reauthorize: bool,
) -> Result<RemoteSubmitOutcomeView, RemoteErrorView> {
    let events = dispatch_reply_wait_events(
        core()
            .update_webdav_credentials(
                &connection_id,
                domain::Zeroizing::new(username),
                domain::Zeroizing::new(password),
            )
            .map_err(RemoteErrorView::from)?,
    );
    Ok(resolve_remote_events(
        core(),
        &domain::RemoteSubmitKind::ReauthorizeWebDav {
            connection_id,
            from_browser,
            browse_folder,
            modal_reauthorize,
        },
        &events,
    ))
}

pub fn reauthorize_oauth_connection(
    provider: OAuthProviderKindView,
    connection_id: String,
    from_browser: bool,
    browse_folder: String,
) -> Result<RemoteSubmitOutcomeView, RemoteErrorView> {
    let provider: domain::OAuthProviderKind = provider.into();
    let events = dispatch_reply_wait_events(
        core()
            .reauthorize_oauth_connection(provider, &connection_id)
            .map_err(RemoteErrorView::from)?,
    );
    Ok(resolve_remote_events(
        core(),
        &domain::RemoteSubmitKind::ReauthorizeOAuth {
            provider,
            connection_id,
            from_browser,
            browse_folder,
        },
        &events,
    ))
}

pub(crate) fn begin_oauth_connect_with(
    target: &domain::Core,
    provider: OAuthProviderKindView,
) -> Result<RemoteSubmitOutcomeView, RemoteSubmitErrorView> {
    let provider: domain::OAuthProviderKind = provider.into();
    let events = dispatch_reply_wait_events(
        target
            .begin_oauth_connect(provider)
            .map_err(RemoteSubmitErrorView::from)?,
    );
    Ok(resolve_remote_events(
        target,
        &domain::RemoteSubmitKind::ConnectOAuth { provider },
        &events,
    ))
}

pub fn begin_oauth_connect(
    provider: OAuthProviderKindView,
) -> Result<RemoteSubmitOutcomeView, RemoteSubmitErrorView> {
    begin_oauth_connect_with(core(), provider)
}

#[flutter_rust_bridge::frb(sync)]
pub fn remote_error_for_unavailable(reason: UnavailableReasonView) -> RemoteErrorView {
    domain::remote_error_for_unavailable(reason.into()).into()
}

fn delete_connection_outcome_from_events(events: &[domain::Event]) -> DeleteConnectionOutcomeView {
    if let Some(error) = events.iter().rev().find_map(|e| match e {
        domain::Event::ConnectionFailed(err) => Some((*err).into()),
        _ => None,
    }) {
        return DeleteConnectionOutcomeView::Failed { error };
    }
    if events
        .iter()
        .any(|e| matches!(e, domain::Event::ConnectionsChanged))
    {
        return DeleteConnectionOutcomeView::Deleted;
    }
    DeleteConnectionOutcomeView::Failed {
        error: RemoteErrorView::Storage,
    }
}

pub fn delete_connection(
    connection_id: String,
) -> Result<DeleteConnectionOutcomeView, RemoteErrorView> {
    let events = dispatch_reply_wait_events(
        core()
            .delete_connection(&connection_id)
            .map_err(RemoteErrorView::from)?,
    );
    Ok(delete_connection_outcome_from_events(&events))
}

pub fn browse_remote_folder(
    connection_id: String,
    folder_path: String,
) -> Result<RemoteSubmitOutcomeView, RemoteErrorView> {
    let events = dispatch_reply_wait_events(
        core()
            .browse_remote_folder(&connection_id, &folder_path)
            .map_err(RemoteErrorView::from)?,
    );
    Ok(resolve_remote_events(
        core(),
        &domain::RemoteSubmitKind::BrowseFolder {
            connection_id,
            folder_path,
        },
        &events,
    ))
}

#[flutter_rust_bridge::frb(sync)]
pub fn remote_browse() -> Option<RemoteBrowseView> {
    core().remote_browse().map(Into::into)
}

pub fn open_remote_vault(
    connection_id: String,
    path: String,
    file_id: Option<String>,
    now_ms: Option<u64>,
) -> Result<RemoteSubmitOutcomeView, RemoteErrorView> {
    let now_ms = now_ms.unwrap_or_else(crate::runtime::wake::now_wall_ms);
    let events = dispatch_reply_wait_events(
        core()
            .open_remote_entry(&connection_id, &path, file_id.as_deref(), now_ms)
            .map_err(RemoteErrorView::from)?,
    );
    Ok(resolve_remote_events(
        core(),
        &domain::RemoteSubmitKind::OpenVault,
        &events,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remote_browse_projection_keeps_selection_identity_without_remote_versions() {
        let view = RemoteBrowseView::from(remote::RemoteBrowse {
            connection_id: "synthetic-connection".into(),
            folder_path: "/synthetic".into(),
            display_path: "/synthetic".into(),
            breadcrumbs: vec![
                remote::RemoteBreadcrumb {
                    label: "Synthetic".into(),
                    path: "/".into(),
                },
                remote::RemoteBreadcrumb {
                    label: "synthetic".into(),
                    path: "/synthetic".into(),
                },
            ],
            entries: vec![
                remote::RemoteEntry {
                    path: "/synthetic/nested".into(),
                    display_name: "nested".into(),
                    kind: remote::RemoteEntryKind::Folder,
                    file_id: None,
                    remote_version: None,
                },
                remote::RemoteEntry {
                    path: "/synthetic/vault.kdbx".into(),
                    display_name: "vault.kdbx".into(),
                    kind: remote::RemoteEntryKind::Vault,
                    file_id: Some("id:synthetic-file".into()),
                    remote_version: Some(domain::RemoteVersion("synthetic-revision".into())),
                },
            ],
        });
        assert_eq!(view.connection_id, "synthetic-connection");
        assert_eq!(view.folder_path, "/synthetic");
        assert_eq!(view.entries.len(), 2);
        assert_eq!(view.entries[0].kind, RemoteEntryKindView::Folder);
        assert!(view.entries[0].file_id.is_none());
        assert_eq!(view.entries[1].kind, RemoteEntryKindView::Vault);
        assert_eq!(view.entries[1].path, "/synthetic/vault.kdbx");
        assert_eq!(view.entries[1].display_name, "vault.kdbx");
        assert_eq!(
            view.entries[1].file_id.as_deref(),
            Some("id:synthetic-file")
        );
    }

    #[test]
    fn connection_projection_keeps_the_core_kind_and_display_name() {
        for (kind, expected) in [
            (ConnectionKind::WebDav, ConnectionKindView::WebDav),
            (ConnectionKind::Dropbox, ConnectionKindView::Dropbox),
            (ConnectionKind::OneDrive, ConnectionKindView::OneDrive),
        ] {
            let view = ConnectionSummaryView::from(domain::ConnectionSummary {
                id: "synthetic-connection".into(),
                kind,
                display_name: "Synthetic source".into(),
                subtitle: Some("synthetic.example".into()),
                auth_expired: false,
                lan_http: false,
            });
            assert_eq!(view.id, "synthetic-connection");
            assert_eq!(view.kind, expected);
            assert_eq!(view.display_name, "Synthetic source");
            assert_eq!(view.subtitle.as_deref(), Some("synthetic.example"));
            assert!(!view.auth_expired);
            assert_eq!(view.lan_http, None);
        }
        assert!(is_lan_http_webdav_url(
            "http://192.168.1.20:5005/dav".into()
        ));
        assert!(is_lan_http_webdav_url("http://localhost:8080/dav".into()));
        assert!(!is_lan_http_webdav_url(
            "https://192.168.1.20:5005/dav".into()
        ));
        assert!(!is_lan_http_webdav_url("http://example.com/dav".into()));
    }

    #[test]
    fn remote_submit_projection_and_unavailable_mapping_delegate_to_core() {
        use crate::api::vault::UnavailableReasonView;

        assert_eq!(
            remote_error_for_unavailable(UnavailableReasonView::AuthExpired),
            RemoteErrorView::AuthExpired
        );
        assert_eq!(
            remote_error_for_unavailable(UnavailableReasonView::NetworkUnavailable),
            RemoteErrorView::NetworkUnavailable
        );
        assert_eq!(
            remote_error_for_unavailable(UnavailableReasonView::NotFound),
            RemoteErrorView::NotFound
        );
        assert_eq!(
            remote_error_for_unavailable(UnavailableReasonView::Unreadable),
            RemoteErrorView::InvalidResponse
        );

        let local = domain::Core::with_config(domain::CoreConfig {
            dropbox_client_id: None,
            ..domain::CoreConfig::default()
        });
        assert_eq!(
            begin_oauth_connect_with(&local, OAuthProviderKindView::Dropbox).err(),
            Some(RemoteSubmitErrorView::OAuthDisabled {
                provider: OAuthProviderKindView::Dropbox,
            })
        );

        let added = resolve_remote_events(
            &local,
            &domain::RemoteSubmitKind::AddWebDav,
            &[domain::Event::ConnectionAdded {
                id: "conn-1".into(),
            }],
        );
        assert_eq!(
            added.navigation,
            RemoteSubmitNavigationView::Browser {
                connection_id: "conn-1".into(),
                browse_folder: "/".into(),
            }
        );
        assert!(added.clear_credentials);
        assert!(added.connections_changed);
        assert!(!added.remote_browse_changed);
        assert_eq!(added.error, None);

        let cancelled = resolve_remote_events(
            &local,
            &domain::RemoteSubmitKind::ConnectOAuth {
                provider: domain::OAuthProviderKind::Dropbox,
            },
            &[domain::Event::OAuthAuthCancelled],
        );
        assert!(cancelled.cancelled);
        assert!(!cancelled.remote_browse_changed);
        assert_eq!(cancelled.navigation, RemoteSubmitNavigationView::Unchanged);

        let recovered = resolve_remote_events(
            &local,
            &domain::RemoteSubmitKind::RecoverAccess {
                action: domain::AccessActionKind::Retry,
            },
            &[domain::Event::RemoteVaultOpened {
                id: "vault-1".into(),
            }],
        );
        assert_eq!(recovered.navigation, RemoteSubmitNavigationView::Close);
        assert!(recovered.needs_access_refresh);
        assert!(!recovered.remote_browse_changed);

        let browsed = resolve_remote_events(
            &local,
            &domain::RemoteSubmitKind::BrowseFolder {
                connection_id: "conn-1".into(),
                folder_path: "/synthetic".into(),
            },
            &[domain::Event::RemoteBrowseChanged],
        );
        assert!(browsed.remote_browse_changed);
    }

    #[test]
    fn delete_connection_outcome_prioritizes_failure_and_defaults_empty_to_storage() {
        assert_eq!(
            delete_connection_outcome_from_events(&[]),
            DeleteConnectionOutcomeView::Failed {
                error: RemoteErrorView::Storage,
            }
        );
        assert_eq!(
            delete_connection_outcome_from_events(&[domain::Event::ConnectionsChanged]),
            DeleteConnectionOutcomeView::Deleted
        );
        assert_eq!(
            delete_connection_outcome_from_events(&[
                domain::Event::ConnectionsChanged,
                domain::Event::ConnectionFailed(domain::RemoteError::Keychain),
            ]),
            DeleteConnectionOutcomeView::Failed {
                error: RemoteErrorView::Keychain,
            }
        );
    }
}
