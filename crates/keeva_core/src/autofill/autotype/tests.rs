use keepass::Database;
use keepass::db::{AutoType, AutoTypeAssociation, fields};
use keeva_platform::{
    GlobalHotkey, HOTKEY_MOD_CTRL, HotkeyKey, InputInjectionError, InputKey, InputStep,
};

use super::engine::{AutoTypeSettings, AutoTypeTriggerResult};
use super::matcher::{
    AutoTypeMatchLevel, DesktopWindowTarget, is_browser_target, match_desktop_entries,
    strip_browser_title_suffix, suggested_window_pattern,
};
use super::sequence::{DEFAULT_AUTOTYPE_SEQUENCE, SequenceError, expand_sequence};
use super::{AutoTypeState, is_own_desktop_window, wildcard_match};
use crate::autofill::OTP_FIELD;
use crate::autofill::lookup::AutofillLookupCache;
use crate::autofill::requests::Vault;

fn synthetic_db() -> Database {
    let mut db = Database::new();
    {
        let mut root = db.root_mut();

        let mut work = root.add_group();
        work.name = "Work".into();
        work.enable_autotype = Some(true);
        work.default_autotype_sequence = Some("{USERNAME}{TAB}{PASSWORD}".into());

        let mut e1 = work.add_entry();
        e1.set_unprotected(fields::TITLE, "VPN Client");
        e1.set_unprotected(fields::USERNAME, "alice");
        e1.set_protected(fields::PASSWORD, "synthetic-pw-1");
        e1.set_protected(
            OTP_FIELD,
            "otpauth://totp/VPN:alice?secret=JBSWY3DPEHPK3PXP",
        );
        e1.set_protected("PIN", "4321");
        e1.autotype = Some(AutoType {
            enabled: true,
            default_sequence: None,
            data_transfer_obfuscation: Default::default(),
            associations: vec![AutoTypeAssociation {
                window: "*CorpVPN*".into(),
                sequence: "{USERNAME}{TAB}{PASSWORD}{TAB}{TOTP}{ENTER}".into(),
            }],
        });
    }
    {
        let mut root = db.root_mut();

        let mut disabled = root.add_group();
        disabled.name = "Disabled".into();
        disabled.enable_autotype = Some(false);

        let mut e2 = disabled.add_entry();
        e2.set_unprotected(fields::TITLE, "VPN Client");
        e2.set_unprotected(fields::USERNAME, "disabled");
        e2.set_protected(fields::PASSWORD, "synthetic-pw-2");
        e2.autotype = Some(AutoType {
            enabled: true,
            default_sequence: None,
            data_transfer_obfuscation: Default::default(),
            associations: vec![],
        });
    }
    {
        let mut root = db.root_mut();

        let mut e3 = root.add_entry();
        e3.set_unprotected(fields::TITLE, "SSH Bastion");
        e3.set_unprotected(fields::USERNAME, "ops");
        e3.set_protected(fields::PASSWORD, "synthetic-pw-3");
    }

    db
}

#[test]
fn wildcard_match_handles_case_insensitivity_and_stars() {
    assert!(wildcard_match("*corpvpn*", "Login - CorpVPN Client"));
    assert!(wildcard_match("ssh ?astion*", "SSH Bastion (prod)"));
    assert!(!wildcard_match("*admin*", "User Portal"));
    assert!(wildcard_match("***", "anything"));
    assert!(wildcard_match("", ""));
}

#[test]
fn lookup_inherits_group_autotype_and_matches_associations_before_titles() {
    let db = synthetic_db();
    let mut cache = AutofillLookupCache::default();
    let vault = Vault::Open {
        epoch: 1,
        generation: 1,
        library: "lib",
        database: &db,
    };
    let lookup = cache.sync_vault(vault).unwrap();

    let target = DesktopWindowTarget {
        window_handle: "0x100".into(),
        window_title: "CorpVPN Sign In".into(),
        app_id: Some("com.example.vpn".into()),
        app_name: Some("CorpVPN".into()),
    };
    let matches = match_desktop_entries(lookup, &db, &target, None);
    assert_eq!(matches.len(), 1);
    assert_eq!(matches[0].match_level, AutoTypeMatchLevel::Association);
    assert_eq!(
        matches[0].sequence,
        "{USERNAME}{TAB}{PASSWORD}{TAB}{TOTP}{ENTER}"
    );
}

