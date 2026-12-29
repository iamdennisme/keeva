use super::*;
use crate::{
    CredentialCaptureKind, CredentialSaveConfirm, CredentialSaveMode, CredentialSavePhase,
    CredentialSaveTarget,
};
use keepass::{Database, DatabaseKey, db::fields};

const EXISTING_USER: &str = "alice@example.invalid";
const EXISTING_PASS: &str = "Synthetic-Old-Pass-1!";
const NEW_PASS: &str = "Synthetic-New-Pass-2!";

fn credential_fixture() -> Vec<u8> {
    let mut database = Database::open(
        &mut crate::session::tests::fixture().as_slice(),
        DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
    )
    .unwrap();
    {
        let mut root = database.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "Synthetic Portal");
        entry.set_unprotected(fields::USERNAME, EXISTING_USER);
        entry.set_unprotected(fields::URL, "https://example.invalid/login");
        entry.set_protected(fields::PASSWORD, EXISTING_PASS);
    }
    let mut bytes = Vec::new();
    database
        .save(
            &mut bytes,
            DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
        )
        .unwrap();
    bytes
}

fn setup255() -> (Arc<Core>, tempfile::TempDir, TransportState, Vec<u8>) {
    let bytes = credential_fixture();
    let (core, dir, client) = setup_with_fixture(Arc::new(FakeClock::new(NOW)), 255, &bytes);
    (core, dir, client, bytes)
}

fn send(core: &Core, client: &mut TransportState, value: Value) -> Vec<Value> {
    let reply = receive(core, command(client, value));
    deliver(core, reply)
        .iter()
        .map(|frame| plaintext(client, frame))
        .collect()
}

fn read_file(core: &Core, reply: Reply, bytes: &[u8], value: &str) -> Reply {
    let token = reply
        .effects
        .into_iter()
        .find_map(|e| match e {
            Effect::ReadFile { token, .. } => Some(token),
            _ => None,
        })
        .expect("expected ReadFile effect");
    core.report(
        Outcome::FileRead {
            token,
            result: Ok(crate::FileRead {
                bytes: Zeroizing::new(bytes.to_vec()),
                identity: Some(crate::FileIdentity {
                    scope: "test".into(),
                    value: value.into(),
                }),
                writable: Some(true),
            }),
        },
        NOW,
    )
}

fn commit_save(core: &Core, reply: Reply, initial: &[u8]) -> (Reply, Vec<u8>) {
    commit_save_with_identity(core, reply, initial, "fixture", "published")
}

fn commit_save_with_identity(
    core: &Core,
    reply: Reply,
    initial: &[u8],
    expected_identity: &str,
    next_identity: &str,
) -> (Reply, Vec<u8>) {
    let read1 = read_file(core, reply, initial, expected_identity);
    let (token, candidate) = read1
        .effects
        .into_iter()
        .find_map(|e| match e {
            Effect::AtomicReplace { token, bytes, .. } => Some((token, bytes)),
            _ => None,
        })
        .expect("expected AtomicReplace effect");
    assert!(core.claim_effect(token));
    let replaced = core.report(
        Outcome::FileReplaced {
            token,
            result: Ok(Some(crate::FileIdentity {
                scope: "test".into(),
                value: next_identity.into(),
            })),
        },
        NOW,
    );
    let final_reply = read_file(core, replaced, &candidate, next_identity);
    (final_reply, candidate.to_vec())
}

#[test]
fn capability_bit_7_gates_web_credential_messages() {
    let bytes = credential_fixture();
    let (core, _dir, mut client) = setup_with_fixture(Arc::new(FakeClock::new(NOW)), 127, &bytes);
    let replies = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": EXISTING_USER,
            "password": NEW_PASS
        }),
    );
    assert_eq!(replies.len(), 1);
    assert_eq!(replies[0]["type"], "error");
    assert_eq!(replies[0]["code"], "unsupported");
}

