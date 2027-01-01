use keeva_core::{
    SystemAssistNode, SystemFieldHint, SystemFillFieldSet, SystemFillMatchLevel, SystemFillQuery,
    SystemFillTarget, SystemRawOriginQuery,
};

#[derive(serde::Deserialize, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum JsonFieldSet {
    Username,
    Password,
    UsernamePassword,
    Totp,
}

impl From<JsonFieldSet> for SystemFillFieldSet {
    fn from(value: JsonFieldSet) -> Self {
        match value {
            JsonFieldSet::Username => Self::Username,
            JsonFieldSet::Password => Self::Password,
            JsonFieldSet::UsernamePassword => Self::UsernamePassword,
            JsonFieldSet::Totp => Self::Totp,
        }
    }
}

impl From<SystemFillFieldSet> for JsonFieldSet {
    fn from(value: SystemFillFieldSet) -> Self {
        match value {
            SystemFillFieldSet::Username => Self::Username,
            SystemFillFieldSet::Password => Self::Password,
            SystemFillFieldSet::UsernamePassword => Self::UsernamePassword,
            SystemFillFieldSet::Totp => Self::Totp,
        }
    }
}

#[derive(Default, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonFieldHint {
    #[serde(default)]
    pub(crate) is_password: bool,
    #[serde(default)]
    pub(crate) is_email: bool,
    #[serde(default)]
    pub(crate) is_numeric: bool,
    #[serde(default)]
    pub(crate) is_multiline: bool,
    #[serde(default)]
    pub(crate) is_hidden: bool,
    #[serde(default)]
    pub(crate) focusable_input: bool,
    #[serde(default)]
    pub(crate) autofill_hints: Vec<String>,
    #[serde(default)]
    pub(crate) html_input_type: Option<String>,
    #[serde(default)]
    pub(crate) view_hint: Option<String>,
    #[serde(default)]
    pub(crate) view_id_entry: Option<String>,
    #[serde(default)]
    pub(crate) html_name: Option<String>,
    #[serde(default)]
    pub(crate) html_id: Option<String>,
    #[serde(default)]
    pub(crate) html_label: Option<String>,
    #[serde(default)]
    pub(crate) ua_autofill_hints: Option<String>,
}

