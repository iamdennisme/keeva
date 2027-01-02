use std::sync::Arc;

use keepass::Database;
use keepass::db::{GroupMut, fields};

use super::allowlist::TRUSTED_ANDROID_BROWSERS;
use super::*;
use crate::autofill::OTP_FIELD;
use crate::autofill::requests::Vault;

fn add_test_entry(
    group: &mut GroupMut<'_>,
    title: &str,
    username: &str,
    password: &str,
    url: &str,
    extra: &[(&str, &str, bool)],
) {
    let mut entry = group.add_entry();
    if !title.is_empty() {
        entry.set_unprotected(fields::TITLE, title);
    }
    if !username.is_empty() {
        entry.set_unprotected(fields::USERNAME, username);
    }
    if !password.is_empty() {
        entry.set_protected(fields::PASSWORD, password);
    }
    if !url.is_empty() {
        entry.set_unprotected(fields::URL, url);
    }
    for (k, v, prot) in extra {
        if *prot {
            entry.set_protected(*k, *v);
        } else {
            entry.set_unprotected(*k, *v);
        }
    }
}

fn build_db() -> Database {
    let mut db = Database::new();
    {
        let mut root = db.root_mut();
        add_test_entry(
            &mut root,
            "Example App",
            "app@example.com",
            "synthetic-app-pw",
            "androidapp://com.example.bank",
            &[(
                OTP_FIELD,
                "otpauth://totp/Example:app?secret=JBSWY3DPEHPK3PXP",
                true,
            )],
        );
        add_test_entry(
            &mut root,
            "Web Exact",
            "web@example.com",
            "synthetic-web-pw",
            "https://login.example.com/auth",
            &[],
        );
        add_test_entry(
            &mut root,
            "Web Site",
            "site@example.com",
            "synthetic-site-pw",
            "https://portal.example.com/",
            &[],
        );
        add_test_entry(
            &mut root,
            "Multi URL Custom",
            "kp2a@example.com",
            "synthetic-kp2a-pw",
            "https://other.invalid",
            &[("KP2A_URL", "androidapp://com.example.shop", false)],
        );
        add_test_entry(
            &mut root,
            "Unrelated Other",
            "other@other.net",
            "synthetic-other-pw",
            "https://unrelated.invalid",
            &[],
        );
        add_test_entry(
            &mut root,
            "Password Only",
            "",
            "synthetic-only-pw",
            "androidapp://com.example.passonly",
            &[],
        );
    }

    let trash_id = {
        let mut root = db.root_mut();
        let mut trash = root.add_group();
        add_test_entry(
            &mut trash,
            "Trashed App",
            "trash@example.com",
            "synthetic-trash-pw",
            "androidapp://com.example.bank",
            &[],
        );
        trash.id()
    };
    db.meta.recyclebin_enabled = Some(true);
    db.meta.recyclebin_uuid = Some(trash_id.uuid());
    db
}

fn open_vault<'a>(db: &'a Database, epoch: u64, generation: u64, library: &'a str) -> Vault<'a> {
    Vault::Open {
        epoch,
        generation,
        library,
        database: db,
    }
}

#[test]
fn locked_and_unavailable_vaults_return_locked_without_candidates() {
    let mut state = SystemFillState::default();
    let query = SystemFillQuery {
        target: SystemFillTarget {
            app_id: Some("com.example.bank".into()),
            ..Default::default()
        },
        field_set: SystemFillFieldSet::UsernamePassword,
        search: None,
        require_username_and_password: false,
    };
    assert_eq!(
        state.query(
            &query,
            Vault::Locked {
                epoch: 1,
                library: "v1"
            },
            false,
            1000
        ),
        SystemFillQueryResult::Locked {
            has_target_vault: true
        }
    );
    assert_eq!(
        state.query(&query, Vault::Unavailable, false, 1000),
        SystemFillQueryResult::Locked {
            has_target_vault: false
        }
    );
}

#[test]
fn strict_matching_separates_app_trusted_browser_and_untrusted_web_domain() {
    let db = build_db();
    let vault = open_vault(&db, 1, 1, "v1");
    let mut state = SystemFillState::default();

    let SystemFillQueryResult::Candidates {
        target_label,
        show_app_search,
        items,
    } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                web_domain: Some("login.example.com".into()),
                web_scheme: Some("https".into()),
                web_origin_verified_by_os: false,
            },
            field_set: SystemFillFieldSet::UsernamePassword,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        1000,
    )
    else {
        panic!("expected candidates");
    };
    assert_eq!(target_label, "com.example.bank");
    assert!(show_app_search);
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].title, "Example App");
    assert_eq!(items[0].match_level, SystemFillMatchLevel::App);
    assert!(!items[0].requires_confirmation);
    assert!(items[0].has_totp);

    let SystemFillQueryResult::Candidates {
        target_label,
        show_app_search,
        items,
    } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.android.chrome".into()),
                web_domain: Some("login.example.com".into()),
                web_scheme: Some("https".into()),
                web_origin_verified_by_os: false,
            },
            field_set: SystemFillFieldSet::UsernamePassword,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        1000,
    )
    else {
        panic!("expected candidates");
    };
    assert_eq!(target_label, "https://login.example.com");
    assert!(show_app_search);
    assert_eq!(items.len(), 2);
    assert_eq!(items[0].title, "Web Exact");
    assert_eq!(items[0].match_level, SystemFillMatchLevel::Host);
    assert_eq!(items[1].title, "Web Site");
    assert_eq!(items[1].match_level, SystemFillMatchLevel::Site);

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.android.chrome".into()),
                web_domain: Some("login.example.com".into()),
                web_scheme: Some("http".into()),
                web_origin_verified_by_os: true,
            },
            field_set: SystemFillFieldSet::UsernamePassword,
            search: Some("Web".into()),
            require_username_and_password: false,
        },
        vault,
        false,
        1000,
    ) else {
        panic!("expected candidates");
    };
    assert!(items.is_empty());

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.shop".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::UsernamePassword,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        1000,
    ) else {
        panic!("expected candidates");
    };
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].title, "Multi URL Custom");
    assert_eq!(items[0].match_level, SystemFillMatchLevel::App);

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.passonly".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::UsernamePassword,
            search: None,
            require_username_and_password: true,
        },
        vault,
        false,
        1000,
    ) else {
        panic!("expected candidates");
    };
    assert!(items.is_empty());
}

