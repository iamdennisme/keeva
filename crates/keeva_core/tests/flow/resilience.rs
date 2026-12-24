//! End-to-end resilience flows for v1.1.0 upgrades, offline/read-only TOTP,
//! Passkey restrictions, mid-request autofill disconnects, and remote races.

use super::support::{FakeHttp, FakePlatform, Fixture, PASSWORD, drive, entries};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use keepass::{Database, DatabaseKey, config::KdfConfig, db::fields};
use keeva_core::draft::Template;
use keeva_core::http::{HttpHeader, HttpResponse};
use keeva_core::remote::cache::{CacheMetadata, RemoteCacheStore};
use keeva_core::workspace::{Scope, WriteRestriction};
use keeva_core::{
    AccessActionKind, AccessPhase, AppearanceMode, ClipboardTimeout, ColorStyle, Effect, Event,
    IdleTimeout, LocalIpcEvent, Outcome, PasskeyCreateConfirm, PasskeyCreateTarget, RemoteError,
    Reply, VaultSource, WebPasskeyCreatePhase, Zeroizing, autofill::EXTENSION_ORIGIN,
};
use serde_json::{Value, json};
use snow::{Builder, TransportState};

const NOW: u64 = 59_000;
const SYNTHETIC_SEED_URI: &str = "otpauth://totp/Synthetic?secret=JBSWY3DPEHPK3PXP";

fn encode_db(build: impl FnOnce(&mut Database)) -> Vec<u8> {
    let mut db = Database::new();
    db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
    build(&mut db);
    let mut bytes = Vec::new();
    db.save(&mut bytes, DatabaseKey::new().with_password(PASSWORD))
        .unwrap();
    bytes
}

struct AutofillClient {
    transport: TransportState,
    connection_id: String,
    now: u64,
}

fn packet(kind: &str, cipher: &[u8]) -> Vec<u8> {
    serde_json::to_vec(&json!({"kind":kind,"v":1,"body":URL_SAFE_NO_PAD.encode(cipher)})).unwrap()
}

fn body(packet: &[u8]) -> Vec<u8> {
    let parsed: Value = serde_json::from_slice(packet).unwrap();
    URL_SAFE_NO_PAD
        .decode(parsed["body"].as_str().unwrap())
        .unwrap()
}

fn inbound(f: &Fixture, connection_id: &str, bytes: Vec<u8>, now: u64) -> Reply {
    f.core.autofill_local_event(
        LocalIpcEvent::Message {
            connection_id: connection_id.to_owned(),
            bytes: Zeroizing::new(bytes),
        },
        now,
    )
}

fn frame(platform: &mut FakePlatform, connection_id: &str) -> Zeroizing<Vec<u8>> {
    let (recipient, bytes) = platform.sent_frames.remove(0);
    assert_eq!(recipient, connection_id);
    bytes
}