impl From<JsonFieldHint> for SystemFieldHint {
    fn from(hint: JsonFieldHint) -> Self {
        Self {
            is_password: hint.is_password,
            is_email: hint.is_email,
            is_numeric: hint.is_numeric,
            is_multiline: hint.is_multiline,
            is_hidden: hint.is_hidden,
            focusable_input: hint.focusable_input,
            autofill_hints: hint.autofill_hints,
            html_input_type: hint.html_input_type,
            view_hint: hint.view_hint,
            view_id_entry: hint.view_id_entry,
            html_name: hint.html_name,
            html_id: hint.html_id,
            html_label: hint.html_label,
            ua_autofill_hints: hint.ua_autofill_hints,
        }
    }
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonAssistNode {
    #[serde(default)]
    pub(crate) field_hint: JsonFieldHint,
    #[serde(default)]
    pub(crate) html_tag: Option<String>,
    #[serde(default)]
    pub(crate) html_autocomplete: Option<String>,
    #[serde(default)]
    pub(crate) web_domain: Option<String>,
    #[serde(default)]
    pub(crate) web_scheme: Option<String>,
    #[serde(default)]
    pub(crate) is_focused: bool,
}

impl From<JsonAssistNode> for SystemAssistNode {
    fn from(node: JsonAssistNode) -> Self {
        Self {
            field_hint: node.field_hint.into(),
            html_tag: node.html_tag,
            html_autocomplete: node.html_autocomplete,
            web_domain: node.web_domain,
            web_scheme: node.web_scheme,
            is_focused: node.is_focused,
        }
    }
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonClassifyAssistRequest {
    pub(crate) package_name: String,
    #[serde(default)]
    pub(crate) nodes: Vec<JsonAssistNode>,
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonAssistSaveSpec {
    pub(crate) password_node: usize,
    pub(crate) confirm_password_node: Option<usize>,
    pub(crate) current_password_node: Option<usize>,
    pub(crate) username_node: Option<usize>,
}

impl From<keeva_core::SystemAssistSaveSpec> for JsonAssistSaveSpec {
    fn from(spec: keeva_core::SystemAssistSaveSpec) -> Self {
        Self {
            password_node: spec.password_node,
            confirm_password_node: spec.confirm_password_node,
            current_password_node: spec.current_password_node,
            username_node: spec.username_node,
        }
    }
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonClassifiedAssist {
    pub(crate) app_id: String,
    pub(crate) web_domain: Option<String>,
    pub(crate) web_scheme: Option<String>,
    pub(crate) username_node: Option<usize>,
    pub(crate) password_node: Option<usize>,
    pub(crate) otp_node: Option<usize>,
    pub(crate) field_set: JsonFieldSet,
    pub(crate) kind: &'static str,
    pub(crate) current_password_node: Option<usize>,
    pub(crate) new_password_node: Option<usize>,
    pub(crate) confirm_password_node: Option<usize>,
    pub(crate) save_spec: Option<JsonAssistSaveSpec>,
}

#[derive(serde::Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub(crate) enum JsonClassifyAssistResponse {
    Classified(Box<JsonClassifiedAssist>),
    None,
    InvalidRequest,
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonQueryRequest {
    #[serde(default)]
    app_id: Option<String>,
    #[serde(default, alias = "rawCallingOrigin")]
    raw_verified_origin: Option<String>,
    #[serde(default)]
    web_domain: Option<String>,
    #[serde(default)]
    web_scheme: Option<String>,
    field_set: JsonFieldSet,
    #[serde(default)]
    search: Option<String>,
    #[serde(default)]
    require_username_and_password: bool,
}

impl JsonQueryRequest {
    pub(crate) fn into_core_query(self) -> SystemFillQuery {
        if self.raw_verified_origin.is_some() {
            return SystemRawOriginQuery {
                app_id: self.app_id,
                raw_verified_origin: self.raw_verified_origin,
                field_set: self.field_set.into(),
                search: self.search,
                require_username_and_password: self.require_username_and_password,
            }
            .to_system_fill_query();
        }
        SystemFillQuery {
            target: SystemFillTarget {
                app_id: self.app_id,
                web_domain: self.web_domain,
                web_scheme: self.web_scheme,
                web_origin_verified_by_os: false,
            },
            field_set: self.field_set.into(),
            search: self.search,
            require_username_and_password: self.require_username_and_password,
        }
    }
}

#[derive(Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum JsonMatchLevel {
    App,
    Host,
    Site,
    Manual,
}

impl From<SystemFillMatchLevel> for JsonMatchLevel {
    fn from(value: SystemFillMatchLevel) -> Self {
        match value {
            SystemFillMatchLevel::App => Self::App,
            SystemFillMatchLevel::Host => Self::Host,
            SystemFillMatchLevel::Site => Self::Site,
            SystemFillMatchLevel::Manual => Self::Manual,
        }
    }
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonCandidateItem {
    pub(crate) entry_token: String,
    pub(crate) title: String,
    pub(crate) username: String,
    pub(crate) primary_display: Option<String>,
    pub(crate) secondary_display: Option<String>,
    pub(crate) has_totp: bool,
    pub(crate) match_level: JsonMatchLevel,
    pub(crate) requires_confirmation: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub(crate) remember_app_id: Option<String>,
}

impl std::fmt::Debug for JsonCandidateItem {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("JsonCandidateItem")
            .field("has_title", &(!self.title.is_empty()))
            .field("has_username", &(!self.username.is_empty()))
            .field("has_primary_display", &self.primary_display.is_some())
            .field("has_secondary_display", &self.secondary_display.is_some())
            .field("has_totp", &self.has_totp)
            .field("match_level", &self.match_level)
            .field("requires_confirmation", &self.requires_confirmation)
            .field("has_remember_app", &self.remember_app_id.is_some())
            .finish_non_exhaustive()
    }
}

#[derive(serde::Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub(crate) enum JsonQueryResponse {
    #[serde(rename_all = "camelCase")]
    Locked {
        has_target_vault: bool,
    },
    #[serde(rename_all = "camelCase")]
    Candidates {
        target_label: String,
        show_app_search: bool,
        items: Vec<JsonCandidateItem>,
    },
    InvalidRequest,
}

impl std::fmt::Debug for JsonQueryResponse {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Locked { has_target_vault } => f
                .debug_struct("Locked")
                .field("has_target_vault", has_target_vault)
                .finish(),
            Self::Candidates {
                target_label,
                show_app_search,
                items,
            } => f
                .debug_struct("Candidates")
                .field("has_target_label", &(!target_label.is_empty()))
                .field("show_app_search", show_app_search)
                .field("item_count", &items.len())
                .finish_non_exhaustive(),
            Self::InvalidRequest => f.write_str("InvalidRequest"),
        }
    }
}