#[test]
fn check_returns_noop_update_save_and_locked_without_holding_state() {
    let (core, _dir, mut client, _) = setup255();

    // Identical username + password -> noop
    let noop = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": "ALICE@EXAMPLE.INVALID ",
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(noop[0]["type"], "webCredentialOffer");
    assert_eq!(noop[0]["action"], "noop");

    // Same username + different password -> update with suggestedTitle
    let update = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/settings/password",
            "kind": "changePassword",
            "username": EXISTING_USER,
            "password": NEW_PASS
        }),
    );
    assert_eq!(update[0]["type"], "webCredentialOffer");
    assert_eq!(update[0]["action"], "update");
    assert_eq!(update[0]["suggestedTitle"], "Synthetic Portal");

    // Empty username + matching currentPassword + identical new password -> noop
    let curr_noop = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/settings/password",
            "kind": "changePassword",
            "username": "",
            "password": EXISTING_PASS,
            "currentPassword": EXISTING_PASS
        }),
    );
    assert_eq!(curr_noop[0]["action"], "noop");

    // Empty username + single host match on changePassword + differing password -> update
    let single_host = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/settings/password",
            "kind": "changePassword",
            "username": "",
            "password": NEW_PASS
        }),
    );
    assert_eq!(single_host[0]["action"], "update");
    assert_eq!(single_host[0]["suggestedTitle"], "Synthetic Portal");

    // Different username -> save
    let save = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/signup",
            "kind": "signup",
            "username": "bob@example.invalid",
            "password": NEW_PASS
        }),
    );
    assert_eq!(save[0]["type"], "webCredentialOffer");
    assert_eq!(save[0]["action"], "save");
    assert!(save[0].get("suggestedTitle").is_none());

    // Never stages any capture view after check
    assert!(core.credential_save_view_now(None).unwrap().is_none());

    // Vault locked -> locked
    for frame in deliver(&core, core.lock()) {
        assert_eq!(plaintext(&mut client, &frame)["type"], "invalidate");
    }
    let locked = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": EXISTING_USER,
            "password": NEW_PASS
        }),
    );
    assert_eq!(locked[0]["type"], "locked");
}

#[test]
fn begin_and_confirm_update_existing_persists_password_history_and_notifies_chrome() {
    let (core, _dir, mut client, bytes) = setup255();
    let req_id = request_id();
    let reply = receive(
        &core,
        command(
            &mut client,
            json!({
                "type": "webCredentialBegin",
                "requestId": req_id,
                "context": context(),
                "pageUrl": "https://example.invalid/change-password",
                "kind": "changePassword",
                "username": EXISTING_USER,
                "password": NEW_PASS,
                "currentPassword": EXISTING_PASS
            }),
        ),
    );
    assert!(
        reply
            .effects
            .iter()
            .any(|e| matches!(e, Effect::ActivateWindow))
    );
    assert!(
        reply
            .events
            .iter()
            .any(|e| matches!(e, Event::CredentialSaveChanged))
    );
    let frames = deliver(&core, reply);
    assert_eq!(
        plaintext(&mut client, &frames[0])["type"],
        "webCredentialPending"
    );

    let view = core
        .credential_save_view_now(None)
        .unwrap()
        .expect("pending view");
    assert_eq!(view.mode, CredentialSaveMode::UpdatePassword);
    assert_eq!(view.captured_kind, CredentialCaptureKind::ChangePassword);
    assert_eq!(view.password_length, NEW_PASS.chars().count() as u32);
    assert!(view.can_save);
    let suggested = view
        .suggested_entry
        .clone()
        .expect("suggested existing entry");
    assert!(
        view.entries
            .iter()
            .any(|e| e.entry == suggested && e.same_username)
    );

    let confirm = CredentialSaveConfirm {
        save_id: view.save_id.clone(),
        target: CredentialSaveTarget::Existing {
            entry: suggested.clone(),
        },
        cross_site_confirmed: false,
    };
    assert!(core.can_save_credential(confirm.clone()));

    let started = core.confirm_credential_save(confirm);
    let (final_reply, candidate) = commit_save(&core, started, &bytes);
    let out_frames = deliver(&core, final_reply);
    let messages: Vec<Value> = out_frames
        .iter()
        .map(|f| plaintext(&mut client, f))
        .collect();
    assert!(
        messages
            .iter()
            .any(|m| { m["type"] == "invalidate" && m["preserveRequestId"] == req_id })
    );
    assert!(messages.iter().any(|m| {
        m["type"] == "webCredentialSaved" && m["requestId"] == req_id && m["mode"] == "updated"
    }));

    let done_view = core
        .credential_save_view_now(None)
        .unwrap()
        .expect("completed view");
    assert!(matches!(
        done_view.phase,
        CredentialSavePhase::Completed { updated: true, .. }
    ));

    let decoded = Database::open(
        &mut candidate.as_slice(),
        DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
    )
    .unwrap();
    let updated_entry = decoded
        .iter_all_entries()
        .find(|e| {
            e.fields
                .get(fields::USERNAME)
                .is_some_and(|v| v.get() == EXISTING_USER)
        })
        .expect("updated entry exists");
    assert_eq!(
        updated_entry
            .fields
            .get(fields::PASSWORD)
            .map(|v| v.get().as_str()),
        Some(NEW_PASS)
    );
    assert_eq!(
        updated_entry.history.as_ref().unwrap().get_entries()[0]
            .fields
            .get(fields::PASSWORD)
            .map(|v| v.get().as_str()),
        Some(EXISTING_PASS)
    );
}