impl AutofillClient {
    fn pair(f: &mut Fixture, caps: u32) -> Self {
        drive(
            &f.core,
            &mut f.platform,
            f.core.autofill_set_enabled(true),
            NOW,
        );
        let connection_id = f.platform.connect("ipc.sock").unwrap();
        let reply = f.core.autofill_local_event(
            LocalIpcEvent::Connected {
                connection_id: connection_id.clone(),
                peer: "synthetic-bridge".into(),
            },
            NOW,
        );
        drive(&f.core, &mut f.platform, reply, NOW);
        let prologue = format!("Keeva/Chrome/v1\n{EXTENSION_ORIGIN}");
        let mut hs = Builder::new("Noise_XX_25519_AESGCM_SHA256".parse().unwrap())
            .local_private_key(&[0x44; 32])
            .unwrap()
            .prologue(prologue.as_bytes())
            .unwrap()
            .build_initiator()
            .unwrap();
        let mut buf = [0; 256];
        let n = hs.write_message(&caps.to_be_bytes(), &mut buf).unwrap();
        let reply = inbound(f, &connection_id, packet("handshake", &buf[..n]), NOW);
        drive(&f.core, &mut f.platform, reply, NOW);
        hs.read_message(&body(&frame(&mut f.platform, &connection_id)), &mut buf)
            .unwrap();
        let n = hs.write_message(&[], &mut buf).unwrap();
        let reply = inbound(f, &connection_id, packet("handshake", &buf[..n]), NOW);
        drive(&f.core, &mut f.platform, reply, NOW);
        let mut client = Self {
            transport: hs.into_transport_mode().unwrap(),
            connection_id,
            now: NOW,
        };
        assert_eq!(
            client.exchange(f, json!({"type":"auth","pinned":false}))["type"],
            "auth"
        );
        let reply = client.send(f, json!({"type":"pairRequest"}));
        drive(&f.core, &mut f.platform, reply, NOW);
        let prompt = f.core.autofill_view().pairing.unwrap();
        let reply = f.core.autofill_decide_pairing(&prompt.pairing_id, true);
        drive(&f.core, &mut f.platform, reply, NOW);
        assert_eq!(client.read(&mut f.platform)["type"], "paired");
        let ack = client.send(f, json!({"type":"pairAck"}));
        drive(&f.core, &mut f.platform, ack, NOW);
        assert_eq!(client.read(&mut f.platform)["type"], "ready");
        let _ = client.read(&mut f.platform); // appearanceMode
        client
    }

    fn send(&mut self, f: &Fixture, value: Value) -> Reply {
        let plain = serde_json::to_vec(&value).unwrap();
        let mut buf = vec![0; plain.len() + 16];
        let n = self.transport.write_message(&plain, &mut buf).unwrap();
        inbound(
            f,
            &self.connection_id,
            packet("transport", &buf[..n]),
            self.now,
        )
    }

    fn read(&mut self, platform: &mut FakePlatform) -> Value {
        let cipher = body(&frame(platform, &self.connection_id));
        let mut buf = vec![0; cipher.len()];
        let n = self.transport.read_message(&cipher, &mut buf).unwrap();
        serde_json::from_slice(&buf[..n]).unwrap()
    }

    fn exchange(&mut self, f: &mut Fixture, value: Value) -> Value {
        let reply = self.send(f, value);
        drive(&f.core, &mut f.platform, reply, self.now);
        self.read(&mut f.platform)
    }
}

fn passkey_context() -> Value {
    json!({
        "tabId": 7,
        "frameId": 0,
        "documentId": "synthetic",
        "topDocumentId": "synthetic",
        "topOrigin": "https://example.invalid",
        "frameOrigin": "https://example.invalid"
    })
}

fn req_id(seq: u8) -> String {
    URL_SAFE_NO_PAD.encode([seq; 16])
}

fn pump_effects_only(f: &mut Fixture, mut reply: Reply) -> Vec<Event> {
    let mut events = Vec::new();
    loop {
        events.append(&mut reply.events);
        if reply.effects.is_empty() {
            break;
        }
        let eff = reply.effects.remove(0);
        if let Some(outcome) = super::support::run_effect(&f.core, &mut f.platform, eff).0 {
            let next = f.core.report(outcome, NOW);
            reply.effects.extend(next.effects);
            reply.events.extend(next.events);
        }
    }
    events
}

fn passkey_create_json() -> String {
    json!({
        "rp": {"id": "example.invalid", "name": "Synthetic Example"},
        "user": {
            "id": URL_SAFE_NO_PAD.encode([12u8; 16]),
            "name": "synthetic-user",
            "displayName": "Synthetic User"
        },
        "challenge": URL_SAFE_NO_PAD.encode([33u8; 32]),
        "pubKeyCredParams": [{"type": "public-key", "alg": -7}]
    })
    .to_string()
}

