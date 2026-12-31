use super::*;
use crate::UnavailableReason;
use crate::connections::{ConnectionRecord, OAuthProviderKind};
use crate::remote::VaultSource;

#[test]
fn remote_error_mapping_and_dropbox_disabled_projection() {
    assert_eq!(
        remote_error_for_unavailable(UnavailableReason::AuthExpired),
        RemoteError::AuthExpired
    );
    assert_eq!(
        remote_error_for_unavailable(UnavailableReason::NetworkUnavailable),
        RemoteError::NetworkUnavailable
    );
    assert_eq!(
        remote_error_for_unavailable(UnavailableReason::NotFound),
        RemoteError::NotFound
    );
    assert_eq!(
        remote_error_for_unavailable(UnavailableReason::PermissionDenied),
        RemoteError::InvalidResponse
    );
    assert_eq!(
        remote_error_for_unavailable(UnavailableReason::Unreadable),
        RemoteError::InvalidResponse
    );

    let _dir = tempfile::tempdir().unwrap();
    let core = Core::with_config(CoreConfig::default());
    core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
    assert_eq!(
        core.begin_dropbox_connect().err(),
        Some(RemoteSubmitError::OAuthDisabled {
            provider: OAuthProviderKind::Dropbox
        })
    );
    assert_eq!(
        core.begin_oauth_connect(OAuthProviderKind::OneDrive).err(),
        Some(RemoteSubmitError::OAuthDisabled {
            provider: OAuthProviderKind::OneDrive
        })
    );
}

#[test]
fn queue_remote_emits_noninteractive_keychain_get() {
    let _dir = tempfile::tempdir().unwrap();
    let core = Core::new();
    core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
    let local = core.local_data.get().unwrap();
    local
        .connections
        .upsert(ConnectionRecord::webdav(
            "conn-kget".into(),
            "Test".into(),
            "https://dav.example.com".into(),
            "remote-connection-v1:conn-kget".into(),
        ))
        .unwrap();
    let reply = core.browse_remote_folder("conn-kget", "/").unwrap();
    assert!(reply.effects.iter().any(|effect| matches!(
        effect,
        Effect::KeychainGet { account, interaction: KeychainInteraction::Silent, .. } if account == "remote-connection-v1:conn-kget"
    )));
}