#[test]
fn begin_and_confirm_new_login_creates_entry_and_notifies_chrome() {
    let (core, _dir, mut client, bytes) = setup255();
    let req_id = request_id();
    let replies = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialBegin",
            "requestId": req_id,
            "context": context(),
            "pageUrl": "https://example.invalid/signup",
            "kind": "signup",
            "username": "newuser@example.invalid",
            "password": NEW_PASS
        }),
    );
    assert_eq!(replies[0]["type"], "webCredentialPending");

    let view = core
        .credential_save_view_now(None)
        .unwrap()
        .expect("pending view");
    assert_eq!(view.mode, CredentialSaveMode::SaveNew);
    assert_eq!(view.suggested_entry, None);
    assert_eq!(view.prefill_title, "example.invalid");
    assert_eq!(view.prefill_username, "newuser@example.invalid");

    // Validation rejects empty title and invalid URL.
    assert!(!core.can_save_credential(CredentialSaveConfirm {
        save_id: view.save_id.clone(),
        target: CredentialSaveTarget::NewLogin {
            title: "   ".into(),
            username: "newuser@example.invalid".into(),
            url: "https://example.invalid/signup".into(),
        },
        cross_site_confirmed: false,
    }));

    let confirm = CredentialSaveConfirm {
        save_id: view.save_id.clone(),
        target: CredentialSaveTarget::NewLogin {
            title: "Synthetic Signup".into(),
            username: "newuser@example.invalid".into(),
            url: "https://example.invalid/signup".into(),
        },
        cross_site_confirmed: false,
    };
    assert!(core.can_save_credential(confirm.clone()));

    let started = core.confirm_credential_save(confirm);
    let (final_reply, candidate) = commit_save(&core, started, &bytes);
    let out_frames = deliver(&core, final_reply);
    let messages: Vec<Value> = out_frames
        .iter()
        .map(|f| plaintext(&mut client, f))
        .collect();
    assert!(messages.iter().any(|m| {
        m["type"] == "webCredentialSaved" && m["requestId"] == req_id && m["mode"] == "created"
    }));

    let decoded = Database::open(
        &mut candidate.as_slice(),
        DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
    )
    .unwrap();
    let created = decoded
        .iter_all_entries()
        .find(|e| {
            e.fields
                .get(fields::TITLE)
                .is_some_and(|v| v.get() == "Synthetic Signup")
        })
        .expect("new entry persisted");
    assert!(
        created
            .fields
            .get(fields::PASSWORD)
            .is_some_and(|v| v.is_protected() && v.get() == NEW_PASS)
    );
}