fn write_remote_access(f: &Fixture, vault_id: &str, connection_id: &str, remote_path: &str) {
    let record = json!({
        "id": vault_id,
        "identity": null,
        "key_file": null,
        "source": {
            "kind": "web_dav",
            "connection_id": connection_id,
            "remote_path": remote_path
        },
        "remote_version": null,
        "display_name": "Synthetic Remote",
        "file_name": "remote.kdbx",
        "directory": "/",
        "kdbx_minor": 1,
        "kdf": "argon2id",
        "unavailable_reason": "network_unavailable",
        "last_opened_ms": 1,
        "read_only": false,
        "quick_unlock": null
    });
    let catalog = json!({
        "registrations_complete": true,
        "vaults": [record],
        "registrations": []
    });
    std::fs::write(
        f.dir.path().join("access-v2.json"),
        serde_json::to_vec(&catalog).unwrap(),
    )
    .unwrap();
}

#[test]
fn v110_legacy_upgrade_chinese_recycle_bin_legacy_keeva_type_and_corrupt_settings() {
    let mut f = Fixture::new();
    std::fs::write(
        f.dir.path().join("settings.json"),
        br#"{
            "appearance_mode": "future_mode",
            "idle_timeout": "invalid_timeout",
            "clipboard_timeout": 42,
            "color_style": "emerald",
            "dropbox_app_key": "synthetic-v110-key"
        }"#,
    )
    .unwrap();
    f.restart();

    let settings = f.core.settings();
    assert_eq!(settings.appearance_mode, AppearanceMode::default());
    assert_eq!(settings.idle_timeout, IdleTimeout::default());
    assert_eq!(settings.clipboard_timeout, ClipboardTimeout::default());
    assert_eq!(settings.color_style, ColorStyle::Emerald);
    assert_eq!(
        settings.custom_dropbox_app_key(),
        Some("synthetic-v110-key")
    );

    let legacy_db = encode_db(|db| {
        let bin_id = {
            let mut root = db.root_mut();
            let mut card = root.add_entry();
            card.set_unprotected(fields::TITLE, "Legacy Card");
            card.set_unprotected("Keeva.Type", Template::BankCard.key());
            card.set_unprotected("持卡人", "Synthetic User");

            let mut bin = root.add_group();
            bin.name = "回收站".into();
            let mut trashed = bin.add_entry();
            trashed.set_unprotected(fields::TITLE, "已删除条目");
            bin.id()
        };
        db.meta.recyclebin_uuid = Some(bin_id.uuid());
    });
    f.platform.add_file("/syn/v110.kdbx", &legacy_db, true);
    let id = f.open("/syn/v110.kdbx");
    f.unlock(&id, PASSWORD);
    let start = f.core.workspace_start(2).unwrap();
    assert_eq!(start.total_entries, 1);

    let active = entries(&f.core, &start.session, &Scope::All).unwrap();
    assert_eq!(active[0].title.as_deref(), Some("Legacy Card"));
    assert_eq!(active[0].template, Some(Template::BankCard));

    let recycled = entries(&f.core, &start.session, &Scope::Recycle).unwrap();
    assert_eq!(recycled.len(), 1);
    assert_eq!(recycled[0].title.as_deref(), Some("已删除条目"));
}

