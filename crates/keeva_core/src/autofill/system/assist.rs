use super::allowlist::{is_own_android_package, sanitize_package_name};
use super::{
    CredentialCaptureKind, SystemAssistNode, SystemAssistSaveSpec, SystemFillFieldSet,
    SystemParsedAssistForm,
};
use crate::autofill::form_classifier::{
    WebCaptureKind, WebFormFieldInput, has_disallowed_autocomplete, inspect_web_capture_form,
    is_current_password_hint, is_login_field_name, is_non_text_html_input, is_otp_field_hint,
    is_password_field_hint, is_preceding_username_hints_eligible, pick_hidden_capture_username,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum AssistNodeKind {
    Username,
    Password,
    Otp,
}

fn combined_field_hints(node: &SystemAssistNode) -> String {
    let hint = &node.field_hint;
    let mut parts = Vec::with_capacity(5);
    for raw in [
        hint.html_name.as_deref(),
        hint.html_id.as_deref(),
        hint.html_label.as_deref(),
        hint.view_hint.as_deref(),
        hint.view_id_entry.as_deref(),
    ]
    .into_iter()
    .flatten()
    {
        let trimmed = raw.trim();
        if !trimmed.is_empty() {
            parts.push(trimmed);
        }
    }
    parts.join(" ")
}

fn classify_ua_autofill_hints(raw: Option<&str>) -> Option<AssistNodeKind> {
    let raw = raw?.trim();
    if raw.is_empty() {
        return None;
    }
    for token in raw.split(|c: char| c.is_whitespace() || matches!(c, ',' | ';')) {
        let upper = token.trim().to_ascii_uppercase();
        if upper.is_empty() {
            continue;
        }
        if matches!(
            upper.as_str(),
            "ONE_TIME_CODE" | "OTP" | "SMS_OTP" | "EMAIL_OTP"
        ) {
            return Some(AssistNodeKind::Otp);
        }
        if matches!(
            upper.as_str(),
            "PASSWORD" | "ACCOUNT_CREATION_PASSWORD" | "CONFIRMATION_PASSWORD" | "NEW_PASSWORD"
        ) {
            return Some(AssistNodeKind::Password);
        }
        if matches!(
            upper.as_str(),
            "USERNAME"
                | "SINGLE_USERNAME"
                | "SINGLE_USERNAME_FORGOT_PASSWORD"
                | "USERNAME_AND_EMAIL_ADDRESS"
                | "EMAIL_ADDRESS"
        ) {
            return Some(AssistNodeKind::Username);
        }
    }
    None
}

fn classify_assist_node(node: &SystemAssistNode) -> Option<AssistNodeKind> {
    let hint = &node.field_hint;
    if !hint.focusable_input || hint.is_multiline || (hint.is_hidden && !node.is_focused) {
        return None;
    }
    if node.html_tag.as_deref().is_some_and(|tag| {
        let trimmed = tag.trim();
        trimmed.eq_ignore_ascii_case("textarea") || trimmed.eq_ignore_ascii_case("form")
    }) {
        return None;
    }

    let html_input_type = hint
        .html_input_type
        .as_deref()
        .map(|s| s.trim().to_ascii_lowercase());
    if html_input_type
        .as_deref()
        .is_some_and(is_non_text_html_input)
    {
        return None;
    }

    let hints: Vec<String> = hint
        .autofill_hints
        .iter()
        .map(|h| h.trim().to_ascii_lowercase())
        .collect();
    let autocomplete = node
        .html_autocomplete
        .as_deref()
        .map(|s| s.trim().to_ascii_lowercase())
        .unwrap_or_default();
    let autocomplete_tokens: Vec<&str> = autocomplete.split_whitespace().collect();
    if has_disallowed_autocomplete(&autocomplete) {
        return None;
    }

    if hints
        .iter()
        .any(|h| matches!(h.as_str(), "smsotpcode" | "2faappotpcode" | "one-time-code"))
        || autocomplete_tokens.contains(&"one-time-code")
    {
        return Some(AssistNodeKind::Otp);
    }

    if hints.iter().any(|h| {
        matches!(
            h.as_str(),
            "password" | "current-password" | "newpassword" | "new-password"
        )
    }) || autocomplete_tokens
        .iter()
        .any(|t| matches!(*t, "current-password" | "new-password"))
        || html_input_type.as_deref() == Some("password")
        || hint.is_password
    {
        return Some(AssistNodeKind::Password);
    }

    if hints.iter().any(|h| {
        matches!(
            h.as_str(),
            "username" | "newusername" | "emailaddress" | "email"
        )
    }) || autocomplete_tokens
        .iter()
        .any(|t| matches!(*t, "username" | "email"))
        || html_input_type.as_deref() == Some("email")
        || hint.is_email
    {
        return Some(AssistNodeKind::Username);
    }

    if let Some(ua_kind) = classify_ua_autofill_hints(hint.ua_autofill_hints.as_deref()) {
        return Some(ua_kind);
    }

    let text_hints = combined_field_hints(node);
    if !text_hints.is_empty() {
        if is_otp_field_hint(&text_hints) {
            return Some(AssistNodeKind::Otp);
        }
        if !matches!(
            html_input_type.as_deref(),
            Some("search" | "tel" | "url" | "email")
        ) && is_password_field_hint(&text_hints)
        {
            return Some(AssistNodeKind::Password);
        }
        if !hint.is_numeric && is_login_field_name(&text_hints) {
            return Some(AssistNodeKind::Username);
        }
    }

    None
}

fn is_preceding_username_candidate(node: &SystemAssistNode) -> bool {
    let hint = &node.field_hint;
    if !hint.focusable_input
        || hint.is_multiline
        || hint.is_password
        || hint.is_numeric
        || (hint.is_hidden && !node.is_focused)
    {
        return false;
    }
    if node.html_tag.as_deref().is_some_and(|tag| {
        let trimmed = tag.trim();
        trimmed.eq_ignore_ascii_case("textarea") || trimmed.eq_ignore_ascii_case("form")
    }) {
        return false;
    }
    let html_input_type = hint
        .html_input_type
        .as_deref()
        .map(|s| s.trim().to_ascii_lowercase());
    if html_input_type
        .as_deref()
        .is_some_and(is_non_text_html_input)
        || matches!(
            html_input_type.as_deref(),
            Some("password" | "search" | "number")
        )
    {
        return false;
    }
    let autocomplete = node
        .html_autocomplete
        .as_deref()
        .map(|s| s.trim().to_ascii_lowercase())
        .unwrap_or_default();
    let text_hints = combined_field_hints(node);
    !is_password_field_hint(&text_hints)
        && is_preceding_username_hints_eligible(&autocomplete, &text_hints)
}

fn select_assist_slot(slot: &mut Option<(usize, bool)>, index: usize, is_focused: bool) {
    if slot.is_none_or(|(_, prev_focused)| is_focused && !prev_focused) {
        *slot = Some((index, is_focused));
    }
}

fn trimmed_non_empty(value: Option<&str>) -> Option<String> {
    value
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

fn resolve_origin_for_selection(
    nodes: &[SystemAssistNode],
    focused_indices: &[usize],
    selected_indices: &[usize],
) -> (Option<String>, Option<String>) {
    let mut fallback_domain: Option<String> = None;
    let mut fallback_scheme: Option<String> = None;
    for node in nodes {
        if fallback_domain.is_none() {
            fallback_domain = trimmed_non_empty(node.web_domain.as_deref());
        }
        if fallback_scheme.is_none() {
            fallback_scheme = trimmed_non_empty(node.web_scheme.as_deref());
        }
    }
    for indices in [focused_indices, selected_indices] {
        for &idx in indices {
            if let Some(node) = nodes.get(idx) {
                let domain = trimmed_non_empty(node.web_domain.as_deref());
                if domain.is_some() {
                    let scheme = trimmed_non_empty(node.web_scheme.as_deref()).or(fallback_scheme);
                    return (domain, scheme);
                }
            }
        }
    }
    (fallback_domain, fallback_scheme)
}

fn has_ua_hint_token(raw: Option<&str>, target: &str) -> bool {
    let Some(raw) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return false;
    };
    raw.split(|c: char| c.is_whitespace() || matches!(c, ',' | ';'))
        .any(|token| token.trim().eq_ignore_ascii_case(target))
}

fn synthetic_password_autocomplete_and_hints(node: &SystemAssistNode) -> (String, String) {
    let mut autocomplete_parts: Vec<&str> = node
        .html_autocomplete
        .as_deref()
        .map(|s| s.split_whitespace().collect())
        .unwrap_or_default();
    let has_new_hint =
        node.field_hint.autofill_hints.iter().any(|h| {
            let lower = h.trim().to_ascii_lowercase();
            matches!(lower.as_str(), "newpassword" | "new-password")
        }) || has_ua_hint_token(node.field_hint.ua_autofill_hints.as_deref(), "NEW_PASSWORD")
            || has_ua_hint_token(
                node.field_hint.ua_autofill_hints.as_deref(),
                "ACCOUNT_CREATION_PASSWORD",
            );
    let has_curr_hint = node
        .field_hint
        .autofill_hints
        .iter()
        .any(|h| h.trim().eq_ignore_ascii_case("current-password"));
    if has_curr_hint
        && !autocomplete_parts
            .iter()
            .any(|t| t.eq_ignore_ascii_case("current-password"))
    {
        autocomplete_parts.push("current-password");
    }
    if has_new_hint
        && !autocomplete_parts
            .iter()
            .any(|t| t.eq_ignore_ascii_case("new-password"))
    {
        autocomplete_parts.push("new-password");
    }

    let mut hints = combined_field_hints(node);
    if has_ua_hint_token(
        node.field_hint.ua_autofill_hints.as_deref(),
        "CONFIRMATION_PASSWORD",
    ) {
        if !hints.is_empty() {
            hints.push(' ');
        }
        hints.push_str("confirm");
    }

    let mut autocomplete = autocomplete_parts.join(" ");
    if !has_curr_hint && !has_new_hint {
        let probe = WebFormFieldInput {
            field_type: "password",
            autocomplete: &autocomplete,
            hints: &hints,
            input_mode: "",
            pattern: "",
            max_length: -1,
        };
        if is_current_password_hint(&probe) {
            if !autocomplete.is_empty() {
                autocomplete.push(' ');
            }
            autocomplete.push_str("current-password");
        }
    }
    (autocomplete, hints)
}

fn pick_hidden_save_username_node(nodes: &[SystemAssistNode]) -> Option<usize> {
    let mut mapped_indices: Vec<usize> = Vec::new();
    let mut owned_meta: Vec<(&'static str, String, String)> = Vec::new();

    for (index, node) in nodes.iter().enumerate() {
        let hint = &node.field_hint;
        let html_input_type = hint
            .html_input_type
            .as_deref()
            .map(|s| s.trim().to_ascii_lowercase());
        if !hint.focusable_input || hint.is_multiline || hint.is_password || hint.is_numeric {
            continue;
        }
        if !(hint.is_hidden || html_input_type.as_deref() == Some("hidden")) {
            continue;
        }
        if node.html_tag.as_deref().is_some_and(|tag| {
            let trimmed = tag.trim();
            trimmed.eq_ignore_ascii_case("textarea") || trimmed.eq_ignore_ascii_case("form")
        }) {
            continue;
        }
        if html_input_type
            .as_deref()
            .is_some_and(|t| t == "password" || (is_non_text_html_input(t) && t != "hidden"))
        {
            continue;
        }
        let lower_hints: Vec<String> = hint
            .autofill_hints
            .iter()
            .map(|h| h.trim().to_ascii_lowercase())
            .collect();
        if lower_hints.iter().any(|h| {
            matches!(
                h.as_str(),
                "password"
                    | "current-password"
                    | "newpassword"
                    | "new-password"
                    | "smsotpcode"
                    | "2faappotpcode"
                    | "one-time-code"
            )
        }) {
            continue;
        }
        if matches!(
            classify_ua_autofill_hints(hint.ua_autofill_hints.as_deref()),
            Some(AssistNodeKind::Password | AssistNodeKind::Otp)
        ) {
            continue;
        }

        let field_type = if hint.is_email || html_input_type.as_deref() == Some("email") {
            "email"
        } else if html_input_type.as_deref() == Some("hidden") {
            "hidden"
        } else if html_input_type.as_deref() == Some("tel") {
            "tel"
        } else {
            "text"
        };

        let mut autocomplete_parts: Vec<&str> = node
            .html_autocomplete
            .as_deref()
            .map(|s| s.split_whitespace().collect())
            .unwrap_or_default();
        let has_username_hint = lower_hints
            .iter()
            .any(|h| matches!(h.as_str(), "username" | "newusername"))
            || [
                "USERNAME",
                "SINGLE_USERNAME",
                "SINGLE_USERNAME_FORGOT_PASSWORD",
                "USERNAME_AND_EMAIL_ADDRESS",
            ]
            .iter()
            .any(|tok| has_ua_hint_token(hint.ua_autofill_hints.as_deref(), tok));
        if has_username_hint
            && !autocomplete_parts
                .iter()
                .any(|t| t.eq_ignore_ascii_case("username"))
        {
            autocomplete_parts.push("username");
        }
        let has_email_hint = lower_hints
            .iter()
            .any(|h| matches!(h.as_str(), "emailaddress" | "email"))
            || has_ua_hint_token(hint.ua_autofill_hints.as_deref(), "EMAIL_ADDRESS");
        if has_email_hint
            && !autocomplete_parts
                .iter()
                .any(|t| t.eq_ignore_ascii_case("email"))
        {
            autocomplete_parts.push("email");
        }

        let text_hints = combined_field_hints(node);
        if is_password_field_hint(&text_hints) {
            continue;
        }

        mapped_indices.push(index);
        owned_meta.push((field_type, autocomplete_parts.join(" "), text_hints));
    }

    if owned_meta.is_empty() {
        return None;
    }
    let inputs: Vec<WebFormFieldInput<'_>> = owned_meta
        .iter()
        .map(|(field_type, autocomplete, hints)| WebFormFieldInput {
            field_type,
            autocomplete: autocomplete.as_str(),
            hints: hints.as_str(),
            input_mode: "",
            pattern: "",
            max_length: -1,
        })
        .collect();
    pick_hidden_capture_username(&inputs).and_then(|local| mapped_indices.get(local).copied())
}

/// Classify platform-neutral assist node snapshots in Rust:
/// enforces self-exclusion (`OWN_ANDROID_PACKAGE`), hint/HTML/flag/UA precedence,
/// password-anchor username fallback, focus precedence per field kind,
/// unified multi-slot capture classification (`form_classifier::inspect_web_capture_form`),
/// and field-set precedence.
pub fn classify_assist_form(
    package_name: &str,
    nodes: &[SystemAssistNode],
) -> Option<SystemParsedAssistForm> {
    if is_own_android_package(Some(package_name)) {
        return None;
    }
    let app_id = sanitize_package_name(Some(package_name))?;
    let mut username: Option<(usize, bool)> = None;
    let mut password: Option<(usize, bool)> = None;
    let mut otp: Option<(usize, bool)> = None;
    let mut classified_kinds: Vec<(usize, AssistNodeKind)> = Vec::new();

    for (index, node) in nodes.iter().enumerate() {
        match classify_assist_node(node) {
            Some(AssistNodeKind::Otp) => select_assist_slot(&mut otp, index, node.is_focused),
            Some(AssistNodeKind::Password) => {
                select_assist_slot(&mut password, index, node.is_focused);
                classified_kinds.push((index, AssistNodeKind::Password));
            }
            Some(AssistNodeKind::Username) => {
                select_assist_slot(&mut username, index, node.is_focused);
                classified_kinds.push((index, AssistNodeKind::Username));
            }
            None => {}
        }
    }

    if username.is_none()
        && let Some((pass_idx, _)) = password
    {
        let inferred = (0..pass_idx)
            .rev()
            .find(|&idx| nodes[idx].is_focused && is_preceding_username_candidate(&nodes[idx]))
            .or_else(|| {
                (0..pass_idx)
                    .rev()
                    .find(|&idx| is_preceding_username_candidate(&nodes[idx]))
            });
        if let Some(inferred_idx) = inferred {
            username = Some((inferred_idx, nodes[inferred_idx].is_focused));
            let pos = classified_kinds
                .iter()
                .position(|&(i, _)| i > inferred_idx)
                .unwrap_or(classified_kinds.len());
            classified_kinds.insert(pos, (inferred_idx, AssistNodeKind::Username));
        }
    }

    let mapped_to_node: Vec<usize> = classified_kinds.iter().map(|&(i, _)| i).collect();
    let owned_meta: Vec<(&'static str, String, String)> = classified_kinds
        .iter()
        .map(|&(node_idx, kind)| {
            let node = &nodes[node_idx];
            match kind {
                AssistNodeKind::Password => {
                    let (autocomplete, hints) = synthetic_password_autocomplete_and_hints(node);
                    ("password", autocomplete, hints)
                }
                AssistNodeKind::Username => {
                    let field_type = if node.field_hint.is_email
                        || node
                            .field_hint
                            .html_input_type
                            .as_deref()
                            .is_some_and(|t| t.trim().eq_ignore_ascii_case("email"))
                    {
                        "email"
                    } else {
                        "text"
                    };
                    let autocomplete = node.html_autocomplete.clone().unwrap_or_default();
                    let hints = combined_field_hints(node);
                    (field_type, autocomplete, hints)
                }
                AssistNodeKind::Otp => unreachable!("OTP nodes are excluded from capture inputs"),
            }
        })
        .collect();
    let capture_inputs: Vec<WebFormFieldInput<'_>> = owned_meta
        .iter()
        .map(|(field_type, autocomplete, hints)| WebFormFieldInput {
            field_type,
            autocomplete: autocomplete.as_str(),
            hints: hints.as_str(),
            input_mode: "",
            pattern: "",
            max_length: -1,
        })
        .collect();
    let capture = inspect_web_capture_form(&capture_inputs, "");
    let map_idx = |local: Option<usize>| local.and_then(|i| mapped_to_node.get(i).copied());

    let (kind, current_password_node, new_password_node, confirm_password_node) = match capture.kind
    {
        WebCaptureKind::ChangePassword => (
            CredentialCaptureKind::ChangePassword,
            map_idx(capture.current_password),
            map_idx(capture.new_password),
            map_idx(capture.confirm_password),
        ),
        WebCaptureKind::Signup => (
            CredentialCaptureKind::Signup,
            None,
            map_idx(capture.new_password),
            map_idx(capture.confirm_password),
        ),
        WebCaptureKind::Login | WebCaptureKind::None => (
            CredentialCaptureKind::Login,
            None,
            if capture.kind == WebCaptureKind::Login {
                map_idx(capture.new_password)
            } else {
                None
            },
            None,
        ),
    };

    let username_node = username.map(|(i, _)| i);
    let any_password_focused = password.is_some_and(|(_, focused)| focused);
    let password_node = if any_password_focused {
        password.map(|(i, _)| i)
    } else {
        match kind {
            CredentialCaptureKind::ChangePassword => current_password_node
                .or(new_password_node)
                .or_else(|| password.map(|(i, _)| i)),
            CredentialCaptureKind::Signup => new_password_node.or_else(|| password.map(|(i, _)| i)),
            CredentialCaptureKind::Login => password.map(|(i, _)| i),
        }
    };
    let otp_node = otp.map(|(i, _)| i);
    let field_set = match (username_node, password_node, otp_node) {
        (Some(_), Some(_), _) => SystemFillFieldSet::UsernamePassword,
        (None, Some(_), _) => SystemFillFieldSet::Password,
        (_, None, Some(_)) => SystemFillFieldSet::Totp,
        (Some(_), None, None) => SystemFillFieldSet::Username,
        (None, None, None) => return None,
    };

    let save_username_node = username_node.or_else(|| pick_hidden_save_username_node(nodes));
    let save_spec = match capture.kind {
        WebCaptureKind::ChangePassword | WebCaptureKind::Signup => {
            new_password_node.map(|pw| SystemAssistSaveSpec {
                password_node: pw,
                confirm_password_node,
                current_password_node,
                username_node: save_username_node,
            })
        }
        WebCaptureKind::Login => {
            new_password_node
                .or(password_node)
                .map(|pw| SystemAssistSaveSpec {
                    password_node: pw,
                    confirm_password_node: None,
                    current_password_node: None,
                    username_node: save_username_node,
                })
        }
        WebCaptureKind::None => None,
    };

    let mut focused_origin_nodes = Vec::with_capacity(3);
    let mut selected_origin_nodes = Vec::with_capacity(3);
    let selected_pw_pair = password_node.map(|idx| (idx, nodes[idx].is_focused));
    for (idx, focused) in [selected_pw_pair, username, otp].into_iter().flatten() {
        if !selected_origin_nodes.contains(&idx) {
            selected_origin_nodes.push(idx);
        }
        if focused && !focused_origin_nodes.contains(&idx) {
            focused_origin_nodes.push(idx);
        }
    }
    let (web_domain, web_scheme) =
        resolve_origin_for_selection(nodes, &focused_origin_nodes, &selected_origin_nodes);

    Some(SystemParsedAssistForm {
        app_id,
        web_domain,
        web_scheme,
        username_node,
        password_node,
        otp_node,
        field_set,
        kind,
        current_password_node,
        new_password_node,
        confirm_password_node,
        save_spec,
    })
}
