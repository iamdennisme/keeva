use super::*;
use keeva_platform::MemoryAppStorage;

fn listening(token: Token, result: Result<(), FileError>) -> Outcome {
    Outcome::LocalIpcListening { token, result }
}

fn stopped(token: Token, result: Result<(), FileError>) -> Outcome {
    Outcome::LocalIpcStopped { token, result }
}

fn assert_listen(effects: &[Effect], expected: Token) {
    assert!(
        matches!(effects, [Effect::LocalIpcListen { token, endpoint }] if *token == expected && endpoint == ENDPOINT)
    );
}

fn assert_stop(effects: &[Effect], expected: Token) {
    assert!(
        matches!(effects, [Effect::LocalIpcStop { token, endpoint }] if *token == expected && endpoint == ENDPOINT)
    );
}

#[test]
fn legacy_settings_restore_the_listener_and_only_the_switch_is_written() {
    let storage = Arc::new(MemoryAppStorage::new());
    storage.seed_bytes(
        SETTINGS,
        br#"{"enabled":true,"directory":"synthetic","manifest_may_exist":true,"revoking":false}"#,
    );
    let mut reg = Registration::new(storage.clone());
    assert!(reg.sync_listener(false, 1).is_empty());
    assert!(!reg.accepts_ipc());
    assert_listen(&reg.sync_listener(true, 1), 1);
    assert!(reg.outcome(&listening(1, Ok(())), true, 2).is_empty());
    assert!(reg.accepts_ipc());
    assert_stop(&reg.set_enabled(false, 3), 3);
    assert!(!reg.accepts_ipc());
    assert!(reg.outcome(&stopped(3, Ok(())), false, 4).is_empty());
    let stored: serde_json::Value =
        serde_json::from_slice(&storage.read_raw(SETTINGS).unwrap()).unwrap();
    assert_eq!(stored, serde_json::json!({"enabled":false}));
    assert!(Registration::new(storage).sync_listener(true, 5).is_empty());
}

#[test]
fn reenable_waits_for_an_obsolete_listener_to_stop() {
    let storage = Arc::new(MemoryAppStorage::new());
    let mut reg = Registration::new(storage);
    assert!(reg.set_enabled(true, 1).is_empty());
    assert_listen(&reg.sync_listener(true, 1), 1);
    assert!(reg.set_enabled(false, 2).is_empty());
    assert!(reg.set_enabled(true, 3).is_empty());
    assert!(reg.outcome(&stopped(1, Ok(())), true, 4).is_empty());
    assert!(reg.outcome(&listening(9, Ok(())), true, 5).is_empty());
    assert!(reg.busy());
    assert_stop(&reg.outcome(&listening(1, Ok(())), true, 6), 6);
    assert!(!reg.accepts_ipc());
    assert_listen(&reg.outcome(&stopped(6, Ok(())), true, 7), 7);
    assert!(reg.outcome(&listening(1, Ok(())), true, 8).is_empty());
    assert!(!reg.accepts_ipc());
    assert!(reg.outcome(&listening(7, Ok(())), true, 9).is_empty());
    assert!(reg.accepts_ipc());
}

#[test]
fn shutdown_during_listen_rejects_its_receipt_and_preserves_the_switch() {
    let storage = Arc::new(MemoryAppStorage::new());
    let mut reg = Registration::new(storage.clone());
    assert!(reg.set_enabled(true, 1).is_empty());
    assert_listen(&reg.sync_listener(true, 1), 1);
    assert!(reg.shutdown(2).is_empty());
    assert_stop(&reg.outcome(&listening(1, Ok(())), false, 3), 3);
    assert!(!reg.accepts_ipc());
    assert!(reg.outcome(&stopped(3, Ok(())), false, 4).is_empty());
    assert!(reg.set_enabled(false, 5).is_empty());
    assert_listen(&Registration::new(storage).sync_listener(true, 6), 6);
}

#[test]
fn the_same_intent_retries_failed_listener_operations() {
    let storage = Arc::new(MemoryAppStorage::new());
    let mut reg = Registration::new(storage);
    assert!(reg.set_enabled(true, 1).is_empty());
    assert_listen(&reg.sync_listener(true, 1), 1);
    assert!(
        reg.outcome(&listening(1, Err(FileError::Io)), true, 2)
            .is_empty()
    );
    assert!(matches!(reg.issue(), Some(AutofillIssue::Connection)));
    assert!(!reg.accepts_ipc());
    assert!(reg.set_enabled(true, 3).is_empty());
    assert_listen(&reg.sync_listener(true, 3), 3);
    assert!(reg.outcome(&listening(3, Ok(())), true, 4).is_empty());
    assert_stop(&reg.set_enabled(false, 5), 5);
    assert!(
        reg.outcome(&stopped(5, Err(FileError::Io)), false, 6)
            .is_empty()
    );
    assert!(matches!(reg.issue(), Some(AutofillIssue::Connection)));
    assert!(!reg.accepts_ipc());
    assert_stop(&reg.set_enabled(false, 7), 7);
    assert!(
        reg.outcome(&stopped(7, Err(FileError::NotFound)), false, 8)
            .is_empty()
    );
    assert!(!reg.busy());
}

#[test]
fn enabling_retries_failed_settings_writes_before_listening() {
    let storage = Arc::new(MemoryAppStorage::new());
    let mut reg = Registration::new(storage.clone());
    storage.set_file_is_dir(SETTINGS, true);
    assert!(reg.set_enabled(true, 1).is_empty());
    assert!(matches!(reg.issue(), Some(AutofillIssue::Connection)));
    assert!(reg.sync_listener(true, 1).is_empty());
    assert!(!reg.accepts_ipc());
    storage.set_file_is_dir(SETTINGS, false);
    assert!(reg.set_enabled(true, 2).is_empty());
    assert_listen(&reg.sync_listener(true, 2), 2);
}

#[test]
fn identity_loss_stops_an_active_listener_until_identity_returns() {
    let storage = Arc::new(MemoryAppStorage::new());
    let mut reg = Registration::new(storage);
    assert!(reg.set_enabled(true, 1).is_empty());
    assert_listen(&reg.sync_listener(true, 1), 1);
    assert!(reg.outcome(&listening(1, Ok(())), true, 2).is_empty());
    assert!(reg.accepts_ipc());
    assert_stop(&reg.sync_listener(false, 3), 3);
    assert!(!reg.accepts_ipc());
    assert!(reg.outcome(&stopped(3, Ok(())), false, 4).is_empty());
    assert_listen(&reg.sync_listener(true, 5), 5);
}