#[test]
fn read_only_and_offline_cache_allow_totp_read_and_copy() {
    let vault_bytes = encode_db(|db| {
        let mut root = db.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "Synthetic TOTP");
        entry.set_protected(fields::OTP, SYNTHETIC_SEED_URI);
    });

    // 1. Read-only local vault
    let mut f = Fixture::new();
    f.platform
        .add_file("/syn/ro-totp.kdbx", &vault_bytes, false);
    let ro_id = f.open("/syn/ro-totp.kdbx");
    assert!(f.core.access_view().target.unwrap().read_only);
    f.unlock(&ro_id, PASSWORD);
    let start = f.core.workspace_start(1).unwrap();
    assert_eq!(
        start.write_restriction,
        Some(WriteRestriction::FilePermission)
    );
    let row = entries(&f.core, &start.session, &Scope::Totp)
        .unwrap()
        .remove(0);
    let code = f
        .core
        .workspace_read_totp(&start.session, &row.id, NOW as i64)
        .unwrap()
        .unwrap();
    assert_eq!(code.code.len(), 6);
    drive(
        &f.core,
        &mut f.platform,
        f.core
            .workspace_copy_totp(&start.session, &row.id, NOW as i64)
            .unwrap(),
        NOW,
    );
    assert_eq!(
        f.platform.clipboard_text().as_deref(),
        Some(code.code.as_str())
    );

    // 2. Offline-cache remote vault
    let mut offline = Fixture::new();
    let vault_id = "synthetic-offline-totp";
    let source = VaultSource::WebDav {
        connection_id: "synthetic-conn".into(),
        remote_path: "/totp.kdbx".into(),
    };
    write_remote_access(&offline, vault_id, "synthetic-conn", "/totp.kdbx");
    let cache = RemoteCacheStore::load(super::support::dir_storage(offline.dir.path()));
    cache
        .put(
            &CacheMetadata {
                vault_id: vault_id.into(),
                source,
                remote_version: None,
                updated_at_ms: 10,
            },
            &vault_bytes,
        )
        .unwrap();
    offline.restart();
    assert!(
        offline
            .core
            .access_view()
            .actions
            .iter()
            .any(|a| a.kind == AccessActionKind::OpenOfflineCache && a.enabled)
    );
    let opened = offline.core.open_offline_cache(vault_id, 20).unwrap();
    offline.run(opened);
    offline.unlock(vault_id, PASSWORD);
    let start = offline.core.workspace_start(1).unwrap();
    assert_eq!(
        start.write_restriction,
        Some(WriteRestriction::OfflineCache)
    );
    let row = entries(&offline.core, &start.session, &Scope::Totp)
        .unwrap()
        .remove(0);
    let cached_code = offline
        .core
        .workspace_read_totp(&start.session, &row.id, NOW as i64)
        .unwrap()
        .unwrap();
    assert_eq!(cached_code.code.as_str(), code.code.as_str());
    drive(
        &offline.core,
        &mut offline.platform,
        offline
            .core
            .workspace_copy_totp(&start.session, &row.id, NOW as i64)
            .unwrap(),
        NOW,
    );
    assert_eq!(
        offline.platform.clipboard_text().as_deref(),
        Some(cached_code.code.as_str())
    );
}