#[test]
fn release_enforces_confirmation_single_use_totp_and_epoch_generation_revocation() {
    let db = build_db();
    let vault = open_vault(&db, 2, 10, "v1");
    let mut state = SystemFillState::default();

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::UsernamePassword,
            search: Some("Unrelated".into()),
            require_username_and_password: false,
        },
        vault,
        false,
        10_000,
    ) else {
        panic!("expected candidates");
    };
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].match_level, SystemFillMatchLevel::Manual);
    assert!(items[0].requires_confirmation);
    let token = items[0].entry_token.clone();

    assert_eq!(
        state
            .release_with_confirmation(&token, None, vault, 10_500)
            .map(|(r, _)| r),
        Ok(SystemFillConfirmedRelease::NeedsConfirmation {
            target_label: "com.example.bank".into(),
            entry_title: "Unrelated Other".into(),
            remember_app_id: None,
        })
    );
    let confirmation = state
        .confirm_candidate(&token, false, vault, 10_550)
        .expect("confirm manual candidate");
    let Ok(SystemFillConfirmedRelease::Released(released)) = state
        .release_with_confirmation(&token, Some(&confirmation), vault, 10_600)
        .map(|(r, _)| r)
    else {
        panic!("confirmed release succeeds");
    };
    assert_eq!(
        released.username.as_deref().map(String::as_str),
        Some("other@other.net")
    );
    assert_eq!(
        released.password.as_deref().map(String::as_str),
        Some("synthetic-other-pw")
    );
    assert!(released.totp.is_none());

    assert_eq!(
        state
            .release_with_confirmation(&token, Some(&confirmation), vault, 10_601)
            .map(|(r, _)| r),
        Err(SystemFillReleaseError::InvalidToken)
    );

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::Totp,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        30_000,
    ) else {
        panic!("expected totp candidate");
    };
    assert_eq!(items.len(), 1);
    let Ok(SystemFillConfirmedRelease::Released(totp_release)) = state
        .release_with_confirmation(&items[0].entry_token, None, vault, 31_000)
        .map(|(r, _)| r)
    else {
        panic!("totp released");
    };
    assert!(
        totp_release
            .totp
            .as_deref()
            .is_some_and(|code| code.len() == 6 && code.chars().all(|c| c.is_ascii_digit()))
    );

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::Password,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        40_000,
    ) else {
        panic!("expected candidate");
    };
    let gen_token = items[0].entry_token.clone();
    assert_eq!(
        state
            .release_with_confirmation(&gen_token, None, open_vault(&db, 2, 11, "v1"), 40_100)
            .map(|(r, _)| r),
        Err(SystemFillReleaseError::Expired)
    );

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::Password,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        100_000,
    ) else {
        panic!("expected candidate");
    };
    assert_eq!(
        state
            .release_with_confirmation(&items[0].entry_token, None, vault, 99_999)
            .map(|(r, _)| r),
        Err(SystemFillReleaseError::Expired)
    );

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::Password,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        100_000,
    ) else {
        panic!("expected candidate");
    };
    assert_eq!(
        state
            .release_with_confirmation(&items[0].entry_token, None, vault, 160_000)
            .map(|(r, _)| r),
        Err(SystemFillReleaseError::Expired)
    );
}

#[test]
fn injected_monotonic_clock_expires_offer_even_without_wall_advance() {
    use std::sync::atomic::{AtomicU64, Ordering};

    struct FakeClock(AtomicU64);
    impl crate::Clock for FakeClock {
        fn wall_ms(&self) -> u64 {
            self.0.load(Ordering::SeqCst)
        }
        fn monotonic_ms(&self) -> u64 {
            self.0.load(Ordering::SeqCst)
        }
    }

    let db = build_db();
    let vault = open_vault(&db, 1, 1, "v1");
    let clock = Arc::new(FakeClock(AtomicU64::new(500)));
    let mut state = SystemFillState::with_clock(clock.clone());
    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::Password,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        100_000,
    ) else {
        panic!("expected candidate");
    };
    clock.0.fetch_add(60_000, Ordering::SeqCst);
    assert_eq!(
        state
            .release_with_confirmation(&items[0].entry_token, None, vault, 100_001)
            .map(|(r, _)| r),
        Err(SystemFillReleaseError::Expired)
    );
}

#[test]
fn privileged_android_browsers_json_matches_google_schema_and_excludes_cromite() {
    let parsed: serde_json::Value =
        serde_json::from_str(PRIVILEGED_ANDROID_BROWSERS_JSON).expect("valid JSON");
    let root = parsed.as_object().expect("top-level JSON object");
    assert_eq!(root.len(), 1);
    let apps = root
        .get("apps")
        .and_then(|v| v.as_array())
        .expect("top-level apps array");
    assert!(apps.len() >= 22);

    let mut packages = std::collections::BTreeSet::new();
    for entry in apps {
        let obj = entry.as_object().expect("app object");
        assert_eq!(obj.get("type").and_then(|v| v.as_str()), Some("android"));
        let info = obj
            .get("info")
            .and_then(|v| v.as_object())
            .expect("info object");
        let pkg = info
            .get("package_name")
            .and_then(|v| v.as_str())
            .expect("package_name");
        assert!(packages.insert(pkg), "duplicate package {pkg}");
        let sigs = info
            .get("signatures")
            .and_then(|v| v.as_array())
            .expect("signatures array");
        assert!(!sigs.is_empty(), "empty signatures for {pkg}");
        for sig in sigs {
            let sig_obj = sig.as_object().expect("signature object");
            assert_eq!(
                sig_obj.get("build").and_then(|v| v.as_str()),
                Some("release"),
                "non-release signature retained for {pkg}"
            );
            let fp = sig_obj
                .get("cert_fingerprint_sha256")
                .and_then(|v| v.as_str())
                .expect("cert_fingerprint_sha256");
            assert_eq!(
                fp.len(),
                95,
                "32-byte colon-hex fingerprint length for {pkg}"
            );
            let bytes: Vec<&str> = fp.split(':').collect();
            assert_eq!(bytes.len(), 32);
            assert!(bytes.iter().all(|part| {
                part.len() == 2 && part.bytes().all(|b| matches!(b, b'0'..=b'9' | b'A'..=b'F'))
            }));
        }
    }
    for core_pkg in [
        "com.android.chrome",
        "com.microsoft.emmx",
        "org.mozilla.firefox",
        "com.brave.browser",
        "com.sec.android.app.sbrowser",
        "com.vivaldi.browser",
        "com.opera.browser",
        "com.duckduckgo.mobile.android",
        "app.vanadium.browser",
    ] {
        assert!(
            packages.contains(core_pkg),
            "missing core privileged browser {core_pkg}"
        );
    }
    assert!(TRUSTED_ANDROID_BROWSERS.contains(&"org.cromite.cromite"));
    assert!(!packages.contains("org.cromite.cromite"));
}