#[test]
fn sequence_expander_resolves_totp_custom_fields_and_enforces_bounds() {
    let db = synthetic_db();
    let entry = db
        .iter_all_entries()
        .find(|e| {
            e.fields
                .get(fields::TITLE)
                .is_some_and(|v| v.get() == "VPN Client")
                && e.fields
                    .get(fields::USERNAME)
                    .is_some_and(|v| v.get() == "alice")
        })
        .unwrap();
    let steps = expand_sequence(
        &entry,
        "{CLEARFIELD}{USERNAME}{TAB}{PASSWORD}{TAB}{S:PIN}{TAB}{TOTP}{DELAY 50}{ENTER}",
        1_700_000_000_000,
    )
    .unwrap();
    assert_eq!(steps[0], InputStep::Key(InputKey::ClearField));
    assert!(matches!(&steps[1], InputStep::Text(t) if t.as_str() == "alice"));
    assert_eq!(steps[2], InputStep::Key(InputKey::Tab));
    assert!(matches!(&steps[3], InputStep::Text(t) if t.as_str() == "synthetic-pw-1"));
    assert!(matches!(&steps[5], InputStep::Text(t) if t.as_str() == "4321"));
    assert!(matches!(&steps[7], InputStep::Text(t) if t.len() == 6));
    assert_eq!(steps[8], InputStep::DelayMs(50));
    assert_eq!(steps[9], InputStep::Key(InputKey::Enter));

    assert_eq!(
        expand_sequence(&entry, "{UNKNOWN}", 1000),
        Err(SequenceError::UnknownPlaceholder)
    );
    assert_eq!(
        expand_sequence(&entry, "{DELAY 99999}", 1000),
        Err(SequenceError::DelayLimitExceeded)
    );
    assert_eq!(
        expand_sequence(&entry, DEFAULT_AUTOTYPE_SEQUENCE, 1000)
            .unwrap()
            .len(),
        4
    );
}

#[test]
fn state_machine_handles_direct_perform_picker_and_lock_revocation() {
    let db = synthetic_db();
    let vault = Vault::Open {
        epoch: 1,
        generation: 1,
        library: "lib",
        database: &db,
    };
    let hk = GlobalHotkey {
        modifiers: HOTKEY_MOD_CTRL,
        key: HotkeyKey::Backquote,
    };
    let mut state = AutoTypeState::default();
    state.apply_settings(AutoTypeSettings {
        enabled: true,
        hotkey: Some(hk),
        always_confirm: false,
    });
    assert_eq!(
        state.desired_hotkey_change(true, || 10),
        Some((10, Some(hk)))
    );
    assert!(state.on_hotkey_result(10, Ok(())));

    let own = DesktopWindowTarget {
        window_handle: "1".into(),
        window_title: "Keeva".into(),
        app_id: Some("tech.taicheng.keeva".into()),
        app_name: Some("Keeva".into()),
    };
    assert!(is_own_desktop_window(&own));
    assert!(matches!(
        state.trigger(own, vault, 1_000),
        AutoTypeTriggerResult::Ignored
    ));

    let target = DesktopWindowTarget {
        window_handle: "0x42".into(),
        window_title: "CorpVPN - Login".into(),
        app_id: Some("com.example.vpn".into()),
        app_name: None,
    };
    match state.trigger(target.clone(), vault, 2_000) {
        AutoTypeTriggerResult::DirectPerform {
            window_handle,
            steps,
        } => {
            assert_eq!(window_handle, "0x42");
            assert!(!steps.is_empty());
        }
        _ => panic!("expected direct perform"),
    }

    // With always_confirm enabled, trigger opens picker and requires confirmation.
    state.apply_settings(AutoTypeSettings {
        enabled: true,
        hotkey: Some(hk),
        always_confirm: true,
    });
    assert!(matches!(
        state.trigger(target, vault, 3_000),
        AutoTypeTriggerResult::ShowPicker
    ));
    let view = state.view(vault, None, true, 3_100).unwrap();
    assert_eq!(view.candidates.len(), 1);
    assert_eq!(view.remember_pattern.as_deref(), Some("*CorpVPN - Login*"));
    assert!(
        !view.candidates[0]
            .sequence_preview
            .contains("synthetic-pw-1")
    );

    let err = state.confirm(&view.session_id, "bad", false, vault, 3_200);
    assert_eq!(err, Err(InputInjectionError::Failed));

    state.clear_on_lock();
    assert!(state.view(vault, None, true, 3_300).is_none());
    assert_eq!(state.desired_hotkey_change(false, || 11), Some((11, None)));
}