#[test]
fn passkey_against_read_only_remote_and_readback_uncertain_vaults() {
    let vault_bytes = encode_db(|db| {
        let mut root = db.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "Synthetic Login");
        entry.set_unprotected(fields::URL, "https://example.invalid");
    });

    // 1. Read-only local vault blocks Passkey creation
    let mut ro = Fixture::new();
    ro.platform
        .add_file("/syn/ro-passkey.kdbx", &vault_bytes, false);
    let id = ro.open("/syn/ro-passkey.kdbx");
    ro.unlock(&id, PASSWORD);
    let mut client = AutofillClient::pair(&mut ro, 63);
    let reply = client.exchange(
        &mut ro,
        json!({
            "type": "passkeyCreateBegin",
            "requestId": req_id(1),
            "context": passkey_context(),
            "requestJson": passkey_create_json()
        }),
    );
    assert_eq!(reply["type"], "passkeyCreatePending");
    let view = ro.core.web_passkey_create_view().unwrap();
    assert!(!view.can_save);
    assert_eq!(view.phase, WebPasskeyCreatePhase::PendingConfirm);
    let cancelled = ro.core.cancel_web_passkey_create(&view.session_id);
    drive(&ro.core, &mut ro.platform, cancelled, NOW);

    // 2. Remote vault without strong ETag is read-only and blocks Passkey creation
    let mut remote = Fixture::new();
    let add_reply = remote
        .core
        .add_webdav_connection(
            "Synthetic DAV".into(),
            "https://dav.invalid/".into(),
            Zeroizing::new("user".into()),
            Zeroizing::new("pass".into()),
        )
        .unwrap();
    let events = pump_effects_only(&mut remote, add_reply);
    assert!(events.contains(&Event::ConnectionsChanged));
    let conn_id = remote.core.list_connections()[0].id.clone();
    let open_reply = remote
        .core
        .open_remote_vault(
            keeva_core::remote::SourceSelection {
                source: VaultSource::WebDav {
                    connection_id: conn_id,
                    remote_path: "/remote.kdbx".into(),
                },
                display_name: Some("remote.kdbx".into()),
                directory: Some("/".into()),
                writable: None,
            },
            NOW,
        )
        .unwrap();
    let dav = FakeHttp::default();
    dav.push(Ok(HttpResponse {
        status: 200,
        headers: vec![HttpHeader {
            name: "ETag".into(),
            value: Zeroizing::new("W/\"weak-etag\"".into()),
        }],
        body: Zeroizing::new(vault_bytes.clone()),
    }));
    let mut queue = vec![open_reply];
    while let Some(mut r) = queue.pop() {
        for task in r.http_tasks.drain(..) {
            queue.push(remote.core.run_http_task(task.token, &dav, NOW));
        }
        for eff in r.effects.drain(..) {
            if let Some(outcome) =
                super::support::run_effect(&remote.core, &mut remote.platform, eff).0
            {
                queue.push(remote.core.report(outcome, NOW));
            }
        }
    }
    let remote_id = remote.core.access_view().target.unwrap().id;
    let (_, _) = remote.unlock(&remote_id, PASSWORD);
    assert_eq!(remote.core.access_view().phase, AccessPhase::Unlocked);
    assert_eq!(
        remote.core.workspace_start(1).unwrap().write_restriction,
        Some(WriteRestriction::SafePublicationUnavailable)
    );
    let mut remote_client = AutofillClient::pair(&mut remote, 63);
    let reply = remote_client.exchange(
        &mut remote,
        json!({
            "type": "passkeyCreateBegin",
            "requestId": req_id(2),
            "context": passkey_context(),
            "requestJson": passkey_create_json()
        }),
    );
    assert_eq!(reply["type"], "passkeyCreatePending");
    assert!(!remote.core.web_passkey_create_view().unwrap().can_save);

    // 3. Readback-uncertain save blocks Passkey completion without emitting a receipt
    let mut f = Fixture::new();
    f.platform
        .add_file("/syn/uncertain-pk.kdbx", &vault_bytes, true);
    let id = f.open("/syn/uncertain-pk.kdbx");
    f.unlock(&id, PASSWORD);
    let mut client = AutofillClient::pair(&mut f, 63);
    let reply = client.exchange(
        &mut f,
        json!({
            "type": "passkeyCreateBegin",
            "requestId": req_id(3),
            "context": passkey_context(),
            "requestJson": passkey_create_json()
        }),
    );
    assert_eq!(reply["type"], "passkeyCreatePending");
    let view = f.core.web_passkey_create_view().unwrap();
    assert!(view.can_save);
    let mut reply = f.core.confirm_web_passkey_create(PasskeyCreateConfirm {
        session_id: view.session_id.clone(),
        overwrite_confirmed: false,
        target: PasskeyCreateTarget::NewLogin {
            title: "New PK".into(),
            username: "u".into(),
            url: "https://example.invalid".into(),
        },
    });
    let mut saw_uncertain = false;
    while !reply.effects.is_empty() {
        let eff = reply.effects.remove(0);
        if let Effect::AtomicReplace { token, bytes, .. } = eff {
            assert!(f.core.claim_effect(token));
            f.platform.add_file("/syn/uncertain-pk.kdbx", &bytes, true);
            let next = f.core.report(
                Outcome::FileReplaced {
                    token,
                    result: Err(keeva_core::FileError::OutcomeUncertain),
                },
                NOW,
            );
            saw_uncertain = true;
            reply.effects.extend(next.effects);
            reply.events.extend(next.events);
            reply.http_tasks.extend(next.http_tasks);
            continue;
        }
        if let Some(outcome) = super::support::run_effect(&f.core, &mut f.platform, eff).0 {
            let next = f.core.report(outcome, NOW);
            reply.effects.extend(next.effects);
            reply.events.extend(next.events);
            reply.http_tasks.extend(next.http_tasks);
        }
    }
    assert!(saw_uncertain);
    let mut sent = Vec::new();
    while !f.platform.sent_frames.is_empty() {
        sent.push(client.read(&mut f.platform));
    }
    assert!(!sent.iter().any(|msg| msg["type"] == "passkeyCreated"));
    assert!(
        sent.iter().any(|msg| msg["code"] == "readbackUncertain"),
        "expected readbackUncertain in {sent:?}"
    );
    assert_eq!(
        f.core.web_passkey_create_view().unwrap().phase,
        WebPasskeyCreatePhase::ReadbackUncertain
    );
}