#[test]
fn begin_noop_and_cancel_and_locked_resume_work_end_to_end() {
    let (core, dir, mut client, bytes) = setup255();

    // Noop on begin drops capture immediately.
    let noop = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialBegin",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": EXISTING_USER,
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(noop[0]["type"], "webCredentialNoop");
    assert!(core.credential_save_view_now(None).unwrap().is_none());

    // Begin while locked -> unlock -> resumes to pendingConfirm.
    for frame in deliver(&core, core.lock()) {
        assert_eq!(plaintext(&mut client, &frame)["type"], "invalidate");
    }
    let locked_req = URL_SAFE_NO_PAD.encode([11u8; 16]);
    let locked = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialBegin",
            "requestId": locked_req,
            "context": context(),
            "pageUrl": "https://example.invalid/signup",
            "kind": "signup",
            "username": "locked-user@example.invalid",
            "password": NEW_PASS
        }),
    );
    assert_eq!(locked[0]["type"], "locked");

    let unlock_reply = receive(
        &core,
        command(
            &mut client,
            json!({
                "type": "webCredentialUnlock",
                "requestId": locked_req,
                "context": context()
            }),
        ),
    );
    assert!(
        unlock_reply
            .effects
            .iter()
            .any(|e| matches!(e, Effect::ActivateWindow))
    );
    deliver(&core, unlock_reply);

    // Unlock the vault: Core::reconcile triggers runtime.resume -> webCredentialPending!
    let _ = dir;
    let target_id = core.access_view().target.expect("target vault").id;
    let unlock_start = core.submit_access_at(
        crate::AccessIntent::UnlockWithPassword {
            id: target_id,
            secret: Zeroizing::new(crate::session::tests::PASSWORD.into()),
        },
        NOW,
    );
    let read_token = unlock_start
        .effects
        .into_iter()
        .find_map(|e| match e {
            Effect::ReadFile { token, .. } => Some(token),
            _ => None,
        })
        .expect("unlock requests file read");
    let unlocked_reply = core.report(
        Outcome::FileRead {
            token: read_token,
            result: Ok(crate::FileRead {
                bytes: Zeroizing::new(bytes),
                identity: Some(crate::FileIdentity {
                    scope: "test".into(),
                    value: "fixture".into(),
                }),
                writable: Some(true),
            }),
        },
        NOW,
    );
    let resumed_frames = deliver(&core, unlocked_reply);
    let resumed_msgs: Vec<Value> = resumed_frames
        .iter()
        .map(|f| plaintext(&mut client, f))
        .collect();
    assert!(
        resumed_msgs
            .iter()
            .any(|m| { m["type"] == "webCredentialPending" && m["requestId"] == locked_req })
    );
    let view = core
        .credential_save_view_now(None)
        .unwrap()
        .expect("resumed view");
    assert_eq!(view.prefill_username, "locked-user@example.invalid");

    // Cancel from app UI clears view and sends cancelled error to Chrome.
    let cancel_frames = deliver(&core, core.dismiss_credential_save(&view.save_id));
    assert_eq!(
        plaintext(&mut client, &cancel_frames[0])["code"],
        "cancelled"
    );
    assert!(core.credential_save_view_now(None).unwrap().is_none());
}