#[test]
fn sequence_claim_is_one_shot_and_revoked_by_epoch_or_lock() {
    let mut state = AutoTypeState::default();
    state.set_sequence_token(42, 7);
    assert!(!state.claim_sequence(41, 7));
    assert!(!state.claim_sequence(42, 8));
    assert!(state.claim_sequence(42, 7));
    assert!(!state.claim_sequence(42, 7));

    state.set_sequence_token(43, 7);
    state.clear_on_lock();
    assert!(!state.claim_sequence(43, 7));
}

#[test]
fn concurrent_trigger_is_ignored_while_sequence_is_in_flight() {
    let db = synthetic_db();
    let vault = Vault::Open {
        epoch: 1,
        generation: 1,
        library: "lib",
        database: &db,
    };
    let hk = GlobalHotkey {
        modifiers: HOTKEY_MOD_CTRL,
        key: HotkeyKey::Backquote,
    };
    let mut state = AutoTypeState::default();
    state.apply_settings(AutoTypeSettings {
        enabled: true,
        hotkey: Some(hk),
        always_confirm: false,
    });
    state.set_sequence_token(99, 1);
    assert!(state.has_in_flight_sequence());
    let target = DesktopWindowTarget {
        window_handle: "0x42".into(),
        window_title: "CorpVPN - Login".into(),
        app_id: Some("com.example.vpn".into()),
        app_name: None,
    };
    assert!(matches!(
        state.trigger(target, vault, 2_000),
        AutoTypeTriggerResult::Ignored
    ));
    assert!(state.has_in_flight_sequence());
}

#[test]
fn search_honors_autotype_disabled_and_preserves_association_sequence() {
    let db = synthetic_db();
    let mut cache = AutofillLookupCache::default();
    let vault = Vault::Open {
        epoch: 1,
        generation: 1,
        library: "lib",
        database: &db,
    };
    let lookup = cache.sync_vault(vault).unwrap();
    let target = DesktopWindowTarget {
        window_handle: "0x100".into(),
        window_title: "CorpVPN Sign In".into(),
        app_id: Some("com.example.vpn".into()),
        app_name: Some("CorpVPN".into()),
    };
    let matches = match_desktop_entries(lookup, &db, &target, Some("VPN"));
    assert_eq!(matches.len(), 1);
    assert_eq!(matches[0].username, "alice");
    assert_eq!(matches[0].match_level, AutoTypeMatchLevel::Association);
    assert_eq!(
        matches[0].sequence,
        "{USERNAME}{TAB}{PASSWORD}{TAB}{TOTP}{ENTER}"
    );
}

#[test]
fn url_and_app_matching_strips_browser_suffixes_and_avoids_false_positives() {
    let mut db = Database::new();
    {
        let mut root = db.root_mut();

        let mut gh = root.add_entry();
        gh.set_unprotected(fields::TITLE, "Code Hosting");
        gh.set_unprotected(fields::USERNAME, "dev");
        gh.set_protected(fields::PASSWORD, "synthetic-gh");
        gh.set_unprotected(fields::URL, "https://github.com/login");

        let mut google = root.add_entry();
        google.set_unprotected(fields::TITLE, "Work Mail");
        google.set_unprotected(fields::USERNAME, "me");
        google.set_protected(fields::PASSWORD, "synthetic-g");
        google.set_unprotected(fields::URL, "https://google.com");

        let mut ms = root.add_entry();
        ms.set_unprotected(fields::TITLE, "Azure Portal");
        ms.set_unprotected(fields::USERNAME, "ops");
        ms.set_protected(fields::PASSWORD, "synthetic-ms");
        ms.set_unprotected(fields::URL, "https://microsoft.com");

        let mut slack = root.add_entry();
        slack.set_unprotected(fields::TITLE, "Team Chat");
        slack.set_unprotected(fields::USERNAME, "alice");
        slack.set_protected(fields::PASSWORD, "synthetic-slack");
        slack.set_unprotected(fields::URL, "https://slack.com");
    }

    let mut cache = AutofillLookupCache::default();
    let vault = Vault::Open {
        epoch: 1,
        generation: 1,
        library: "lib",
        database: &db,
    };
    let lookup = cache.sync_vault(vault).unwrap();

    let chrome_gh = DesktopWindowTarget {
        window_handle: "0x1".into(),
        window_title: "Sign in to GitHub - Google Chrome".into(),
        app_id: Some("com.google.Chrome".into()),
        app_name: Some("Google Chrome".into()),
    };
    assert!(is_browser_target(&chrome_gh));
    assert_eq!(
        strip_browser_title_suffix(&chrome_gh.window_title, &chrome_gh),
        "Sign in to GitHub"
    );
    let matches = match_desktop_entries(lookup, &db, &chrome_gh, None);
    assert_eq!(matches.len(), 1);
    assert_eq!(matches[0].title, "Code Hosting");
    assert_eq!(matches[0].match_level, AutoTypeMatchLevel::Title);

    let edge_tab = DesktopWindowTarget {
        window_handle: "0x2".into(),
        window_title: "Release Notes - Microsoft Edge".into(),
        app_id: Some("msedge.exe".into()),
        app_name: Some("Microsoft Edge".into()),
    };
    assert!(is_browser_target(&edge_tab));
    let edge_matches = match_desktop_entries(lookup, &db, &edge_tab, None);
    assert!(edge_matches.is_empty());

    let native_slack = DesktopWindowTarget {
        window_handle: "0x3".into(),
        window_title: "General".into(),
        app_id: Some("com.tinyspeck.slackmacgap".into()),
        app_name: Some("Slack".into()),
    };
    assert!(!is_browser_target(&native_slack));
    let slack_matches = match_desktop_entries(lookup, &db, &native_slack, None);
    assert_eq!(slack_matches.len(), 1);
    assert_eq!(slack_matches[0].title, "Team Chat");
    assert_eq!(slack_matches[0].match_level, AutoTypeMatchLevel::Title);
}