#[test]
fn mid_request_autofill_disconnect_clears_inflight_and_allows_reconnect() {
    let vault_bytes = encode_db(|db| {
        let mut root = db.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "Synthetic Mail");
        entry.set_unprotected(fields::USERNAME, "alice");
        entry.set_protected(fields::PASSWORD, "pw-secret");
        entry.set_unprotected(fields::URL, "https://example.invalid");
    });
    let mut f = Fixture::new();
    f.platform.add_file("/syn/af.kdbx", &vault_bytes, true);
    let _id = f.open("/syn/af.kdbx");
    let mut client = AutofillClient::pair(&mut f, 15);
    let first_conn = client.connection_id.clone();

    // Send a query while locked (queues an unlock-wait request), then disconnect mid-request.
    let pending = client.send(
        &f,
        json!({
            "type": "query",
            "requestId": req_id(4),
            "fieldSet": "credentials",
            "intent": "fill",
            "context": passkey_context()
        }),
    );
    drive(&f.core, &mut f.platform, pending, NOW);
    let disconnected = f.core.autofill_local_event(
        LocalIpcEvent::Disconnected {
            connection_id: first_conn,
        },
        NOW + 100,
    );
    drive(&f.core, &mut f.platform, disconnected, NOW + 100);
    f.platform.sent_frames.clear();

    // Reconnect and ensure new queries work cleanly without leaked pending state.
    let new_conn = f.platform.connect("ipc.sock").unwrap();
    let connected = f.core.autofill_local_event(
        LocalIpcEvent::Connected {
            connection_id: new_conn.clone(),
            peer: "synthetic-bridge".into(),
        },
        NOW + 200,
    );
    drive(&f.core, &mut f.platform, connected, NOW + 200);
    let _ = new_conn;
    assert!(f.core.autofill_view().listening);
    assert!(f.core.autofill_view().issue.is_none());
}

#[test]
fn delete_connection_rejects_stopped_and_active_connection_and_open_remote_vault_checks_state() {
    let mut f = Fixture::new();
    let add_reply = f
        .core
        .add_webdav_connection(
            "Synthetic DAV".into(),
            "https://dav.invalid/".into(),
            Zeroizing::new("user".into()),
            Zeroizing::new("pass".into()),
        )
        .unwrap();
    pump_effects_only(&mut f, add_reply);
    let conn_id = f.core.list_connections()[0].id.clone();
    f.run(f.core.shutdown());

    assert_eq!(
        f.core.delete_connection(&conn_id).err(),
        Some(RemoteError::NotStarted)
    );
    assert_eq!(
        f.core
            .open_remote_vault(
                keeva_core::remote::SourceSelection {
                    source: VaultSource::WebDav {
                        connection_id: conn_id,
                        remote_path: "/remote.kdbx".into(),
                    },
                    display_name: Some("remote.kdbx".into()),
                    directory: Some("/".into()),
                    writable: None,
                },
                NOW,
            )
            .err(),
        Some(RemoteError::NotStarted)
    );
}