#[test]
fn direct_commit_updates_and_creates_in_extension_without_desktop_modal() {
    let (core, _dir, mut client, bytes) = setup255();

    // 1. Check returns offer with opaque entryToken and prefillTitle.
    let check = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/settings/password",
            "kind": "changePassword",
            "username": EXISTING_USER,
            "currentPassword": EXISTING_PASS,
            "password": NEW_PASS
        }),
    );
    assert_eq!(check.len(), 1);
    assert_eq!(check[0]["type"], "webCredentialOffer");
    assert_eq!(check[0]["action"], "update");
    assert_eq!(check[0]["prefillTitle"], "example.invalid");
    let suggested_token = check[0]["suggestedEntryToken"]
        .as_str()
        .expect("suggestedEntryToken")
        .to_owned();
    assert!(!suggested_token.is_empty());
    assert_eq!(check[0]["entries"].as_array().unwrap().len(), 1);

    // 2. Direct commit updates existing entry without activating desktop window or exposing modal.
    let commit_id = request_id();
    let commit_reply = receive(
        &core,
        command(
            &mut client,
            json!({
                "type": "webCredentialCommit",
                "requestId": commit_id,
                "context": context(),
                "pageUrl": "https://example.invalid/settings/password",
                "kind": "changePassword",
                "username": EXISTING_USER,
                "currentPassword": EXISTING_PASS,
                "password": NEW_PASS,
                "targetMode": "existing",
                "entryToken": suggested_token
            }),
        ),
    );
    assert!(
        !commit_reply
            .effects
            .iter()
            .any(|e| matches!(e, Effect::ActivateWindow)),
        "direct commit must not activate desktop window"
    );
    assert!(
        core.credential_save_view_now(None).unwrap().is_none(),
        "direct commit must not surface desktop confirmation modal"
    );
    let (final_reply, saved_bytes) = commit_save(&core, commit_reply, &bytes);
    let frames = deliver(&core, final_reply);
    let msgs: Vec<Value> = frames.iter().map(|f| plaintext(&mut client, f)).collect();
    assert!(
        msgs.iter().any(|m| m["type"] == "webCredentialSaved"
            && m["requestId"] == commit_id
            && m["mode"] == "updated"),
        "expected webCredentialSaved updated: {msgs:?}"
    );
    assert!(
        core.credential_save_view_now(None).unwrap().is_none(),
        "direct commit must not leave desktop completed modal"
    );

    // Verify password updated and previous password preserved in KDBX history.
    let reopened = Database::open(
        &mut saved_bytes.as_slice(),
        DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
    )
    .unwrap();
    let updated = reopened
        .iter_all_entries()
        .find(|e| {
            e.fields
                .get(fields::USERNAME)
                .is_some_and(|v| v.get() == EXISTING_USER)
        })
        .expect("updated entry");
    assert_eq!(
        updated.fields.get(fields::PASSWORD).unwrap().get().as_str(),
        NEW_PASS
    );
    let history = updated.history.as_ref().expect("history");
    assert_eq!(history.get_entries().len(), 1);
    assert_eq!(
        history.get_entries()[0]
            .fields
            .get(fields::PASSWORD)
            .unwrap()
            .get()
            .as_str(),
        EXISTING_PASS
    );

    // 3. Direct commit new login with custom title creates entry directly.
    let create_id = request_id();
    let create_reply = receive(
        &core,
        command(
            &mut client,
            json!({
                "type": "webCredentialCommit",
                "requestId": create_id,
                "context": context(),
                "pageUrl": "https://example.invalid/signup",
                "kind": "signup",
                "username": "fresh-direct@example.invalid",
                "password": "Fresh-Direct-Password-9!",
                "targetMode": "newLogin",
                "title": "My Custom Portal"
            }),
        ),
    );
    assert!(core.credential_save_view_now(None).unwrap().is_none());
    let (create_final, saved_bytes_2) = commit_save_with_identity(
        &core,
        create_reply,
        &saved_bytes,
        "published",
        "published-2",
    );
    let create_msgs: Vec<Value> = deliver(&core, create_final)
        .iter()
        .map(|f| plaintext(&mut client, f))
        .collect();
    assert!(create_msgs.iter().any(|m| m["type"] == "webCredentialSaved"
        && m["requestId"] == create_id
        && m["mode"] == "created"));
    let reopened_2 = Database::open(
        &mut saved_bytes_2.as_slice(),
        DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
    )
    .unwrap();
    let created = reopened_2
        .iter_all_entries()
        .find(|e| {
            e.fields
                .get(fields::USERNAME)
                .is_some_and(|v| v.get() == "fresh-direct@example.invalid")
        })
        .expect("created entry");
    assert_eq!(
        created.fields.get(fields::TITLE).unwrap().get().as_str(),
        "My Custom Portal"
    );
}