#[test]
fn resolve_remote_submit_projects_navigation_and_errors_across_flows() {
    let _dir = tempfile::tempdir().unwrap();
    let core = Core::new();
    core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));

    let added = core.resolve_remote_submit(
        &RemoteSubmitKind::AddWebDav,
        &[
            Event::ConnectionsChanged,
            Event::ConnectionAdded {
                id: "conn-1".into(),
            },
        ],
    );
    assert_eq!(
        added,
        RemoteSubmitOutcome {
            navigation: RemoteSubmitNavigation::Browser {
                connection_id: "conn-1".into(),
                browse_folder: "/".into(),
            },
            error: None,
            clear_credentials: true,
            connections_changed: true,
            needs_access_refresh: false,
            cancelled: false,
        }
    );

    let cancelled = core.resolve_remote_submit(
        &RemoteSubmitKind::ConnectOAuth {
            provider: OAuthProviderKind::Dropbox,
        },
        &[Event::OAuthAuthCancelled],
    );
    assert_eq!(
        cancelled,
        RemoteSubmitOutcome {
            navigation: RemoteSubmitNavigation::Unchanged,
            error: None,
            clear_credentials: false,
            connections_changed: false,
            needs_access_refresh: false,
            cancelled: true,
        }
    );

    let reauth_ok = core.resolve_remote_submit(
        &RemoteSubmitKind::ReauthorizeWebDav {
            connection_id: "conn-1".into(),
            from_browser: false,
            browse_folder: "/".into(),
            modal_reauthorize: true,
        },
        &[
            Event::ConnectionUpdated {
                id: "conn-1".into(),
            },
            Event::RemoteReauthorized {
                id: "conn-1".into(),
            },
        ],
    );
    assert_eq!(
        reauth_ok,
        RemoteSubmitOutcome {
            navigation: RemoteSubmitNavigation::Close,
            error: None,
            clear_credentials: true,
            connections_changed: true,
            needs_access_refresh: false,
            cancelled: false,
        }
    );

    core.with(|s| {
        s.access.target = Some(RecentVault {
            id: "v1".into(),
            identity: None,
            key_file: None,
            source: VaultSource::WebDav {
                connection_id: "conn-1".into(),
                remote_path: "/v.kdbx".into(),
            },
            remote_version: None,
            display_name: None,
            file_name: Some("v.kdbx".into()),
            directory: "/".into(),
            kdbx_minor: None,
            kdf: None,
            unavailable_reason: Some(UnavailableReason::NetworkUnavailable),
            last_opened_ms: None,
            read_only: false,
            quick_unlock: None,
        });
    });
    let reauth_net_fail = core.resolve_remote_submit(
        &RemoteSubmitKind::ReauthorizeWebDav {
            connection_id: "conn-1".into(),
            from_browser: false,
            browse_folder: "/".into(),
            modal_reauthorize: true,
        },
        &[Event::ConnectionUpdated {
            id: "conn-1".into(),
        }],
    );
    assert_eq!(
        reauth_net_fail,
        RemoteSubmitOutcome {
            navigation: RemoteSubmitNavigation::Unchanged,
            error: Some(RemoteSubmitError::Remote(RemoteError::NetworkUnavailable)),
            clear_credentials: true,
            connections_changed: true,
            needs_access_refresh: true,
            cancelled: false,
        }
    );

    let opened = core.resolve_remote_submit(
        &RemoteSubmitKind::OpenVault,
        &[Event::RemoteVaultOpened { id: "v1".into() }],
    );
    assert_eq!(opened.navigation, RemoteSubmitNavigation::Close);
    assert!(opened.error.is_none());

    let recover_fail = core.resolve_remote_submit(
        &RemoteSubmitKind::RecoverAccess {
            action: AccessActionKind::Retry,
        },
        &[],
    );
    assert_eq!(
        recover_fail.error,
        Some(RemoteSubmitError::Remote(RemoteError::NetworkUnavailable))
    );

    core.with(|s| {
        s.access.target.as_mut().unwrap().unavailable_reason = None;
    });
    let recover_cache = core.resolve_remote_submit(
        &RemoteSubmitKind::RecoverAccess {
            action: AccessActionKind::OpenOfflineCache,
        },
        &[],
    );
    assert_eq!(recover_cache.navigation, RemoteSubmitNavigation::Close);
    assert!(recover_cache.error.is_none());
}