#[test]
fn own_package_is_excluded_even_with_search_or_verified_origin() {
    let mut db = build_db();
    {
        let mut root = db.root_mut();
        add_test_entry(
            &mut root,
            "Self App",
            "self@example.com",
            "synthetic-self-pw",
            "androidapp://tech.taicheng.keeva",
            &[],
        );
    }
    let vault = open_vault(&db, 1, 1, "v1");
    let mut state = SystemFillState::default();

    for pkg in ["tech.taicheng.keeva", "  tech.taicheng.keeva  "] {
        for current_vault in [
            vault,
            Vault::Locked {
                epoch: 1,
                library: "v1",
            },
            Vault::Unavailable,
        ] {
            assert!(
                matches!(
                    state.query(
                        &SystemFillQuery {
                            target: SystemFillTarget {
                                app_id: Some(pkg.into()),
                                web_domain: Some("login.example.com".into()),
                                web_scheme: Some("https".into()),
                                web_origin_verified_by_os: true,
                            },
                            field_set: SystemFillFieldSet::UsernamePassword,
                            search: Some("Web".into()),
                            require_username_and_password: false,
                        },
                        current_vault, false,
                        1_000,
                    ),
                    SystemFillQueryResult::Candidates {
                        ref target_label,
                        show_app_search,
                        ref items,
                    } if target_label.is_empty() && !show_app_search && items.is_empty()
                ),
                "own package must be excluded across vault states"
            );
        }
    }
}

#[test]
fn classify_assist_form_uses_platform_neutral_field_hints_and_rejects_multiline_or_non_focusable() {
    let non_focusable_with_origin = vec![SystemAssistNode {
        field_hint: SystemFieldHint {
            focusable_input: false,
            is_password: true,
            autofill_hints: vec!["password".into()],
            ..Default::default()
        },
        web_domain: Some("login.example.com".into()),
        web_scheme: Some("https".into()),
        ..Default::default()
    }];
    assert_eq!(
        classify_assist_form("com.android.chrome", &non_focusable_with_origin),
        None
    );

    let multiline_nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_multiline: true,
                is_email: true,
                autofill_hints: vec!["username".into()],
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("textarea".into()),
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("com.example.app", &multiline_nodes),
        None
    );

    let numeric_only_nodes = vec![SystemAssistNode {
        field_hint: SystemFieldHint {
            focusable_input: true,
            is_numeric: true,
            ..Default::default()
        },
        ..Default::default()
    }];
    assert_eq!(
        classify_assist_form("com.example.app", &numeric_only_nodes),
        None
    );

    let hidden_html_nodes = vec![SystemAssistNode {
        field_hint: SystemFieldHint {
            focusable_input: true,
            is_password: true,
            html_input_type: Some("hidden".into()),
            ..Default::default()
        },
        ..Default::default()
    }];
    assert_eq!(
        classify_assist_form("com.example.app", &hidden_html_nodes),
        None
    );

    let numeric_pin_and_otp_nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: false,
                ..Default::default()
            },
            web_domain: Some("pin.example.com".into()),
            web_scheme: Some("https".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_numeric: true,
                is_password: true,
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_numeric: true,
                autofill_hints: vec!["smsOTPCode".into()],
                ..Default::default()
            },
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("com.android.chrome", &numeric_pin_and_otp_nodes),
        Some(SystemParsedAssistForm {
            app_id: "com.android.chrome".into(),
            web_domain: Some("pin.example.com".into()),
            web_scheme: Some("https".into()),
            username_node: None,
            password_node: Some(1),
            otp_node: Some(2),
            field_set: SystemFillFieldSet::Password,
            kind: CredentialCaptureKind::Login,
            current_password_node: None,
            new_password_node: Some(1),
            confirm_password_node: None,
            save_spec: Some(SystemAssistSaveSpec {
                password_node: 1,
                confirm_password_node: None,
                current_password_node: None,
                username_node: None,
            }),
        })
    );
}