fn fixture_with_entries(entries: &[(&str, &str, &str, &str)]) -> Vec<u8> {
    let mut database = Database::open(
        &mut crate::session::tests::fixture().as_slice(),
        DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
    )
    .unwrap();
    {
        let mut root = database.root_mut();
        for &(title, username, url, password) in entries {
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, title);
            entry.set_unprotected(fields::USERNAME, username);
            entry.set_unprotected(fields::URL, url);
            entry.set_protected(fields::PASSWORD, password);
        }
    }
    let mut bytes = Vec::new();
    database
        .save(
            &mut bytes,
            DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
        )
        .unwrap();
    bytes
}

#[test]
fn empty_username_login_deduplicates_against_existing_host_and_empty_user_entries() {
    let (core, _dir, mut client, _) = setup255();

    // Single exact-host entry already holds EXISTING_PASS -> noop on empty-username login.
    let single_host_noop = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": "",
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(single_host_noop[0]["action"], "noop");

    // Empty-username login with a new password still offers save.
    let new_pw_save = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": "",
            "password": NEW_PASS
        }),
    );
    assert_eq!(new_pw_save[0]["action"], "save");

    // Explicit different username with the same password still offers save.
    let diff_user_save = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": "bob@example.invalid",
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(diff_user_save[0]["action"], "save");

    // Empty-username signup with the same password still offers save.
    let signup_save = send(
        &core,
        &mut client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/signup",
            "kind": "signup",
            "username": "",
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(signup_save[0]["action"], "save");

    // Two saved accounts on the same host where one holds EXISTING_PASS -> noop.
    let multi_bytes = fixture_with_entries(&[
        (
            "Account A",
            EXISTING_USER,
            "https://example.invalid/login",
            EXISTING_PASS,
        ),
        (
            "Account B",
            "bob@example.invalid",
            "https://example.invalid/login",
            NEW_PASS,
        ),
    ]);
    let (multi_core, _multi_dir, mut multi_client) =
        setup_with_fixture(Arc::new(FakeClock::new(NOW)), 255, &multi_bytes);
    let multi_noop = send(
        &multi_core,
        &mut multi_client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": "",
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(multi_noop[0]["action"], "noop");

    // Vault entry with empty username deduplicates at exact host and site level.
    let empty_user_bytes = fixture_with_entries(&[(
        "Password Only",
        "",
        "https://example.invalid/login",
        EXISTING_PASS,
    )]);
    let (empty_core, _empty_dir, mut empty_client) =
        setup_with_fixture(Arc::new(FakeClock::new(NOW)), 255, &empty_user_bytes);
    let empty_host_noop = send(
        &empty_core,
        &mut empty_client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": context(),
            "pageUrl": "https://example.invalid/login",
            "kind": "login",
            "username": "",
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(empty_host_noop[0]["action"], "noop");

    let sub_context = json!({
        "tabId": 7,
        "frameId": 0,
        "documentId": "doc-sub-1",
        "topDocumentId": "doc-sub-1",
        "topOrigin": "https://sub.example.invalid",
        "frameOrigin": "https://sub.example.invalid"
    });
    let empty_site_noop = send(
        &empty_core,
        &mut empty_client,
        json!({
            "type": "webCredentialCheck",
            "requestId": request_id(),
            "context": sub_context,
            "pageUrl": "https://sub.example.invalid/login",
            "kind": "login",
            "username": "",
            "password": EXISTING_PASS
        }),
    );
    assert_eq!(empty_site_noop[0]["action"], "noop");
}