#[test]
fn oauth_refresh_upgrades_lock_survival_when_backup_joins_foreground_refresh() {
    use crate::http::{
        HttpMethod, HttpRequest, HttpTransport, HttpWireFailure, HttpWireRequest, HttpWireResponse,
        SliceWireBody, TransportPolicy,
    };
    use crate::remote::OAuthSecret;
    use crate::session::remote::types::{
        PendingRefresh, PendingRemote, RefreshPhase, RemoteKind, WritePhase,
    };

    struct StaticTransport(u16, &'static str);
    impl HttpTransport for StaticTransport {
        fn send_once(
            &self,
            _req: &HttpWireRequest<'_>,
        ) -> Result<HttpWireResponse, HttpWireFailure> {
            Ok(HttpWireResponse {
                status: self.0,
                headers: vec![(
                    "Content-Type".into(),
                    Zeroizing::new(b"application/json".to_vec()),
                )],
                body: Box::new(SliceWireBody::from_slice(self.1.as_bytes())),
            })
        }
    }

    let _dir = tempfile::tempdir().unwrap();
    let core = Core::with_config(CoreConfig {
        dropbox_client_id: Some("synthetic-dbx-id".into()),
        ..CoreConfig::default()
    });
    core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
    let conn = ConnectionRecord::dropbox(
        "conn-dbx".into(),
        "Dropbox".into(),
        "acct-1".into(),
        None,
        "remote-connection-v1:conn-dbx".into(),
    );
    core.local_data
        .get()
        .unwrap()
        .connections
        .upsert(conn.clone())
        .unwrap();

    let secret = OAuthSecret {
        access_token: Zeroizing::new("old-access".into()),
        refresh_token: Zeroizing::new("old-refresh".into()),
        expires_at_ms: 0,
    };
    let backup_token = core.with(|s| {
        let fg_token = s.tokens.issue(TokenOwner::Remote);
        let refresh_token = s.tokens.issue(TokenOwner::Remote);
        let fg = PendingRemote {
            epoch: s.epoch,
            survives_lock: false,
            connection: conn.clone(),
            kind: RemoteKind::Browse {
                folder_path: String::new(),
                entries: Vec::new(),
                pages: 0,
                entry_count: 0,
                cursor: None,
            },
            http: true,
            secret: Some(secret.clone()),
            credential_generation: 0,
            retried: false,
        };
        s.connections.remote.refreshes.insert(
            conn.connection_id.clone(),
            PendingRefresh {
                token: refresh_token,
                op_id: 1,
                epoch: s.epoch,
                previous: secret.clone(),
                waiting: vec![fg],
                phase: RefreshPhase::Request,
                cancelled: false,
            },
        );
        let req = HttpRequest {
            method: HttpMethod::Post,
            url: Zeroizing::new("https://api.dropboxapi.com/oauth2/token".into()),
            headers: Vec::new(),
            body: Zeroizing::new(Vec::new()),
            mutating: false,
            max_response_bytes: 64 * 1024,
            connect_timeout_ms: 5_000,
            total_timeout_ms: 10_000,
            transport_policy: TransportPolicy::HttpsOnly,
        };
        s.register_http_task_with_lock_survival(refresh_token, req, false);
        let owner = s.tokens.issue(TokenOwner::Backup);
        (fg_token, refresh_token, owner)
    });
    let (_fg_token, refresh_token, backup_owner) = backup_token;

    // Backup joins foreground refresh (via start_oauth_from_credential).
    let backup_pending = PendingRemote {
        epoch: core.with(|s| s.epoch),
        survives_lock: true,
        connection: conn.clone(),
        kind: RemoteKind::BackupWrite {
            owner_token: backup_owner,
            path: "/backup.kdbx".into(),
            bytes: Zeroizing::new(vec![1, 2, 3]),
            phase: WritePhase::Initial,
        },
        http: true,
        secret: Some(secret.clone()),
        credential_generation: 0,
        retried: false,
    };
    let _ = core.start_oauth_from_credential(backup_pending, secret, 10);

    // Queued HTTP task must be upgraded to survive lock and dynamic check must agree.
    core.with(|s| {
        assert!(
            s.connections
                .active_http_tasks
                .get(&refresh_token)
                .is_some_and(|t| t.survives_lock)
        );
        assert!(s.connections.remote.http_task_survives_lock(refresh_token));
    });

    // Lock the vault before run_http_task starts; refresh task and surviving waiter stay alive.
    let mut lock_reply = Reply::default();
    core.with(|s| {
        let _ = s.lock(&mut lock_reply, LockReason::Manual);
    });
    core.with(|s| {
        assert!(s.connections.active_http_tasks.contains_key(&refresh_token));
        let r = s.connections.remote.refreshes.get("conn-dbx").unwrap();
        assert_eq!(r.waiting.len(), 1);
        assert!(r.waiting[0].survives_lock);
    });

    // Running the refresh HTTP task produces KeychainStored instead of dropping the response.
    let transport = StaticTransport(
        200,
        r#"{"access_token":"new-access","token_type":"bearer","expires_in":14400,"account_id":"acct-1"}"#,
    );
    let reply = core.run_http_task(refresh_token, &transport, 20);
    assert!(
        reply
            .effects
            .iter()
            .any(|e| matches!(e, Effect::KeychainPut { .. })),
        "surviving refresh must proceed to persist refreshed token after lock"
    );
}