#[derive(serde::Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub(crate) enum JsonConfirmResponse {
    #[serde(rename_all = "camelCase")]
    Confirmed {
        confirmation_token: String,
    },
    #[serde(rename_all = "camelCase")]
    NeedsConfirmation {
        target_label: String,
        entry_title: String,
    },
    Locked,
    InvalidToken,
    Expired,
    Unavailable,
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonStageAutofillUsernameRequest {
    pub(crate) app_id: String,
    #[serde(default)]
    pub(crate) web_domain: Option<String>,
    #[serde(default)]
    pub(crate) web_scheme: Option<String>,
    pub(crate) username: keeva_core::Zeroizing<String>,
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonCaptureAutofillSaveRequest {
    pub(crate) app_id: String,
    #[serde(default)]
    pub(crate) web_domain: Option<String>,
    #[serde(default)]
    pub(crate) web_scheme: Option<String>,
    #[serde(default)]
    pub(crate) kind: Option<String>,
    #[serde(default)]
    pub(crate) username: String,
    pub(crate) password: keeva_core::Zeroizing<String>,
    #[serde(default)]
    pub(crate) current_password: Option<keeva_core::Zeroizing<String>>,
    #[serde(default)]
    pub(crate) confirm_password: Option<keeva_core::Zeroizing<String>>,
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct JsonCaptureCredManSaveRequest {
    pub(crate) app_id: String,
    #[serde(default)]
    pub(crate) raw_verified_origin: Option<String>,
    #[serde(default)]
    pub(crate) username: String,
    pub(crate) password: keeva_core::Zeroizing<String>,
}

#[derive(serde::Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub(crate) enum JsonCredentialCaptureResponse {
    #[serde(rename_all = "camelCase")]
    Pending {
        save_id: String,
        locked: bool,
    },
    Noop,
    Invalid,
}

#[derive(serde::Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub(crate) enum JsonCredentialBeginCreateResponse {
    Locked,
    Ready,
    #[serde(rename_all = "camelCase")]
    Blocked {
        reason: &'static str,
    },
}

#[derive(serde::Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub(crate) enum JsonReleaseResponse<'a> {
    #[serde(rename_all = "camelCase")]
    Released {
        username: Option<&'a str>,
        password: Option<&'a str>,
        totp: Option<&'a str>,
    },
    #[serde(rename_all = "camelCase")]
    NeedsConfirmation {
        target_label: String,
        entry_title: String,
        #[serde(skip_serializing_if = "Option::is_none")]
        remember_app_id: Option<String>,
    },
    Locked,
    InvalidToken,
    Expired,
    Unavailable,
}