#[test]
fn classify_assist_form_enforces_self_exclusion_field_classification_focus_and_precedence() {
    let basic_nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                autofill_hints: vec!["username".into()],
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                autofill_hints: vec!["password".into()],
                ..Default::default()
            },
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("tech.taicheng.keeva", &basic_nodes),
        None
    );
    assert_eq!(classify_assist_form("  ", &basic_nodes), None);

    let html_nodes = vec![
        SystemAssistNode {
            web_domain: Some("  login.example.com  ".into()),
            web_scheme: Some(" https ".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("email".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("section-main username".into()),
            web_domain: Some("selected.example.com".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("current-password".into()),
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("com.android.chrome", &html_nodes),
        Some(SystemParsedAssistForm {
            app_id: "com.android.chrome".into(),
            web_domain: Some("selected.example.com".into()),
            web_scheme: Some("https".into()),
            username_node: Some(1),
            password_node: Some(2),
            otp_node: None,
            field_set: SystemFillFieldSet::UsernamePassword,
            kind: CredentialCaptureKind::Login,
            current_password_node: None,
            new_password_node: Some(2),
            confirm_password_node: None,
            save_spec: Some(SystemAssistSaveSpec {
                password_node: 2,
                confirm_password_node: None,
                current_password_node: None,
                username_node: Some(1),
            }),
        })
    );

    let focus_nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                autofill_hints: vec!["emailAddress".into()],
                ..Default::default()
            },
            is_focused: false,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_email: true,
                ..Default::default()
            },
            is_focused: true,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                autofill_hints: vec!["username".into()],
                ..Default::default()
            },
            is_focused: true,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_numeric: true,
                is_password: true,
                ..Default::default()
            },
            is_focused: false,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                ..Default::default()
            },
            is_focused: true,
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("com.example.app", &focus_nodes),
        Some(SystemParsedAssistForm {
            app_id: "com.example.app".into(),
            web_domain: None,
            web_scheme: None,
            username_node: Some(1),
            password_node: Some(4),
            otp_node: None,
            field_set: SystemFillFieldSet::UsernamePassword,
            kind: CredentialCaptureKind::Signup,
            current_password_node: None,
            new_password_node: Some(3),
            confirm_password_node: Some(4),
            save_spec: Some(SystemAssistSaveSpec {
                password_node: 3,
                confirm_password_node: Some(4),
                current_password_node: None,
                username_node: Some(1),
            }),
        })
    );

    let otp_and_user = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                autofill_hints: vec!["username".into()],
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                autofill_hints: vec!["2faAppOTPCode".into()],
                ..Default::default()
            },
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("com.example.app", &otp_and_user),
        Some(SystemParsedAssistForm {
            app_id: "com.example.app".into(),
            web_domain: None,
            web_scheme: None,
            username_node: Some(0),
            password_node: None,
            otp_node: Some(1),
            field_set: SystemFillFieldSet::Totp,
            kind: CredentialCaptureKind::Login,
            current_password_node: None,
            new_password_node: None,
            confirm_password_node: None,
            save_spec: None,
        })
    );

    let password_and_otp = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                ..Default::default()
            },
            html_autocomplete: Some("one-time-code".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                ..Default::default()
            },
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("com.example.app", &password_and_otp),
        Some(SystemParsedAssistForm {
            app_id: "com.example.app".into(),
            web_domain: None,
            web_scheme: None,
            username_node: None,
            password_node: Some(1),
            otp_node: Some(0),
            field_set: SystemFillFieldSet::Password,
            kind: CredentialCaptureKind::Login,
            current_password_node: None,
            new_password_node: Some(1),
            confirm_password_node: None,
            save_spec: Some(SystemAssistSaveSpec {
                password_node: 1,
                confirm_password_node: None,
                current_password_node: None,
                username_node: None,
            }),
        })
    );

    let username_only = vec![SystemAssistNode {
        field_hint: SystemFieldHint {
            focusable_input: true,
            is_email: true,
            ..Default::default()
        },
        ..Default::default()
    }];
    assert_eq!(
        classify_assist_form("com.example.app", &username_only),
        Some(SystemParsedAssistForm {
            app_id: "com.example.app".into(),
            web_domain: None,
            web_scheme: None,
            username_node: Some(0),
            password_node: None,
            otp_node: None,
            field_set: SystemFillFieldSet::Username,
            kind: CredentialCaptureKind::Login,
            current_password_node: None,
            new_password_node: None,
            confirm_password_node: None,
            save_spec: None,
        })
    );

    let non_credential = vec![SystemAssistNode {
        field_hint: SystemFieldHint {
            focusable_input: true,
            ..Default::default()
        },
        ..Default::default()
    }];
    assert_eq!(
        classify_assist_form("com.example.app", &non_credential),
        None
    );

    let chrome_ua_and_baidu_nodes = vec![
        SystemAssistNode {
            web_domain: Some("passport.baidu.com".into()),
            web_scheme: Some("https".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                is_hidden: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_name: Some("userName".into()),
                html_id: Some("TANGRAM__PSP_11__userName".into()),
                html_label: Some("手机号/用户名/邮箱".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("off".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("off".into()),
            is_focused: true,
            ..Default::default()
        },
    ];
    assert_eq!(
        classify_assist_form("com.android.chrome", &chrome_ua_and_baidu_nodes),
        Some(SystemParsedAssistForm {
            app_id: "com.android.chrome".into(),
            web_domain: Some("passport.baidu.com".into()),
            web_scheme: Some("https".into()),
            username_node: Some(2),
            password_node: Some(3),
            otp_node: None,
            field_set: SystemFillFieldSet::UsernamePassword,
            kind: CredentialCaptureKind::Login,
            current_password_node: None,
            new_password_node: Some(3),
            confirm_password_node: None,
            save_spec: Some(SystemAssistSaveSpec {
                password_node: 3,
                confirm_password_node: None,
                current_password_node: None,
                username_node: Some(2),
            }),
        })
    );

    let ua_hint_step1 = vec![SystemAssistNode {
        field_hint: SystemFieldHint {
            focusable_input: true,
            html_input_type: Some("text".into()),
            ua_autofill_hints: Some("SINGLE_USERNAME".into()),
            ..Default::default()
        },
        html_tag: Some("input".into()),
        web_domain: Some("login.example.test".into()),
        web_scheme: Some("https".into()),
        is_focused: true,
        ..Default::default()
    }];
    assert_eq!(
        classify_assist_form("com.android.chrome", &ua_hint_step1),
        Some(SystemParsedAssistForm {
            app_id: "com.android.chrome".into(),
            web_domain: Some("login.example.test".into()),
            web_scheme: Some("https".into()),
            username_node: Some(0),
            password_node: None,
            otp_node: None,
            field_set: SystemFillFieldSet::Username,
            kind: CredentialCaptureKind::Login,
            current_password_node: None,
            new_password_node: None,
            confirm_password_node: None,
            save_spec: None,
        })
    );

    let unlabeled_before_password = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_name: Some("search_box".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_name: Some("x9a2".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            is_focused: true,
            ..Default::default()
        },
    ];
    let inferred = classify_assist_form("com.android.chrome", &unlabeled_before_password).unwrap();
    assert_eq!(inferred.username_node, Some(1));
    assert_eq!(inferred.password_node, Some(2));
    assert_eq!(inferred.field_set, SystemFillFieldSet::UsernamePassword);

    let contextual_otp_and_disallowed_before_password = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_label: Some("验证码".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_name: Some("code".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_name: Some("username".into()),
                ..Default::default()
            },
            html_autocomplete: Some("cc-number".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            is_focused: true,
            ..Default::default()
        },
    ];
    let skipped = classify_assist_form(
        "com.android.chrome",
        &contextual_otp_and_disallowed_before_password,
    )
    .unwrap();
    assert_eq!(skipped.username_node, None);
    assert_eq!(skipped.password_node, Some(3));
    assert_eq!(skipped.field_set, SystemFillFieldSet::Password);
}

#[test]
fn classify_assist_form_extracts_hidden_save_username_without_changing_fill_fields() {
    let google_step3_hidden_email = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_email: true,
                is_hidden: true,
                html_input_type: Some("email".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("username".into()),
            web_domain: Some("accounts.google.com".into()),
            web_scheme: Some("https".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("current-password".into()),
            is_focused: true,
            ..Default::default()
        },
    ];
    let parsed_email =
        classify_assist_form("com.android.chrome", &google_step3_hidden_email).unwrap();
    assert_eq!(parsed_email.username_node, None);
    assert_eq!(parsed_email.password_node, Some(1));
    assert_eq!(parsed_email.field_set, SystemFillFieldSet::Password);
    assert_eq!(
        parsed_email.save_spec,
        Some(SystemAssistSaveSpec {
            password_node: 1,
            confirm_password_node: None,
            current_password_node: None,
            username_node: Some(0),
        })
    );

    let hidden_type_username = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("hidden".into()),
                html_name: Some("identifier".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("username".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            is_focused: true,
            ..Default::default()
        },
    ];
    let parsed_hidden = classify_assist_form("com.android.chrome", &hidden_type_username).unwrap();
    assert_eq!(parsed_hidden.username_node, None);
    assert_eq!(parsed_hidden.field_set, SystemFillFieldSet::Password);
    assert_eq!(
        parsed_hidden.save_spec.and_then(|s| s.username_node),
        Some(0)
    );

    let hidden_noise_nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("hidden".into()),
                html_name: Some("csrf_token".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_hidden: true,
                html_input_type: Some("text".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("one-time-code".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_hidden: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("username".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            is_focused: true,
            ..Default::default()
        },
    ];
    let parsed_noise = classify_assist_form("com.android.chrome", &hidden_noise_nodes).unwrap();
    assert_eq!(parsed_noise.save_spec.and_then(|s| s.username_node), None);

    let visible_wins = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_email: true,
                is_hidden: true,
                html_input_type: Some("email".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("username".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_email: true,
                html_input_type: Some("email".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            html_autocomplete: Some("username".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            html_tag: Some("input".into()),
            is_focused: true,
            ..Default::default()
        },
    ];
    let parsed_visible = classify_assist_form("com.android.chrome", &visible_wins).unwrap();
    assert_eq!(parsed_visible.username_node, Some(1));
    assert_eq!(
        parsed_visible.field_set,
        SystemFillFieldSet::UsernamePassword
    );
    assert_eq!(
        parsed_visible.save_spec.and_then(|s| s.username_node),
        Some(1)
    );
}

#[test]
fn parse_calling_origin_and_authoritative_target_label_enforce_origin_and_trust_rules() {
    assert_eq!(
        parse_calling_origin("https://Example.COM:443/"),
        Some(SystemCallingOrigin {
            origin: "https://example.com".into(),
            web_domain: "example.com".into(),
            web_scheme: "https".into(),
        })
    );
    assert_eq!(
        parse_calling_origin(" http://[::1]:8080 "),
        Some(SystemCallingOrigin {
            origin: "http://[::1]:8080".into(),
            web_domain: "[::1]:8080".into(),
            web_scheme: "http".into(),
        })
    );
    for invalid in [
        "",
        "android:apk-key-hash:deadbeef",
        "ftp://example.com",
        "https://user@example.com",
        "https://example.com/login",
        "https://example.com?a=1",
        "https://example.com#frag",
        "https://example.com?",
        "https://example.com#",
        "https://example.com:0",
    ] {
        assert_eq!(
            parse_calling_origin(invalid),
            None,
            "invalid calling origin rejected: {invalid}"
        );
    }

    assert_eq!(
        resolve_target_label(&SystemFillTarget {
            app_id: Some("com.untrusted.app".into()),
            web_domain: Some("bank.example.com".into()),
            web_scheme: Some("https".into()),
            web_origin_verified_by_os: false,
        }),
        "com.untrusted.app"
    );
    assert_eq!(
        resolve_target_label(&SystemFillTarget::from_raw_calling_origin(
            Some("tech.taicheng.keeva"),
            Some("https://login.example.com"),
        )),
        ""
    );
    let db = build_db();
    let vault = open_vault(&db, 1, 1, "v1");
    let mut state = SystemFillState::default();
    let raw_target = SystemFillTarget::from_raw_calling_origin(
        Some("com.untrusted.app"),
        Some("https://LOGIN.example.com:443/"),
    );
    assert_eq!(
        resolve_target_label(&raw_target),
        "https://login.example.com"
    );
    assert!(
        matches!(
            state.query(
                &SystemRawOriginQuery {
                    app_id: Some("com.untrusted.app".into()),
                    raw_verified_origin: Some("https://LOGIN.example.com:443/".into()),
                    field_set: SystemFillFieldSet::UsernamePassword,
                    search: None,
                    require_username_and_password: true,
                }
                .to_system_fill_query(),
                vault, false,
                1_000,
            ),
            SystemFillQueryResult::Candidates {
                ref target_label,
                show_app_search: true,
                ref items,
            } if target_label == "https://login.example.com"
                && items.len() == 2
                && items[0].title == "Web Exact"
                && items[0].match_level == SystemFillMatchLevel::Host
        ),
        "verified calling origin yields normalized label and host candidate"
    );

    assert!(
        matches!(
            state.query(
                &SystemRawOriginQuery {
                    app_id: Some("com.untrusted.app".into()),
                    raw_verified_origin: Some("https://login.example.com/path".into()),
                    field_set: SystemFillFieldSet::UsernamePassword,
                    search: None,
                    require_username_and_password: true,
                }
                .to_system_fill_query(),
                vault, false,
                1_000,
            ),
            SystemFillQueryResult::Candidates {
                ref target_label,
                show_app_search: true,
                ref items,
            } if target_label == "com.untrusted.app" && items.is_empty()
        ),
        "malformed raw calling origin must not promote web matching"
    );
}

#[test]
fn opaque_confirmation_token_enforces_single_use_and_epoch_generation_expiry_revocation() {
    let db = build_db();
    let vault = open_vault(&db, 2, 10, "v1");
    let mut state = SystemFillState::default();

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::UsernamePassword,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        10_000,
    ) else {
        panic!("expected candidate");
    };
    let direct_token = items[0].entry_token.clone();
    assert!(!items[0].requires_confirmation);
    let Ok(SystemFillConfirmedRelease::Released(direct_release)) = state
        .release_with_confirmation(&direct_token, None, vault, 10_050)
        .map(|(r, _)| r)
    else {
        panic!("direct candidate should release without confirmation token");
    };
    assert!(
        direct_release.password.as_deref().map(String::as_str) == Some("synthetic-app-pw"),
        "direct candidate must release expected credential"
    );
    assert!(
        matches!(
            state
                .release_with_confirmation(&direct_token, None, vault, 10_051)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "replayed direct token must be rejected"
    );

    let SystemFillQueryResult::Candidates { items, .. } = state.query(
        &SystemFillQuery {
            target: SystemFillTarget {
                app_id: Some("com.example.bank".into()),
                ..Default::default()
            },
            field_set: SystemFillFieldSet::Password,
            search: None,
            require_username_and_password: false,
        },
        vault,
        false,
        10_060,
    ) else {
        panic!("expected candidate");
    };
    assert!(
        matches!(
            state
                .release_with_confirmation(
                    &items[0].entry_token,
                    Some("unexpected-token"),
                    vault,
                    10_061
                )
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "non-manual offer with unexpected confirmation token must fail closed"
    );

    let manual_query = SystemFillQuery {
        target: SystemFillTarget {
            app_id: Some("com.example.bank".into()),
            ..Default::default()
        },
        field_set: SystemFillFieldSet::UsernamePassword,
        search: Some("Unrelated".into()),
        require_username_and_password: false,
    };
    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 10_100)
    else {
        panic!("expected manual candidate");
    };
    assert!(items[0].requires_confirmation);
    let manual_token = items[0].entry_token.clone();

    assert!(
        matches!(
            state
                .release_with_confirmation(&manual_token, Some("true"), vault, 10_105)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "forged confirmation token cannot bypass confirmation"
    );

    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 10_200)
    else {
        panic!("expected manual candidate");
    };
    let manual_token = items[0].entry_token.clone();
    assert!(
        matches!(
            state.release_with_confirmation(&manual_token, None, vault, 10_205).map(|(r, _)| r),
            Ok(SystemFillConfirmedRelease::NeedsConfirmation {
                ref target_label,
                ref entry_title,
                ..
            }) if target_label == "com.example.bank" && entry_title == "Unrelated Other"
        ),
        "unconfirmed manual release must return NeedsConfirmation summary only"
    );
    assert!(
        matches!(
            state
                .release_with_confirmation(&manual_token, Some(""), vault, 10_208)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "empty confirmation token must fail after NeedsConfirmation"
    );

    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 10_209)
    else {
        panic!("expected manual candidate");
    };
    let manual_token = items[0].entry_token.clone();
    assert!(
        matches!(
            state.release_with_confirmation(&manual_token, None, vault, 10_210).map(|(r, _)| r),
            Ok(SystemFillConfirmedRelease::NeedsConfirmation {
                ref target_label,
                ref entry_title,
                ..
            }) if target_label == "com.example.bank" && entry_title == "Unrelated Other"
        ),
        "unconfirmed manual release must return NeedsConfirmation summary only"
    );
    let confirmation_token = state
        .confirm_candidate(&manual_token, false, vault, 10_215)
        .expect("explicit confirm_candidate mints opaque token");
    assert!(
        !confirmation_token.is_empty() && confirmation_token != manual_token,
        "confirmation token must be non-empty and distinct from entry token"
    );

    let Ok(SystemFillConfirmedRelease::Released(released)) = state
        .release_with_confirmation(&manual_token, Some(&confirmation_token), vault, 10_220)
        .map(|(r, _)| r)
    else {
        panic!("matching opaque confirmation token must release");
    };
    assert!(
        released.password.as_deref().map(String::as_str) == Some("synthetic-other-pw"),
        "confirmed manual offer must release expected credential"
    );
    assert!(
        matches!(
            state
                .release_with_confirmation(&manual_token, Some(&confirmation_token), vault, 10_221)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "replayed confirmation token must be rejected"
    );

    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 10_300)
    else {
        panic!("expected manual candidate");
    };
    let token_a = items[0].entry_token.clone();
    let confirm_a = state
        .confirm_candidate(&token_a, false, vault, 10_310)
        .expect("confirm A");
    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 10_320)
    else {
        panic!("expected manual candidate B");
    };
    let token_b = items[0].entry_token.clone();
    assert!(
        matches!(
            state
                .release_with_confirmation(&token_b, Some(&confirm_a), vault, 10_330)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "cross-offer confirmation token must be rejected"
    );
    assert!(
        matches!(
            state
                .release_with_confirmation(&token_a, Some("wrong-token"), vault, 10_331)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "wrong confirmation token must be rejected"
    );
    assert!(
        matches!(
            state
                .release_with_confirmation(&token_a, Some(&confirm_a), vault, 10_332)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "burned offer must reject subsequent valid confirmation token"
    );

    assert!(
        matches!(
            state.confirm_candidate(
                &token_a,
                false,
                Vault::Locked {
                    epoch: 2,
                    library: "v1"
                },
                10_340
            ),
            Err(SystemFillReleaseError::Locked)
        ),
        "confirm_candidate must reject locked vault"
    );
    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 20_000)
    else {
        panic!("expected candidate");
    };
    let gen_entry = items[0].entry_token.clone();
    let gen_confirm = state
        .confirm_candidate(&gen_entry, false, vault, 20_010)
        .expect("confirm before save");
    assert!(
        matches!(
            state
                .release_with_confirmation(
                    &gen_entry,
                    Some(&gen_confirm),
                    open_vault(&db, 2, 11, "v1"),
                    20_020
                )
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::Expired)
        ),
        "generation bump must revoke confirmation token"
    );

    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 30_000)
    else {
        panic!("expected candidate");
    };
    let epoch_entry = items[0].entry_token.clone();
    let epoch_confirm = state
        .confirm_candidate(&epoch_entry, false, vault, 30_010)
        .expect("confirm before epoch bump");
    assert!(
        matches!(
            state
                .release_with_confirmation(
                    &epoch_entry,
                    Some(&epoch_confirm),
                    open_vault(&db, 3, 10, "v1"),
                    30_020
                )
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::Expired)
        ),
        "epoch bump must revoke confirmation token"
    );

    let SystemFillQueryResult::Candidates { items, .. } =
        state.query(&manual_query, vault, false, 40_000)
    else {
        panic!("expected candidate");
    };
    let lock_entry = items[0].entry_token.clone();
    let lock_confirm = state
        .confirm_candidate(&lock_entry, false, vault, 40_010)
        .expect("confirm before lock");
    assert!(
        matches!(
            state
                .release_with_confirmation(
                    &lock_entry,
                    Some(&lock_confirm),
                    Vault::Locked {
                        epoch: 2,
                        library: "v1"
                    },
                    40_020
                )
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::Locked)
        ),
        "lock must reject release with confirmation token"
    );
    assert!(
        matches!(
            state
                .release_with_confirmation(
                    &lock_entry,
                    Some(&lock_confirm),
                    open_vault(&db, 3, 10, "v1"),
                    40_030
                )
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::InvalidToken)
        ),
        "post-lock re-unlock must not revive confirmation token"
    );

    use std::sync::atomic::{AtomicU64, Ordering};
    struct FakeClock(AtomicU64);
    impl crate::Clock for FakeClock {
        fn wall_ms(&self) -> u64 {
            self.0.load(Ordering::SeqCst)
        }
        fn monotonic_ms(&self) -> u64 {
            self.0.load(Ordering::SeqCst)
        }
    }
    let clock = Arc::new(FakeClock(AtomicU64::new(1_000)));
    let mut timed_state = SystemFillState::with_clock(clock.clone());
    let SystemFillQueryResult::Candidates { items, .. } =
        timed_state.query(&manual_query, vault, false, 50_000)
    else {
        panic!("expected candidate");
    };
    let exp_entry = items[0].entry_token.clone();
    let exp_confirm = timed_state
        .confirm_candidate(&exp_entry, false, vault, 50_010)
        .expect("confirm before timeout");
    clock.0.fetch_add(60_000, Ordering::SeqCst);
    assert!(
        matches!(
            timed_state
                .release_with_confirmation(&exp_entry, Some(&exp_confirm), vault, 50_020)
                .map(|(r, _)| r),
            Err(SystemFillReleaseError::Expired)
        ),
        "60s timeout must revoke issued confirmation token"
    );
}

#[test]
fn query_populates_ready_to_render_display_fields_show_app_search_and_redacts_debug() {
    let mut db = Database::new();
    {
        let mut root = db.root_mut();
        add_test_entry(
            &mut root,
            "Full Entry",
            "full@example.invalid",
            "synthetic-pw-1",
            "androidapp://com.example.full",
            &[],
        );
        add_test_entry(
            &mut root,
            "   ",
            "user-only@example.invalid",
            "synthetic-pw-2",
            "androidapp://com.example.useronly",
            &[],
        );
        add_test_entry(
            &mut root,
            "Title Only",
            "",
            "synthetic-pw-3",
            "androidapp://com.example.titleonly",
            &[],
        );
        add_test_entry(
            &mut root,
            "",
            "",
            "synthetic-pw-4",
            "androidapp://com.example.empty",
            &[],
        );
    }
    let vault = open_vault(&db, 1, 1, "v1");
    let mut state = SystemFillState::default();

    let query_app = |state: &mut SystemFillState, app: Option<&str>| {
        state.query(
            &SystemFillQuery {
                target: SystemFillTarget {
                    app_id: app.map(str::to_owned),
                    ..Default::default()
                },
                field_set: SystemFillFieldSet::UsernamePassword,
                search: None,
                require_username_and_password: false,
            },
            vault,
            false,
            1_000,
        )
    };

    let full_res = query_app(&mut state, Some("com.example.full"));
    let debug_res = format!("{full_res:?}");
    assert!(!debug_res.contains("Full Entry"));
    assert!(!debug_res.contains("full@example.invalid"));
    assert!(!debug_res.contains("com.example.full"));
    let SystemFillQueryResult::Candidates {
        show_app_search,
        items,
        ..
    } = full_res
    else {
        panic!("expected candidates");
    };
    assert!(show_app_search);
    assert_eq!(items[0].title, "Full Entry");
    assert_eq!(items[0].username, "full@example.invalid");
    assert_eq!(items[0].primary_display.as_deref(), Some("Full Entry"));
    assert_eq!(
        items[0].secondary_display.as_deref(),
        Some("full@example.invalid")
    );
    let debug_cand = format!("{:?}", items[0]);
    assert!(!debug_cand.contains("Full Entry"));
    assert!(!debug_cand.contains("full@example.invalid"));
    assert!(!debug_cand.contains(&items[0].entry_token));

    let SystemFillQueryResult::Candidates { items, .. } =
        query_app(&mut state, Some("com.example.useronly"))
    else {
        panic!("expected candidates");
    };
    assert_eq!(
        items[0].primary_display.as_deref(),
        Some("user-only@example.invalid")
    );
    assert_eq!(items[0].secondary_display, None);

    let SystemFillQueryResult::Candidates { items, .. } =
        query_app(&mut state, Some("com.example.titleonly"))
    else {
        panic!("expected candidates");
    };
    assert_eq!(items[0].primary_display.as_deref(), Some("Title Only"));
    assert_eq!(items[0].secondary_display, None);

    let SystemFillQueryResult::Candidates { items, .. } =
        query_app(&mut state, Some("com.example.empty"))
    else {
        panic!("expected candidates");
    };
    assert_eq!(items[0].primary_display, None);
    assert_eq!(items[0].secondary_display, None);

    let SystemFillQueryResult::Candidates {
        target_label,
        show_app_search,
        items,
    } = query_app(&mut state, Some("com.example.unknown"))
    else {
        panic!("expected candidates");
    };
    assert_eq!(target_label, "com.example.unknown");
    assert!(show_app_search);
    assert!(items.is_empty());

    let SystemFillQueryResult::Candidates {
        target_label,
        show_app_search,
        items,
    } = query_app(&mut state, Some("   "))
    else {
        panic!("expected candidates");
    };
    assert!(target_label.is_empty());
    assert!(!show_app_search);
    assert!(items.is_empty());

    let err = SystemFillReleaseError::NeedsConfirmation {
        target_label: "com.secret.target".into(),
        entry_title: "Secret Title".into(),
    };
    let err_debug = format!("{err:?}");
    assert!(!err_debug.contains("com.secret.target"));
    assert!(!err_debug.contains("Secret Title"));
    let confirmed = SystemFillConfirmedRelease::NeedsConfirmation {
        target_label: "com.secret.target".into(),
        entry_title: "Secret Title".into(),
        remember_app_id: Some("com.secret.app".into()),
    };
    let conf_debug = format!("{confirmed:?}");
    assert!(!conf_debug.contains("com.secret.target"));
    assert!(!conf_debug.contains("Secret Title"));
    assert!(!conf_debug.contains("com.secret.app"));
}

#[test]
fn via_browser_packages_are_trusted_for_web_domain_matching() {
    let db = build_db();
    let vault = open_vault(&db, 1, 1, "v1");
    let mut state = SystemFillState::default();

    for pkg in ["mark.via", "mark.via.gp"] {
        let SystemFillQueryResult::Candidates {
            target_label,
            show_app_search,
            items,
        } = state.query(
            &SystemFillQuery {
                target: SystemFillTarget {
                    app_id: Some(pkg.into()),
                    web_domain: Some("login.example.com".into()),
                    web_scheme: Some("https".into()),
                    web_origin_verified_by_os: false,
                },
                field_set: SystemFillFieldSet::UsernamePassword,
                search: None,
                require_username_and_password: false,
            },
            vault,
            false,
            1000,
        )
        else {
            panic!("expected candidates for {pkg}");
        };
        assert_eq!(target_label, "https://login.example.com");
        assert!(show_app_search);
        assert_eq!(items.len(), 2);
        assert_eq!(items[0].title, "Web Exact");
        assert_eq!(items[0].match_level, SystemFillMatchLevel::Host);
    }
}

#[test]
fn classify_assist_form_ignores_form_container_and_prefers_selected_node_origin() {
    let nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: false,
                ..Default::default()
            },
            web_domain: Some("tracker.other.invalid".into()),
            web_scheme: Some("https".into()),
            is_focused: false,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_name: Some("login-form".into()),
                ..Default::default()
            },
            html_tag: Some("form".into()),
            web_domain: Some("pypi.org".into()),
            web_scheme: Some("https".into()),
            is_focused: false,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_name: Some("username".into()),
                autofill_hints: vec!["username".into()],
                ..Default::default()
            },
            html_tag: Some("input".into()),
            web_domain: Some("pypi.org".into()),
            web_scheme: Some("https".into()),
            is_focused: false,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                html_name: Some("password".into()),
                autofill_hints: vec!["current-password".into()],
                ..Default::default()
            },
            html_tag: Some("input".into()),
            web_domain: Some("pypi.org".into()),
            web_scheme: Some("https".into()),
            is_focused: false,
            ..Default::default()
        },
    ];
    let parsed = classify_assist_form("mark.via", &nodes).expect("classified");
    assert_eq!(parsed.username_node, Some(2));
    assert_eq!(parsed.password_node, Some(3));
    assert_eq!(parsed.field_set, SystemFillFieldSet::UsernamePassword);
    assert_eq!(parsed.web_domain.as_deref(), Some("pypi.org"));
    assert_eq!(parsed.web_scheme.as_deref(), Some("https"));
}

