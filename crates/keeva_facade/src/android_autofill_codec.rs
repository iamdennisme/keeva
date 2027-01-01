//! Host-testable JSON codec and thin JNI conversion helpers for Android system autofill.
//! All matching, origin parsing, token lifecycle, and QR probing live in `keeva_core`.

use keeva_core::{
    CapturedCredential, Core, CredentialCaptureKind, CredentialSaveError, CredentialSource,
    SystemAssistNode, SystemCredentialBeginCreateStatus, SystemCredentialCaptureResult,
    SystemFillConfirmedRelease, SystemFillQueryResult, SystemFillRelease, SystemFillReleaseError,
    Zeroizing, classify_assist_form, probe_luma_qr_presence,
};

use crate::android_autofill_json::*;
#[cfg(target_os = "android")]
use crate::api::session::core;

#[cfg(test)]
pub(crate) fn privileged_browser_allowlist_json() -> &'static str {
    keeva_core::PRIVILEGED_ANDROID_BROWSERS_JSON
}

pub(crate) fn classify_assist_json(query_json: &str) -> String {
    let Ok(parsed) = serde_json::from_str::<JsonClassifyAssistRequest>(query_json) else {
        return serde_json::to_string(&JsonClassifyAssistResponse::InvalidRequest)
            .unwrap_or_else(|_| String::from(r#"{"status":"invalidRequest"}"#));
    };
    let nodes: Vec<SystemAssistNode> = parsed.nodes.into_iter().map(Into::into).collect();
    let response = match classify_assist_form(&parsed.package_name, &nodes) {
        Some(form) => JsonClassifyAssistResponse::Classified(Box::new(JsonClassifiedAssist {
            app_id: form.app_id,
            web_domain: form.web_domain,
            web_scheme: form.web_scheme,
            username_node: form.username_node,
            password_node: form.password_node,
            otp_node: form.otp_node,
            field_set: form.field_set.into(),
            kind: form.kind.as_str(),
            current_password_node: form.current_password_node,
            new_password_node: form.new_password_node,
            confirm_password_node: form.confirm_password_node,
            save_spec: form.save_spec.map(Into::into),
        })),
        None => JsonClassifyAssistResponse::None,
    };
    serde_json::to_string(&response)
        .unwrap_or_else(|_| String::from(r#"{"status":"invalidRequest"}"#))
}

pub(crate) fn system_autofill_query_json_with(
    core_ref: &Core,
    query_json: &str,
    now_ms: u64,
) -> String {
    let Ok(parsed) = serde_json::from_str::<JsonQueryRequest>(query_json) else {
        return serde_json::to_string(&JsonQueryResponse::InvalidRequest)
            .unwrap_or_else(|_| String::from(r#"{"status":"invalidRequest"}"#));
    };
    let query = parsed.into_core_query();
    let response = match core_ref.system_autofill_query(&query, now_ms) {
        SystemFillQueryResult::Locked { has_target_vault } => {
            JsonQueryResponse::Locked { has_target_vault }
        }
        SystemFillQueryResult::Candidates {
            target_label,
            show_app_search,
            items,
        } => JsonQueryResponse::Candidates {
            target_label,
            show_app_search,
            items: items
                .into_iter()
                .map(|item| JsonCandidateItem {
                    entry_token: item.entry_token,
                    title: item.title,
                    username: item.username,
                    primary_display: item.primary_display,
                    secondary_display: item.secondary_display,
                    has_totp: item.has_totp,
                    match_level: item.match_level.into(),
                    requires_confirmation: item.requires_confirmation,
                    remember_app_id: item.remember_app_id,
                })
                .collect(),
        },
    };
    serde_json::to_string(&response)
        .unwrap_or_else(|_| String::from(r#"{"status":"invalidRequest"}"#))
}

fn serialize_release_error(error: SystemFillReleaseError) -> serde_json::Result<String> {
    match error {
        SystemFillReleaseError::NeedsConfirmation {
            target_label,
            entry_title,
        } => serde_json::to_string(&JsonReleaseResponse::NeedsConfirmation {
            target_label,
            entry_title,
            remember_app_id: None,
        }),
        SystemFillReleaseError::Locked => serde_json::to_string(&JsonReleaseResponse::Locked),
        SystemFillReleaseError::InvalidToken => {
            serde_json::to_string(&JsonReleaseResponse::InvalidToken)
        }
        SystemFillReleaseError::Expired => serde_json::to_string(&JsonReleaseResponse::Expired),
        SystemFillReleaseError::Unavailable => {
            serde_json::to_string(&JsonReleaseResponse::Unavailable)
        }
    }
}

fn serialize_released(released: &SystemFillRelease) -> serde_json::Result<String> {
    serde_json::to_string(&JsonReleaseResponse::Released {
        username: released.username.as_deref().map(String::as_str),
        password: released.password.as_deref().map(String::as_str),
        totp: released.totp.as_deref().map(String::as_str),
    })
}

pub(crate) fn system_autofill_confirm_json_with(
    core_ref: &Core,
    entry_token: &str,
    remember_app: bool,
    now_ms: u64,
) -> Zeroizing<String> {
    let payload =
        match core_ref.system_autofill_confirm_candidate(entry_token, remember_app, now_ms) {
            Ok(confirmation_token) => {
                serde_json::to_string(&JsonConfirmResponse::Confirmed { confirmation_token })
            }
            Err(SystemFillReleaseError::NeedsConfirmation {
                target_label,
                entry_title,
            }) => serde_json::to_string(&JsonConfirmResponse::NeedsConfirmation {
                target_label,
                entry_title,
            }),
            Err(SystemFillReleaseError::Locked) => {
                serde_json::to_string(&JsonConfirmResponse::Locked)
            }
            Err(SystemFillReleaseError::InvalidToken) => {
                serde_json::to_string(&JsonConfirmResponse::InvalidToken)
            }
            Err(SystemFillReleaseError::Expired) => {
                serde_json::to_string(&JsonConfirmResponse::Expired)
            }
            Err(SystemFillReleaseError::Unavailable) => {
                serde_json::to_string(&JsonConfirmResponse::Unavailable)
            }
        }
        .unwrap_or_else(|_| String::from(r#"{"status":"unavailable"}"#));
    Zeroizing::new(payload)
}

pub(crate) fn system_autofill_release_json_with(
    core_ref: &Core,
    entry_token: &str,
    confirmation_token: Option<&str>,
    now_ms: u64,
) -> (Zeroizing<String>, keeva_core::Reply) {
    let (result, reply) =
        core_ref.system_autofill_release_with_confirmation(entry_token, confirmation_token, now_ms);
    let payload = match result {
        Ok(SystemFillConfirmedRelease::Released(released)) => serialize_released(&released),
        Ok(SystemFillConfirmedRelease::NeedsConfirmation {
            target_label,
            entry_title,
            remember_app_id,
        }) => serde_json::to_string(&JsonReleaseResponse::NeedsConfirmation {
            target_label,
            entry_title,
            remember_app_id,
        }),
        Err(error) => serialize_release_error(error),
    }
    .unwrap_or_else(|_| String::from(r#"{"status":"unavailable"}"#));
    (Zeroizing::new(payload), reply)
}

pub(crate) fn probe_luma_qr_presence_i32(
    luma: &[u8],
    width: i32,
    height: i32,
    row_stride: i32,
) -> bool {
    let (Ok(width), Ok(height), Ok(row_stride)) = (
        u32::try_from(width),
        u32::try_from(height),
        usize::try_from(row_stride),
    ) else {
        return false;
    };
    probe_luma_qr_presence(luma, width, height, row_stride)
}

#[cfg(target_os = "android")]
pub(crate) fn system_autofill_query_json(query_json: &str, now_ms: u64) -> String {
    system_autofill_query_json_with(core(), query_json, now_ms)
}

#[cfg(target_os = "android")]
pub(crate) fn system_autofill_confirm_json(
    entry_token: &str,
    remember_app: bool,
    now_ms: u64,
) -> Zeroizing<String> {
    system_autofill_confirm_json_with(core(), entry_token, remember_app, now_ms)
}

#[cfg(target_os = "android")]
pub(crate) fn system_autofill_release_json(
    entry_token: &str,
    confirmation_token: Option<&str>,
    now_ms: u64,
) -> Zeroizing<String> {
    let (json, reply) =
        system_autofill_release_json_with(core(), entry_token, confirmation_token, now_ms);
    if !reply.effects.is_empty() || !reply.events.is_empty() {
        crate::api::ui::dispatch_reply_events(reply);
    }
    json
}

#[cfg(target_os = "android")]
pub(crate) fn system_autofill_clear_internal() {
    core().system_autofill_clear();
}

fn parse_capture_kind(raw: Option<&str>) -> CredentialCaptureKind {
    match raw {
        Some("signup") => CredentialCaptureKind::Signup,
        Some("changePassword") => CredentialCaptureKind::ChangePassword,
        _ => CredentialCaptureKind::Login,
    }
}

fn credential_block_wire(err: CredentialSaveError) -> &'static str {
    match err {
        CredentialSaveError::OfflineCache => "offlineCache",
        CredentialSaveError::ReadOnly => "readOnly",
        CredentialSaveError::DraftActive => "draftActive",
        CredentialSaveError::SaveBlocked => "saveBlocked",
        CredentialSaveError::Busy => "busy",
        _ => "unavailable",
    }
}

fn encode_capture_result(result: SystemCredentialCaptureResult) -> String {
    let response = match result {
        SystemCredentialCaptureResult::Pending { save_id, locked } => {
            JsonCredentialCaptureResponse::Pending { save_id, locked }
        }
        SystemCredentialCaptureResult::Noop => JsonCredentialCaptureResponse::Noop,
        SystemCredentialCaptureResult::Invalid => JsonCredentialCaptureResponse::Invalid,
    };
    serde_json::to_string(&response).unwrap_or_else(|_| String::from(r#"{"status":"invalid"}"#))
}

pub(crate) fn system_credential_stage_autofill_username_with(
    core_ref: &Core,
    payload_json: &str,
    now_ms: u64,
) {
    let Ok(parsed) = serde_json::from_str::<JsonStageAutofillUsernameRequest>(payload_json) else {
        return;
    };
    core_ref.system_credential_stage_autofill_username(
        parsed.app_id,
        parsed.web_domain,
        parsed.web_scheme,
        parsed.username.to_string(),
        now_ms,
    );
}

pub(crate) fn system_credential_capture_autofill_json_with(
    core_ref: &Core,
    payload_json: &str,
    now_ms: u64,
) -> String {
    let Ok(parsed) = serde_json::from_str::<JsonCaptureAutofillSaveRequest>(payload_json) else {
        return String::from(r#"{"status":"invalid"}"#);
    };
    let captured = CapturedCredential {
        source: CredentialSource::AndroidAutofill {
            app_id: parsed.app_id,
            web_domain: parsed.web_domain,
            web_scheme: parsed.web_scheme,
        },
        kind: parse_capture_kind(parsed.kind.as_deref()),
        username: parsed.username,
        password: parsed.password,
        current_password: parsed.current_password,
        confirm_password: parsed.confirm_password,
    };
    encode_capture_result(core_ref.system_credential_capture(captured, now_ms))
}

pub(crate) fn system_credential_capture_credman_json_with(
    core_ref: &Core,
    payload_json: &str,
    now_ms: u64,
) -> String {
    let Ok(parsed) = serde_json::from_str::<JsonCaptureCredManSaveRequest>(payload_json) else {
        return String::from(r#"{"status":"invalid"}"#);
    };
    let captured = CapturedCredential {
        source: CredentialSource::AndroidCredMan {
            app_id: parsed.app_id,
            raw_verified_origin: parsed.raw_verified_origin,
        },
        kind: CredentialCaptureKind::Login,
        username: parsed.username,
        password: parsed.password,
        current_password: None,
        confirm_password: None,
    };
    encode_capture_result(core_ref.system_credential_capture(captured, now_ms))
}

pub(crate) fn system_credential_begin_create_status_json_with(core_ref: &Core) -> String {
    let response = match core_ref.system_credential_begin_create_status() {
        SystemCredentialBeginCreateStatus::Locked => JsonCredentialBeginCreateResponse::Locked,
        SystemCredentialBeginCreateStatus::Ready => JsonCredentialBeginCreateResponse::Ready,
        SystemCredentialBeginCreateStatus::Blocked(err) => {
            JsonCredentialBeginCreateResponse::Blocked {
                reason: credential_block_wire(err),
            }
        }
    };
    serde_json::to_string(&response)
        .unwrap_or_else(|_| String::from(r#"{"status":"blocked","reason":"unavailable"}"#))
}

#[cfg(target_os = "android")]
pub(crate) fn system_credential_stage_autofill_username(payload_json: &str, now_ms: u64) {
    system_credential_stage_autofill_username_with(core(), payload_json, now_ms);
}

#[cfg(target_os = "android")]
pub(crate) fn system_credential_capture_autofill_json(payload_json: &str, now_ms: u64) -> String {
    system_credential_capture_autofill_json_with(core(), payload_json, now_ms)
}

#[cfg(target_os = "android")]
pub(crate) fn system_credential_capture_credman_json(payload_json: &str, now_ms: u64) -> String {
    system_credential_capture_credman_json_with(core(), payload_json, now_ms)
}

#[cfg(target_os = "android")]
pub(crate) fn system_credential_begin_create_status_json() -> String {
    system_credential_begin_create_status_json_with(core())
}

pub(crate) fn system_credential_take_completed_json_with(core_ref: &Core, save_id: &str) -> String {
    match core_ref.system_credential_take_completed(save_id) {
        Some(updated) => format!(r#"{{"status":"completed","updated":{updated}}}"#),
        None => String::from(r#"{"status":"pending"}"#),
    }
}

#[cfg(target_os = "android")]
pub(crate) fn system_credential_take_completed_json(save_id: &str) -> String {
    system_credential_take_completed_json_with(core(), save_id)
}

#[cfg(target_os = "android")]
pub(crate) fn system_credential_clear_internal() {
    core().system_credential_clear();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn system_autofill_query_json_rejects_malformed_input() {
        let test_core = Core::new();
        let reply = system_autofill_query_json_with(&test_core, "{not-valid-json", 1_000);
        let value: serde_json::Value = serde_json::from_str(&reply).unwrap();
        assert_eq!(value["status"], "invalidRequest");
    }

    #[test]
    fn system_autofill_query_json_accepts_raw_verified_origin_without_codec_parsing() {
        let test_core = Core::new();
        let query = r#"{
            "appId": "com.android.chrome",
            "rawVerifiedOrigin": "https://login.example.invalid",
            "fieldSet": "usernamePassword",
            "requireUsernameAndPassword": true
        }"#;
        let reply = system_autofill_query_json_with(&test_core, query, 1_000);
        let value: serde_json::Value = serde_json::from_str(&reply).unwrap();
        assert_eq!(value["status"], "locked");
        assert_eq!(value["hasTargetVault"], false);

        let parsed: JsonQueryRequest = serde_json::from_str(query).unwrap();
        let core_query = parsed.into_core_query();
        assert!(core_query.target.web_origin_verified_by_os);
        assert_eq!(
            core_query.target.web_domain.as_deref(),
            Some("login.example.invalid")
        );
        assert_eq!(core_query.target.web_scheme.as_deref(), Some("https"));

        let untrusted_json = r#"{
            "appId": "com.example.untrusted",
            "webDomain": "evil.invalid",
            "webScheme": "https",
            "webOriginVerifiedByOs": true,
            "fieldSet": "usernamePassword"
        }"#;
        let untrusted_core = serde_json::from_str::<JsonQueryRequest>(untrusted_json)
            .unwrap()
            .into_core_query();
        assert!(!untrusted_core.target.web_origin_verified_by_os);
    }

    #[test]
    fn system_autofill_confirm_and_release_json_report_locked_when_core_locked() {
        let test_core = Core::new();
        let confirm =
            system_autofill_confirm_json_with(&test_core, "synthetic-token", false, 1_000);
        let confirm_val: serde_json::Value = serde_json::from_str(confirm.as_str()).unwrap();
        assert_eq!(confirm_val["status"], "locked");

        let (reply, _) =
            system_autofill_release_json_with(&test_core, "synthetic-token", None, 1_000);
        let value: serde_json::Value = serde_json::from_str(reply.as_str()).unwrap();
        assert_eq!(value["status"], "locked");

        let (with_token, _) = system_autofill_release_json_with(
            &test_core,
            "synthetic-token",
            Some("synthetic-confirm-token"),
            1_000,
        );
        let with_token_val: serde_json::Value = serde_json::from_str(with_token.as_str()).unwrap();
        assert_eq!(with_token_val["status"], "locked");
    }

    #[test]
    fn classify_assist_json_uses_platform_neutral_field_hints_and_rejects_legacy_bitmasks() {
        let bad: serde_json::Value =
            serde_json::from_str(&classify_assist_json("{invalid")).unwrap();
        assert_eq!(bad["status"], "invalidRequest");

        let own: serde_json::Value = serde_json::from_str(&classify_assist_json(
            r#"{"packageName":"tech.taicheng.keeva","nodes":[{"fieldHint":{"focusableInput":true,"isPassword":true,"autofillHints":["password"]}}]}"#,
        ))
        .unwrap();
        assert_eq!(own["status"], "none");

        let legacy_bitmask_only: serde_json::Value = serde_json::from_str(&classify_assist_json(
            r#"{"packageName":"com.android.chrome","nodes":[{"autofillType":1,"inputType":129,"autofillHints":["password"]}]}"#,
        ))
        .unwrap();
        assert_eq!(legacy_bitmask_only["status"], "none");

        let classified: serde_json::Value = serde_json::from_str(&classify_assist_json(
            r#"{
                "packageName": "com.android.chrome",
                "nodes": [
                    {
                        "fieldHint": {
                            "focusableInput": true,
                            "isEmail": true,
                            "autofillHints": ["username"],
                            "htmlInputType": "email"
                        },
                        "webDomain": "example.invalid",
                        "webScheme": "https",
                        "isFocused": false
                    },
                    {
                        "fieldHint": {
                            "focusableInput": true,
                            "isPassword": true,
                            "isNumeric": false,
                            "isMultiline": false,
                            "autofillHints": ["password"],
                            "htmlInputType": "password"
                        },
                        "htmlTag": "input",
                        "htmlAutocomplete": "current-password",
                        "isFocused": true
                    }
                ]
            }"#,
        ))
        .unwrap();
        assert_eq!(classified["status"], "classified");
        assert_eq!(classified["appId"], "com.android.chrome");
        assert_eq!(classified["webDomain"], "example.invalid");
        assert_eq!(classified["webScheme"], "https");
        assert_eq!(classified["usernameNode"], 0);
        assert_eq!(classified["passwordNode"], 1);
        assert_eq!(classified["fieldSet"], "usernamePassword");
        assert_eq!(classified["kind"], "login");
        assert_eq!(classified["newPasswordNode"], 1);
        assert_eq!(classified["saveSpec"]["passwordNode"], 1);
        assert_eq!(classified["saveSpec"]["usernameNode"], 0);
        assert!(classified["saveSpec"]["currentPasswordNode"].is_null());
        assert!(classified["saveSpec"]["confirmPasswordNode"].is_null());
    }

    #[test]
    fn json_query_response_and_candidate_item_serialize_display_fields_and_redact_debug() {
        let response = JsonQueryResponse::Candidates {
            target_label: "https://login.example.invalid".into(),
            show_app_search: true,
            items: vec![JsonCandidateItem {
                entry_token: "synthetic-token-sentinel".into(),
                title: "Synthetic Title Sentinel".into(),
                username: "synthetic-user-sentinel".into(),
                primary_display: Some("Synthetic Primary Sentinel".into()),
                secondary_display: Some("Synthetic Secondary Sentinel".into()),
                has_totp: true,
                match_level: JsonMatchLevel::Host,
                requires_confirmation: false,
                remember_app_id: None,
            }],
        };
        let encoded: serde_json::Value =
            serde_json::from_str(&serde_json::to_string(&response).unwrap()).unwrap();
        assert_eq!(encoded["status"], "candidates");
        assert_eq!(encoded["showAppSearch"], true);
        assert_eq!(
            encoded["items"][0]["primaryDisplay"],
            "Synthetic Primary Sentinel"
        );
        assert_eq!(
            encoded["items"][0]["secondaryDisplay"],
            "Synthetic Secondary Sentinel"
        );

        for rendered in [format!("{response:?}"), format!("{response:#?}")] {
            for secret in [
                "synthetic-token-sentinel",
                "Synthetic Title Sentinel",
                "synthetic-user-sentinel",
                "Synthetic Primary Sentinel",
                "Synthetic Secondary Sentinel",
                "login.example.invalid",
            ] {
                assert!(!rendered.contains(secret));
            }
        }
    }

    #[test]
    fn allowlist_and_luma_probe_delegate_safely_on_host() {
        let allowlist: serde_json::Value =
            serde_json::from_str(privileged_browser_allowlist_json()).unwrap();
        assert!(allowlist["apps"].is_array());
        assert!(!probe_luma_qr_presence_i32(&[0u8; 16], -1, 4, 4));
        assert!(!probe_luma_qr_presence_i32(&[0u8; 16], 4, -1, 4));
        assert!(!probe_luma_qr_presence_i32(&[0u8; 16], 4, 4, -1));
        assert!(!probe_luma_qr_presence_i32(&[0xffu8; 16], 4, 4, 4));
    }

    #[test]
    fn system_credential_save_json_codecs_handle_capture_and_status() {
        let test_core = Core::new();
        let status: serde_json::Value =
            serde_json::from_str(&system_credential_begin_create_status_json_with(&test_core))
                .unwrap();
        assert_eq!(status["status"], "locked");

        let bad = system_credential_capture_autofill_json_with(&test_core, "{bad", 1_000);
        assert_eq!(
            serde_json::from_str::<serde_json::Value>(&bad).unwrap()["status"],
            "invalid"
        );

        let mismatch = system_credential_capture_autofill_json_with(
            &test_core,
            r#"{"appId":"com.example.bank","kind":"changePassword","password":"new","confirmPassword":"other"}"#,
            1_000,
        );
        assert_eq!(
            serde_json::from_str::<serde_json::Value>(&mismatch).unwrap()["status"],
            "noop"
        );

        let pending = system_credential_capture_autofill_json_with(
            &test_core,
            r#"{"appId":"com.example.bank","kind":"changePassword","password":"new-pw","confirmPassword":"new-pw","currentPassword":"old-pw"}"#,
            1_000,
        );
        let pending_val: serde_json::Value = serde_json::from_str(&pending).unwrap();
        assert_eq!(pending_val["status"], "pending");
        assert_eq!(pending_val["locked"], true);
        assert!(!pending_val["saveId"].as_str().unwrap().is_empty());

        let credman = system_credential_capture_credman_json_with(
            &test_core,
            r#"{"appId":"com.android.chrome","rawVerifiedOrigin":"https://example.invalid","username":"alice","password":"pw"}"#,
            1_000,
        );
        let credman_val: serde_json::Value = serde_json::from_str(&credman).unwrap();
        assert_eq!(credman_val["status"], "pending");
        assert_eq!(credman_val["locked"], true);

        let completed: serde_json::Value = serde_json::from_str(
            &system_credential_take_completed_json_with(&test_core, "missing"),
        )
        .unwrap();
        assert_eq!(completed["status"], "pending");

        system_credential_stage_autofill_username_with(
            &test_core,
            r#"{"appId":"com.android.chrome","webDomain":"id.example.invalid","webScheme":"https","username":"alice@example.invalid"}"#,
            2_000,
        );
        let staged_cap = system_credential_capture_autofill_json_with(
            &test_core,
            r#"{"appId":"com.android.chrome","webDomain":"accounts.example.invalid","webScheme":"https","username":"","password":"synthetic-password"}"#,
            2_500,
        );
        let staged_val: serde_json::Value = serde_json::from_str(&staged_cap).unwrap();
        assert_eq!(staged_val["status"], "pending");
        let save_id = staged_val["saveId"].as_str().unwrap();

        let db = keepass::Database::new();
        let mut bytes = Vec::new();
        db.save(
            &mut bytes,
            keepass::DatabaseKey::new().with_password("synthetic-vault-pw"),
        )
        .unwrap();
        test_core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        let read_file = |reply: keeva_core::Reply| {
            let token = reply
                .effects
                .into_iter()
                .find_map(|e| match e {
                    keeva_core::Effect::ReadFile { token, .. } => Some(token),
                    _ => None,
                })
                .unwrap();
            test_core.report(
                keeva_core::Outcome::FileRead {
                    token,
                    result: Ok(keeva_core::FileRead {
                        bytes: Zeroizing::new(bytes.clone()),
                        identity: Some(keeva_core::FileIdentity {
                            scope: "test".into(),
                            value: "codec-fixture".into(),
                        }),
                        writable: Some(true),
                    }),
                },
                2_600,
            )
        };
        let opened = test_core.submit_access_at(keeva_core::AccessIntent::OpenFile, 2_600);
        let pick_token = opened
            .effects
            .into_iter()
            .find_map(|e| match e {
                keeva_core::Effect::PickOpenFile { token, .. } => Some(token),
                _ => None,
            })
            .unwrap();
        let picked = test_core.report(
            keeva_core::Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(keeva_core::FileSelection {
                    reference: "codec-ref".into(),
                    display_name: Some("codec.kdbx".into()),
                    directory: None,
                    writable: Some(true),
                })),
            },
            2_600,
        );
        read_file(picked);
        let vault_id = test_core.access_view().target.unwrap().id;
        read_file(test_core.submit_access_at(
            keeva_core::AccessIntent::UnlockWithPassword {
                id: vault_id,
                secret: Zeroizing::new("synthetic-vault-pw".into()),
            },
            2_600,
        ));

        let view = test_core
            .system_credential_save_view(save_id, 2_700)
            .expect("staged capture view should be visible after unlock");
        assert_eq!(view.prefill_username, "alice@example.invalid");
    }
}
