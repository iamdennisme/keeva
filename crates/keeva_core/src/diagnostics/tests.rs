use super::*;
use keeva_platform::MemoryAppStorage;
use std::sync::{Arc, Barrier};

fn diag_key(suffix: &str) -> String {
    format!("{DIAGNOSTICS_DIR_NAME}/{DIAGNOSTICS_FILE_NAME}{suffix}")
}

fn sample_event(op_id: u64) -> DiagnosticEvent {
    DiagnosticEvent::new(
        DiagnosticLevel::INFO,
        DiagnosticOp::SafeSave,
        DiagnosticStage::AtomicReplace,
        DiagnosticOutcome::Succeeded,
        op_id,
    )
    .vault(Some("11111111-1111-1111-1111-111111111111".into()))
}

#[test]
fn rotation_bounds_file_sizes_and_count() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), true);

    let sample_line = serde_json::to_string(&DiagnosticRecord {
        ts_ms: 1,
        level: DiagnosticLevel::INFO,
        op: DiagnosticOp::SafeSave,
        stage: DiagnosticStage::AtomicReplace,
        outcome: DiagnosticOutcome::Succeeded,
        op_id: 100_000,
        vault_id: Some("11111111-1111-1111-1111-111111111111".into()),
        related_op_id: None,
        identity_fingerprint: None,
        system_error: None,
        reason: None,
        meta: None,
    })
    .unwrap()
    .len()
        + 1;
    let needed = (MAX_DIAGNOSTIC_FILE_BYTES * 3 / sample_line) + 500;
    for op_id in 1..=(needed as u64) {
        logger.record(sample_event(op_id));
    }

    let keys = storage.list_dir(DIAGNOSTICS_DIR_NAME);
    assert_eq!(keys.len(), MAX_DIAGNOSTIC_FILES);
    for suffix in [".2", ".1", ""] {
        let content = storage.read_raw(&diag_key(suffix)).unwrap();
        assert!(content.len() <= MAX_DIAGNOSTIC_FILE_BYTES);
        assert!(!content.is_empty());
        assert!(content.ends_with(b"\n"));
        for line in String::from_utf8(content).unwrap().lines() {
            let parsed: DiagnosticRecord = serde_json::from_str(line).unwrap();
            assert!(parsed.op_id >= 1);
        }
    }

    let snapshot = logger.export_snapshot().unwrap();
    let text = String::from_utf8(snapshot).unwrap();
    let ids: Vec<u64> = text
        .lines()
        .map(|line| {
            serde_json::from_str::<DiagnosticRecord>(line)
                .unwrap()
                .op_id
        })
        .collect();
    assert!(!ids.is_empty());
    for pair in ids.windows(2) {
        assert_eq!(pair[0] + 1, pair[1]);
    }
}

#[test]
fn concurrent_write_and_export_snapshot_has_no_gaps_or_duplicates() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = Arc::new(DiagnosticLogger::new());
    logger.configure(storage, true);

    let writer_logger = Arc::clone(&logger);
    let stop = Arc::new(AtomicBool::new(false));
    let writer_stop = Arc::clone(&stop);

    let writer = std::thread::spawn(move || {
        let mut seq = 1u64;
        while !writer_stop.load(Ordering::Acquire) || seq < 200 {
            writer_logger.record(sample_event(seq));
            seq += 1;
        }
    });

    for _ in 0..40 {
        if matches!(logger.has_logs_state(), Ok(true)) {
            let snapshot = logger.export_snapshot().unwrap();
            let text = String::from_utf8(snapshot).unwrap();
            let ids: Vec<u64> = text
                .lines()
                .map(|l| serde_json::from_str::<DiagnosticRecord>(l).unwrap().op_id)
                .collect();
            assert!(!ids.is_empty());
            for pair in ids.windows(2) {
                assert_eq!(pair[0] + 1, pair[1]);
            }
        }
        std::thread::yield_now();
    }

    stop.store(true, Ordering::Release);
    writer.join().unwrap();
}