#[test]
fn classify_assist_form_classifies_change_password_and_signup_save_specs_without_otp() {
    let three_field_change = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                view_hint: Some("当前密码".into()),
                ..Default::default()
            },
            html_autocomplete: Some("current-password".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                view_hint: Some("新密码".into()),
                ..Default::default()
            },
            html_autocomplete: Some("new-password".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                view_hint: Some("确认新密码".into()),
                ..Default::default()
            },
            html_autocomplete: Some("new-password".into()),
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_numeric: true,
                autofill_hints: vec!["one-time-code".into()],
                ..Default::default()
            },
            ..Default::default()
        },
    ];
    let parsed = classify_assist_form("com.example.bank", &three_field_change).unwrap();
    assert_eq!(parsed.kind, CredentialCaptureKind::ChangePassword);
    assert_eq!(parsed.current_password_node, Some(0));
    assert_eq!(parsed.new_password_node, Some(1));
    assert_eq!(parsed.confirm_password_node, Some(2));
    // Unfocused change-password form targets current password for fill.
    assert_eq!(parsed.password_node, Some(0));
    assert_eq!(parsed.otp_node, Some(3));
    assert_eq!(
        parsed.save_spec,
        Some(SystemAssistSaveSpec {
            password_node: 1,
            confirm_password_node: Some(2),
            current_password_node: Some(0),
            username_node: None,
        })
    );

    // Focused new-password slot becomes fill target while save_spec stays anchored on new password.
    let mut focused_new = three_field_change;
    focused_new[1].is_focused = true;
    let parsed_focused = classify_assist_form("com.example.bank", &focused_new).unwrap();
    assert_eq!(parsed_focused.password_node, Some(1));
    assert_eq!(parsed_focused.save_spec.unwrap().password_node, 1);

    // 2-field CJK hint change-password without html autocomplete.
    let two_field_cjk = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                view_hint: Some("旧密码".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                view_hint: Some("新密码".into()),
                ..Default::default()
            },
            ..Default::default()
        },
    ];
    let parsed_cjk = classify_assist_form("com.example.app", &two_field_cjk).unwrap();
    assert_eq!(parsed_cjk.kind, CredentialCaptureKind::ChangePassword);
    assert_eq!(parsed_cjk.current_password_node, Some(0));
    assert_eq!(parsed_cjk.new_password_node, Some(1));
    assert_eq!(parsed_cjk.password_node, Some(0));
    assert_eq!(
        parsed_cjk.save_spec,
        Some(SystemAssistSaveSpec {
            password_node: 1,
            confirm_password_node: None,
            current_password_node: Some(0),
            username_node: None,
        })
    );

    // 2-field signup with username + new + confirm.
    let signup_nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_email: true,
                autofill_hints: vec!["emailAddress".into()],
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                autofill_hints: vec!["newPassword".into()],
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                view_hint: Some("Confirm password".into()),
                ..Default::default()
            },
            ..Default::default()
        },
    ];
    let parsed_signup = classify_assist_form("com.example.shop", &signup_nodes).unwrap();
    assert_eq!(parsed_signup.kind, CredentialCaptureKind::Signup);
    assert_eq!(parsed_signup.username_node, Some(0));
    assert_eq!(parsed_signup.new_password_node, Some(1));
    assert_eq!(parsed_signup.confirm_password_node, Some(2));
    assert_eq!(parsed_signup.current_password_node, None);
    assert_eq!(
        parsed_signup.save_spec,
        Some(SystemAssistSaveSpec {
            password_node: 1,
            confirm_password_node: Some(2),
            current_password_node: None,
            username_node: Some(0),
        })
    );
}