#[test]
fn suggested_window_pattern_handles_native_browser_wildcards_and_empty() {
    let native = DesktopWindowTarget {
        window_handle: "1".into(),
        window_title: "Login Dialog".into(),
        app_id: Some("com.example.vpn".into()),
        app_name: Some("Corp*VPN?".into()),
    };
    assert_eq!(
        suggested_window_pattern(&native).as_deref(),
        Some("*CorpVPN*")
    );

    let browser = DesktopWindowTarget {
        window_handle: "2".into(),
        window_title: "GitHub - Google Chrome".into(),
        app_id: Some("com.google.Chrome".into()),
        app_name: Some("Google Chrome".into()),
    };
    assert_eq!(
        suggested_window_pattern(&browser).as_deref(),
        Some("*GitHub*")
    );

    let fallback_app_id = DesktopWindowTarget {
        window_handle: "3".into(),
        window_title: "".into(),
        app_id: Some("com.example.client".into()),
        app_name: Some("***".into()),
    };
    assert_eq!(
        suggested_window_pattern(&fallback_app_id).as_deref(),
        Some("*com.example.client*")
    );

    let empty = DesktopWindowTarget {
        window_handle: "4".into(),
        window_title: "  *?  ".into(),
        app_id: None,
        app_name: None,
    };
    assert_eq!(suggested_window_pattern(&empty), None);
}

#[test]
fn confirm_remember_window_emits_pending_pattern_only_on_success() {
    let db = synthetic_db();
    let vault = Vault::Open {
        epoch: 1,
        generation: 1,
        library: "lib",
        database: &db,
    };
    let hk = GlobalHotkey {
        modifiers: HOTKEY_MOD_CTRL,
        key: HotkeyKey::Backquote,
    };
    let mut state = AutoTypeState::default();
    state.apply_settings(AutoTypeSettings {
        enabled: true,
        hotkey: Some(hk),
        always_confirm: true,
    });

    let target = DesktopWindowTarget {
        window_handle: "0x77".into(),
        window_title: "SSH Bastion Login".into(),
        app_id: Some("com.example.term".into()),
        app_name: Some("TermApp".into()),
    };

    assert!(matches!(
        state.trigger(target.clone(), vault, 1_000),
        AutoTypeTriggerResult::ShowPicker
    ));
    let view = state.view(vault, None, true, 1_100).unwrap();
    assert_eq!(view.remember_pattern.as_deref(), Some("*TermApp*"));
    let entry_ref = view.candidates[0].entry.clone();
    state
        .confirm(&view.session_id, &entry_ref, true, vault, 1_200)
        .unwrap();
    state.set_sequence_token(50, 1);
    let (changed, remember) = state.on_sequence_result(50, Ok(()));
    assert!(changed);
    assert_eq!(
        remember.as_ref().map(|(_, p)| p.as_str()),
        Some("*TermApp*")
    );

    // Failure clears pending_remember without returning it.
    assert!(matches!(
        state.trigger(target, vault, 2_000),
        AutoTypeTriggerResult::ShowPicker
    ));
    let view = state.view(vault, None, true, 2_100).unwrap();
    let entry_ref = view.candidates[0].entry.clone();
    state
        .confirm(&view.session_id, &entry_ref, true, vault, 2_200)
        .unwrap();
    state.set_sequence_token(51, 1);
    let (changed, remember) = state.on_sequence_result(51, Err(InputInjectionError::FocusChanged));
    assert!(changed);
    assert!(remember.is_none());
}