#[test]
fn concurrent_clear_rejects_duplicate_and_prevents_cleared_records_from_reappearing() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = Arc::new(DiagnosticLogger::new());
    logger.configure(storage, true);

    let line_len = 200usize;
    let pre_count = (MAX_DIAGNOSTIC_FILE_BYTES * 2 / line_len) as u64;
    for op_id in 1..=pre_count {
        logger.record(sample_event(op_id));
    }

    let entered = Arc::new(Barrier::new(2));
    let proceed = Arc::new(Barrier::new(2));
    let entered_hook = Arc::clone(&entered);
    let proceed_hook = Arc::clone(&proceed);
    logger.set_clear_hook(Some(Box::new(move || {
        entered_hook.wait();
        proceed_hook.wait();
    })));

    let logger_1 = Arc::clone(&logger);
    let t1 = std::thread::spawn(move || logger_1.clear());
    entered.wait();
    assert_eq!(logger.clear(), Err(DiagnosticClearError::Busy));
    proceed.wait();
    assert_eq!(t1.join().unwrap(), Ok(()));
    logger.set_clear_hook(None);
    assert_eq!(logger.has_logs_state(), Ok(false));

    for op_id in 1..=500u64 {
        logger.record(sample_event(op_id));
    }
    let logger_w = Arc::clone(&logger);
    let start = Arc::new(Barrier::new(2));
    let start_w = Arc::clone(&start);
    let writer = std::thread::spawn(move || {
        start_w.wait();
        for op_id in 1_000_000..1_000_500u64 {
            logger_w.record(sample_event(op_id));
        }
    });
    start.wait();
    assert_eq!(logger.clear(), Ok(()));
    writer.join().unwrap();

    if matches!(logger.has_logs_state(), Ok(true)) {
        let snapshot = logger.export_snapshot().unwrap();
        let text = String::from_utf8(snapshot).unwrap();
        for line in text.lines() {
            let record: DiagnosticRecord = serde_json::from_str(line).unwrap();
            assert!(
                record.op_id >= 1_000_000,
                "pre-clear record {} reappeared",
                record.op_id
            );
        }
    }
}

#[test]
fn corrupt_half_lines_are_ignored_and_never_stitched_on_append() {
    let storage = Arc::new(MemoryAppStorage::new());
    storage.seed_bytes(&diag_key(""), br#"{"ts_ms":1,"level":"INFO""#);

    let logger = DiagnosticLogger::new();
    logger.configure(storage, true);
    assert_eq!(logger.has_logs_state(), Ok(false));
    assert_eq!(logger.export_snapshot(), Err(DiagnosticExportError::NoLogs));

    logger.record(sample_event(42));
    assert_eq!(logger.has_logs_state(), Ok(true));
    let snapshot = String::from_utf8(logger.export_snapshot().unwrap()).unwrap();
    let lines: Vec<_> = snapshot.lines().collect();
    assert_eq!(lines.len(), 1);
    let parsed: DiagnosticRecord = serde_json::from_str(lines[0]).unwrap();
    assert_eq!(parsed.op_id, 42);
}

#[test]
fn export_rejects_and_never_copies_unknown_fields() {
    let storage = Arc::new(MemoryAppStorage::new());
    let lines = [
        r#"{"ts_ms":1,"level":"INFO","op":"safe_save","stage":"atomic_replace","outcome":"succeeded","op_id":1,"unknown_secret":"SYNTH_UNKNOWN_TOP"}"#,
        r#"{"ts_ms":2,"level":"INFO","op":"safe_save","stage":"atomic_replace","outcome":"succeeded","op_id":2,"meta":{"writable":true,"secret_path":"SYNTH_UNKNOWN_META"}}"#,
        r#"{"ts_ms":3,"level":"ERROR","op":"safe_save","stage":"atomic_replace","outcome":"failed","op_id":3,"system_error":{"domain":"posix","code":13,"raw":"SYNTH_UNKNOWN_SYS"}}"#,
    ];
    storage.seed_bytes(&diag_key(""), format!("{}\n", lines.join("\n")));

    let logger = DiagnosticLogger::new();
    logger.configure(storage, true);
    assert_eq!(logger.has_logs_state(), Ok(false));
    assert_eq!(logger.export_snapshot(), Err(DiagnosticExportError::NoLogs));

    logger.record(sample_event(99));
    assert_eq!(logger.has_logs_state(), Ok(true));
    let exported = String::from_utf8(logger.export_snapshot().unwrap()).unwrap();
    assert!(!exported.contains("SYNTH_UNKNOWN_TOP"));
    assert!(!exported.contains("SYNTH_UNKNOWN_META"));
    assert!(!exported.contains("SYNTH_UNKNOWN_SYS"));
    let exported_lines: Vec<_> = exported.lines().collect();
    assert_eq!(exported_lines.len(), 1);
    let parsed: DiagnosticRecord = serde_json::from_str(exported_lines[0]).unwrap();
    assert_eq!(parsed.op_id, 99);
}

#[test]
fn export_snapshot_fails_on_unreadable_retained_file_instead_of_partial_success() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), true);

    logger.record(sample_event(1));
    storage.seed_bytes(&diag_key(".1"), b"not-even-reached");
    storage.set_file_mode(&diag_key(".1"), 0o000);

    let res = logger.export_snapshot();
    assert_eq!(
        res,
        Err(DiagnosticExportError::File(FileError::PermissionDenied))
    );
}