#[test]
fn classify_assist_form_accepts_email_address_labels_and_rejects_plain_addresses() {
    let pw = || SystemAssistNode {
        field_hint: SystemFieldHint {
            focusable_input: true,
            is_password: true,
            html_input_type: Some("password".into()),
            ..Default::default()
        },
        is_focused: true,
        ..Default::default()
    };

    for user_node in [
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_label: Some("Email Address".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                view_hint: Some("邮箱地址".into()),
                ..Default::default()
            },
            ..Default::default()
        },
    ] {
        let parsed = classify_assist_form("com.example.app", &[user_node, pw()]).unwrap();
        assert_eq!(parsed.username_node, Some(0));
        assert_eq!(parsed.password_node, Some(1));
        assert_eq!(parsed.field_set, SystemFillFieldSet::UsernamePassword);
    }

    for addr_node in [
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                html_label: Some("Street Address".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                view_hint: Some("收货地址".into()),
                ..Default::default()
            },
            ..Default::default()
        },
    ] {
        let parsed = classify_assist_form("com.example.app", &[addr_node, pw()]).unwrap();
        assert_eq!(parsed.username_node, None);
        assert_eq!(parsed.password_node, Some(1));
        assert_eq!(parsed.field_set, SystemFillFieldSet::Password);
    }
}