#[test]
fn non_uuid_vault_id_is_stripped_on_record_and_parse_and_optional_fields_restricted() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), true);

    logger.record(
        DiagnosticEvent::new(
            DiagnosticLevel::INFO,
            DiagnosticOp::SettingsSave,
            DiagnosticStage::RustDecision,
            DiagnosticOutcome::Succeeded,
            10,
        )
        .vault(Some("/secret/vault/name.kdbx".into()))
        .related_op(Some(99))
        .fingerprint(Some("abcdef01".into()))
        .meta(DiagnosticMeta {
            kdbx_minor: Some(1),
            writable: Some(true),
            ..DiagnosticMeta::default()
        }),
    );

    let retained = String::from_utf8(storage.read_raw(&diag_key("")).unwrap()).unwrap();
    assert!(!retained.contains("/secret/vault/name.kdbx"));
    assert!(!retained.contains("abcdef01"));
    assert!(!retained.contains("related_op_id"));
    let parsed: DiagnosticRecord = serde_json::from_str(retained.lines().next().unwrap()).unwrap();
    assert_eq!(parsed.vault_id, None);
    assert_eq!(parsed.related_op_id, None);
    assert_eq!(parsed.identity_fingerprint, None);
    assert_eq!(parsed.meta, None);

    let legacy_line = r#"{"ts_ms":5,"level":"INFO","op":"clipboard_write","stage":"request","outcome":"started","op_id":11,"vault_id":"legacy-name-leak","related_op_id":7,"identity_fingerprint":"01234567","meta":{"kdbx_minor":1}}"#;
    storage.seed_bytes(&diag_key(""), format!("{legacy_line}\n"));
    let exported = String::from_utf8(logger.export_snapshot().unwrap()).unwrap();
    assert!(!exported.contains("legacy-name-leak"));
    assert!(!exported.contains("01234567"));
    assert!(!exported.contains("related_op_id"));
    assert!(!exported.contains("kdbx_minor"));
    let exp_record: DiagnosticRecord =
        serde_json::from_str(exported.lines().next().unwrap()).unwrap();
    assert_eq!(exp_record.op_id, 11);
    assert_eq!(exp_record.vault_id, None);
}

#[test]
fn missing_trailing_newline_tail_is_truncated_instead_of_promoted_on_append() {
    let storage = Arc::new(MemoryAppStorage::new());
    let un_terminated = r#"{"ts_ms":1,"level":"INFO","op":"safe_save","stage":"atomic_replace","outcome":"succeeded","op_id":77}"#;
    storage.seed_bytes(&diag_key(""), un_terminated.as_bytes());

    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), true);
    assert_eq!(logger.has_logs_state(), Ok(false));

    logger.record(sample_event(88));
    let exported = String::from_utf8(logger.export_snapshot().unwrap()).unwrap();
    let ids: Vec<u64> = exported
        .lines()
        .map(|l| serde_json::from_str::<DiagnosticRecord>(l).unwrap().op_id)
        .collect();
    assert_eq!(ids, vec![88]);

    let complete = serde_json::to_string(&DiagnosticRecord {
        ts_ms: 2,
        level: DiagnosticLevel::INFO,
        op: DiagnosticOp::SafeSave,
        stage: DiagnosticStage::AtomicReplace,
        outcome: DiagnosticOutcome::Succeeded,
        op_id: 55,
        vault_id: None,
        related_op_id: None,
        identity_fingerprint: None,
        system_error: None,
        reason: None,
        meta: None,
    })
    .unwrap();
    storage.seed_bytes(&diag_key(""), format!("{complete}\n{un_terminated}"));

    logger.record(sample_event(99));
    let exported = String::from_utf8(logger.export_snapshot().unwrap()).unwrap();
    let ids: Vec<u64> = exported
        .lines()
        .map(|l| serde_json::from_str::<DiagnosticRecord>(l).unwrap().op_id)
        .collect();
    assert_eq!(ids, vec![55, 99]);
}

#[test]
fn unreadable_log_file_reports_error_and_remains_clearable() {
    let storage = Arc::new(MemoryAppStorage::new());
    storage.seed_bytes(&diag_key(""), b"placeholder\n");
    storage.set_file_mode(&diag_key(""), 0o000);

    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), false);
    assert_eq!(logger.has_logs_state(), Err(FileError::PermissionDenied));
    assert_eq!(
        logger.export_snapshot(),
        Err(DiagnosticExportError::File(FileError::PermissionDenied))
    );
    assert_eq!(logger.clear(), Ok(()));
    assert!(storage.read_raw(&diag_key("")).is_none());
    assert_eq!(logger.has_logs_state(), Ok(false));
}

#[test]
fn record_uses_injected_clock_wall_time() {
    struct FakeClock(AtomicU64);

    impl crate::Clock for FakeClock {
        fn wall_ms(&self) -> u64 {
            self.0.load(Ordering::SeqCst)
        }
        fn monotonic_ms(&self) -> u64 {
            self.0.load(Ordering::SeqCst)
        }
    }

    let storage = Arc::new(MemoryAppStorage::new());
    let clock = Arc::new(FakeClock(AtomicU64::new(1_700_000_000_123)));
    let logger = DiagnosticLogger::with_clock(clock.clone());
    logger.configure(storage, true);

    logger.record(sample_event(1));
    clock.0.store(1_700_000_005_456, Ordering::SeqCst);
    logger.record(sample_event(2));

    let exported = String::from_utf8(logger.export_snapshot().unwrap()).unwrap();
    let records: Vec<DiagnosticRecord> = exported
        .lines()
        .map(|line| serde_json::from_str(line).unwrap())
        .collect();
    assert_eq!(records.len(), 2);
    assert_eq!(records[0].ts_ms, 1_700_000_000_123);
    assert_eq!(records[1].ts_ms, 1_700_000_005_456);
}

#[test]
fn illegal_log_permissions_are_rejected_without_repairing_mode() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), true);

    logger.record(sample_event(1));
    storage.set_file_mode(&diag_key(""), 0o644);
    logger.record(sample_event(2));

    let content = String::from_utf8(storage.read_raw(&diag_key("")).unwrap()).unwrap();
    let ids: Vec<u64> = content
        .lines()
        .map(|line| {
            serde_json::from_str::<DiagnosticRecord>(line)
                .unwrap()
                .op_id
        })
        .collect();
    assert_eq!(
        ids,
        vec![1],
        "logger must refuse appending to a log file with illegal permissions"
    );
    assert_eq!(logger.has_logs_state(), Err(FileError::PermissionDenied));
    assert_eq!(
        logger.export_snapshot(),
        Err(DiagnosticExportError::File(FileError::PermissionDenied))
    );
}

#[test]
fn clear_rejects_regular_file_at_diagnostics_dir_and_accepts_missing_dir() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), false);

    assert_eq!(logger.clear(), Ok(()));

    storage.seed_bytes(DIAGNOSTICS_DIR_NAME, b"not a directory");
    assert_eq!(logger.clear(), Err(DiagnosticClearError::Io));
}

#[test]
fn parse_complete_line_rejects_embedded_newlines_and_blank_lines() {
    let valid_json = serde_json::to_string(&DiagnosticRecord {
        ts_ms: 1,
        level: DiagnosticLevel::INFO,
        op: DiagnosticOp::SafeSave,
        stage: DiagnosticStage::AtomicReplace,
        outcome: DiagnosticOutcome::Succeeded,
        op_id: 7,
        vault_id: Some("11111111-1111-1111-1111-111111111111".into()),
        related_op_id: None,
        identity_fingerprint: None,
        system_error: None,
        reason: None,
        meta: None,
    })
    .unwrap();
    assert!(sanitize::parse_complete_line(format!("{valid_json}\n").as_bytes()).is_some());
    assert!(sanitize::parse_complete_line(format!("{valid_json}\r\n").as_bytes()).is_some());
    assert!(sanitize::parse_complete_line(format!("\n{valid_json}\n").as_bytes()).is_none());
    assert!(
        sanitize::parse_complete_line(format!("{valid_json}\n{valid_json}\n").as_bytes()).is_none()
    );
    assert!(
        sanitize::parse_complete_line(format!("{valid_json}\r{valid_json}\n").as_bytes()).is_none()
    );
}

#[test]
fn http_status_meta_is_retained_for_allowed_ops_in_range_and_stripped_otherwise() {
    let storage = Arc::new(MemoryAppStorage::new());
    let logger = DiagnosticLogger::new();
    logger.configure(storage.clone(), true);

    for (op, op_id, status) in [
        (DiagnosticOp::CreateVault, 1, Some(428)),
        (DiagnosticOp::SafeSave, 2, Some(405)),
        (DiagnosticOp::CreateVault, 3, Some(0)),
        (DiagnosticOp::CreateVault, 4, Some(999)),
        (DiagnosticOp::SettingsSave, 5, Some(500)),
    ] {
        logger.record(
            DiagnosticEvent::new(
                DiagnosticLevel::ERROR,
                op,
                DiagnosticStage::ExclusiveCreate,
                DiagnosticOutcome::Failed,
                op_id,
            )
            .meta(DiagnosticMeta {
                http_status: status,
                ..DiagnosticMeta::default()
            }),
        );
    }

    let exported = String::from_utf8(logger.export_snapshot().unwrap()).unwrap();
    let records: Vec<DiagnosticRecord> = exported
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    assert_eq!(records.len(), 5);
    assert_eq!(records[0].meta.and_then(|m| m.http_status), Some(428));
    assert_eq!(records[1].meta.and_then(|m| m.http_status), Some(405));
    assert_eq!(records[2].meta, None);
    assert_eq!(records[3].meta, None);
    assert_eq!(records[4].meta, None);
}