#[test]
fn classify_assist_form_supports_compat_password_text_hints_and_rejects_negatives() {
    for pw_node in [
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                view_hint: Some("登录密码".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_name: Some("login_password".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                view_id_entry: Some("passwd".into()),
                ..Default::default()
            },
            ..Default::default()
        },
    ] {
        let user_node = SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                view_hint: Some("账号".into()),
                ..Default::default()
            },
            ..Default::default()
        };
        let parsed = classify_assist_form("com.android.browser", &[user_node, pw_node]).unwrap();
        assert_eq!(parsed.username_node, Some(0));
        assert_eq!(parsed.password_node, Some(1));
        assert_eq!(parsed.field_set, SystemFillFieldSet::UsernamePassword);
        assert_eq!(
            parsed.save_spec,
            Some(SystemAssistSaveSpec {
                password_node: 1,
                confirm_password_node: None,
                current_password_node: None,
                username_node: Some(0),
            })
        );
    }

    for neg_node in [
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                view_hint: Some("密码提示".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_name: Some("forgot_password".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                view_hint: Some("一次性密码".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                view_hint: Some("短信密码".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("tel".into()),
                view_hint: Some("登录密码".into()),
                ..Default::default()
            },
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("search".into()),
                view_hint: Some("password".into()),
                ..Default::default()
            },
            ..Default::default()
        },
    ] {
        let parsed = classify_assist_form("com.android.browser", &[neg_node]);
        assert!(
            parsed.is_none_or(|form| form.password_node.is_none()),
            "negative hint or excluded input type must not classify as password"
        );
    }
}

#[test]
fn classify_assist_form_preceding_username_prefers_focused_eligible_input() {
    let nodes = vec![
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                ..Default::default()
            },
            is_focused: true,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                html_input_type: Some("text".into()),
                ..Default::default()
            },
            is_focused: false,
            ..Default::default()
        },
        SystemAssistNode {
            field_hint: SystemFieldHint {
                focusable_input: true,
                is_password: true,
                html_input_type: Some("password".into()),
                ..Default::default()
            },
            is_focused: false,
            ..Default::default()
        },
    ];
    let parsed = classify_assist_form("com.android.browser", &nodes).unwrap();
    assert_eq!(parsed.username_node, Some(0));
    assert_eq!(parsed.password_node, Some(2));
    assert_eq!(parsed.field_set, SystemFillFieldSet::UsernamePassword);
}
