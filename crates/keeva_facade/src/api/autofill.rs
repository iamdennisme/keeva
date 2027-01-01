//! Autofill settings, pairing decisions, and local transport events.

use super::session::core;
use super::ui::{dispatch_reply_events, dispatch_reply_wait_events, publish_domain};
use super::workspace_save::DraftSaveIssueView;
use crate::runtime::HostRuntime;
use crate::runtime::browser_host::{
    BrowserHostErrorKind, BrowserHostRegistrationSnapshot, BrowserHostRegistrationStatus,
};
use crate::runtime::ui_hub::UiDomain;

pub enum AutofillIssueView {
    SecureStoreUnavailable,
    IdentityUnreadable,
    Connection,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BrowserHostRegistrationStatusView {
    Registered,
    NotRegistered,
    Conflict,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BrowserHostErrorView {
    HelperMissing,
    PermissionDenied,
    Io,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BrowserHostRegistrationView {
    pub status: BrowserHostRegistrationStatusView,
    pub conflict_path: Option<String>,
    pub error: Option<BrowserHostErrorView>,
}

impl From<BrowserHostRegistrationSnapshot> for BrowserHostRegistrationView {
    fn from(snapshot: BrowserHostRegistrationSnapshot) -> Self {
        Self {
            status: match snapshot.status {
                BrowserHostRegistrationStatus::Registered => {
                    BrowserHostRegistrationStatusView::Registered
                }
                BrowserHostRegistrationStatus::NotRegistered => {
                    BrowserHostRegistrationStatusView::NotRegistered
                }
                BrowserHostRegistrationStatus::Conflict => {
                    BrowserHostRegistrationStatusView::Conflict
                }
                BrowserHostRegistrationStatus::Failed => BrowserHostRegistrationStatusView::Failed,
            },
            conflict_path: snapshot.conflict_path,
            error: snapshot.error.map(|err| match err {
                BrowserHostErrorKind::HelperMissing => BrowserHostErrorView::HelperMissing,
                BrowserHostErrorKind::PermissionDenied => BrowserHostErrorView::PermissionDenied,
                BrowserHostErrorKind::Io => BrowserHostErrorView::Io,
            }),
        }
    }
}

pub struct AutofillPairingView {
    pub id: String,
}

pub struct AutofillView {
    pub enabled: bool,
    pub listening: bool,
    pub busy: bool,
    pub issue: Option<AutofillIssueView>,
    pub pairing: Option<AutofillPairingView>,
    pub client_ids: Vec<String>,
    pub browser_host: Option<BrowserHostRegistrationView>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn autofill_view() -> AutofillView {
    let view = core().autofill_view();
    let browser_host = HostRuntime::global()
        .and_then(|rt| rt.browser_host().view())
        .map(Into::into);
    AutofillView {
        enabled: view.enabled,
        listening: view.listening,
        busy: view.busy,
        issue: view.issue.map(Into::into),
        pairing: view.pairing.map(|prompt| AutofillPairingView {
            id: prompt.pairing_id,
        }),
        client_ids: view.client_ids,
        browser_host,
    }
}

pub fn autofill_set_enabled(enabled: bool) {
    dispatch_reply_wait_events(core().autofill_set_enabled(enabled));
}

pub fn autofill_register_browser_host() {
    if let Some(rt) = HostRuntime::global()
        && rt.browser_host().register_manual()
    {
        publish_domain(UiDomain::Autofill);
    }
}

pub fn autofill_unregister_browser_host() {
    if let Some(rt) = HostRuntime::global()
        && rt.browser_host().unregister_manual()
    {
        publish_domain(UiDomain::Autofill);
    }
}

pub fn autofill_reset_identity() {
    dispatch_reply_wait_events(core().autofill_reset_identity());
}

pub fn autofill_decide_pairing(id: String, approved: bool) {
    dispatch_reply_events(core().autofill_decide_pairing(&id, approved));
}

pub fn autofill_revoke_client(id: String) {
    dispatch_reply_wait_events(core().autofill_revoke_client(&id));
}

#[derive(Clone, Copy)]
pub enum WebTotpMatchLevelView {
    Host,
    Site,
    Manual,
}

#[derive(Clone, Copy)]
pub enum WebTotpBindErrorView {
    Unsupported,
    Unavailable,
    Busy,
    Denied,
    Cancelled,
    Timeout,
    ReadOnly,
    DraftActive,
    SaveBlocked,
    InvalidUpload,
    TooLarge,
    UnsupportedFormat,
    InvalidImage,
    NoQrFound,
    NotOtpAuth,
    UnsupportedHotp,
    MultipleQrCodes,
    InvalidConfig,
    SaveFailed,
    ReadbackUncertain,
}

pub struct WebTotpBindEntryView {
    pub entry_id: String,
    pub group_id: String,
    pub title: String,
    pub username: String,
    pub match_level: WebTotpMatchLevelView,
    pub requires_overwrite_confirm: bool,
    pub requires_cross_site_confirm: bool,
}

pub enum WebTotpBindPhaseView {
    PendingConfirm,
    Saving,
    ReadbackUncertain,
    Completed {
        entry_id: String,
        group_id: String,
        filled: Option<bool>,
    },
    Failed {
        error: WebTotpBindErrorView,
    },
}

/// Safe projection of one web TOTP bind. The otpauth secret never crosses.
pub struct WebTotpBindView {
    pub bind_id: String,
    pub request_id: String,
    pub session: String,
    pub page_url: String,
    pub top_origin: String,
    pub frame_origin: String,
    pub cross_site_iframe: bool,
    pub issuer: Option<String>,
    pub account: String,
    pub digits: u8,
    pub period: u32,
    pub current_code: Option<String>,
    pub valid_until_ms: Option<i64>,
    pub prefill_title: String,
    pub prefill_username: String,
    pub prefill_url: String,
    pub entries: Vec<WebTotpBindEntryView>,
    pub phase: WebTotpBindPhaseView,
    pub can_save: bool,
}

pub enum WebTotpBindTargetInput {
    Existing {
        entry_id: String,
    },
    NewLogin {
        title: String,
        username: String,
        url: String,
    },
}

pub struct WebTotpBindConfirmInput {
    pub bind_id: String,
    pub target: WebTotpBindTargetInput,
    pub overwrite_confirmed: bool,
    pub cross_site_confirmed: bool,
}

#[flutter_rust_bridge::frb(sync)]
pub fn autofill_web_totp_bind_view()
-> Result<Option<WebTotpBindView>, super::session::OpenErrorView> {
    Ok(core().web_totp_bind_view_now()?.map(Into::into))
}

#[flutter_rust_bridge::frb(sync)]
pub fn autofill_can_save_web_totp_bind(input: WebTotpBindConfirmInput) -> bool {
    core().can_save_web_totp_bind(input.into())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WebTotpBindOutcomeView {
    Saved,
    Failed { issue: DraftSaveIssueView },
    Unchanged,
}

pub(crate) fn web_totp_bind_outcome_from_events(
    events: Vec<keeva_core::Event>,
) -> WebTotpBindOutcomeView {
    events
        .into_iter()
        .rev()
        .find_map(|event| match event {
            keeva_core::Event::Save(keeva_core::save::Event::Failed(issue)) => {
                Some(WebTotpBindOutcomeView::Failed {
                    issue: issue.into(),
                })
            }
            keeva_core::Event::Save(keeva_core::save::Event::WebTotpSaved { .. }) => {
                Some(WebTotpBindOutcomeView::Saved)
            }
            _ => None,
        })
        .unwrap_or(WebTotpBindOutcomeView::Unchanged)
}

pub fn autofill_confirm_web_totp_bind(input: WebTotpBindConfirmInput) -> WebTotpBindOutcomeView {
    web_totp_bind_outcome_from_events(dispatch_reply_wait_events(
        core().confirm_web_totp_bind(input.into()),
    ))
}

#[flutter_rust_bridge::frb(sync)]
pub fn autofill_cancel_web_totp_bind(bind_id: String) {
    dispatch_reply_events(core().cancel_web_totp_bind(&bind_id));
}

#[flutter_rust_bridge::frb(sync)]
pub fn autofill_dismiss_web_totp_bind(bind_id: String) {
    dispatch_reply_events(core().dismiss_web_totp_bind(&bind_id));
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CredentialCaptureKindView {
    Login,
    Signup,
    ChangePassword,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CredentialSaveModeView {
    UpdatePassword,
    SaveNew,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CredentialMatchLevelView {
    App,
    Host,
    Site,
    Manual,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CredentialSaveErrorView {
    Unsupported,
    Unavailable,
    Busy,
    Denied,
    Cancelled,
    Timeout,
    ReadOnly,
    OfflineCache,
    DraftActive,
    SaveBlocked,
    InvalidCredential,
    SaveFailed,
    ReadbackUncertain,
}

pub struct CredentialSaveEntryView {
    pub entry_id: String,
    pub group_id: String,
    pub title: String,
    pub username: String,
    pub match_level: CredentialMatchLevelView,
    pub same_username: bool,
    pub matched_current_password: bool,
    pub requires_cross_site_confirm: bool,
}

pub enum CredentialSavePhaseView {
    PendingConfirm,
    Saving,
    ReadbackUncertain,
    Completed {
        entry_id: String,
        group_id: String,
        updated: bool,
    },
    Failed {
        error: CredentialSaveErrorView,
    },
}

/// Safe projection of one credential save (browser extension or Android).
/// Captured passwords never cross this boundary.
pub struct CredentialSaveView {
    pub save_id: String,
    pub request_id: String,
    pub session: String,
    pub origin_label: String,
    pub top_origin: String,
    pub cross_site_iframe: bool,
    pub is_android: bool,
    pub mode: CredentialSaveModeView,
    pub captured_kind: CredentialCaptureKindView,
    pub prefill_title: String,
    pub prefill_username: String,
    pub prefill_url: String,
    pub password_length: u32,
    pub suggested_entry_id: Option<String>,
    pub entries: Vec<CredentialSaveEntryView>,
    pub phase: CredentialSavePhaseView,
    pub can_save: bool,
}

pub enum CredentialSaveTargetInput {
    Existing {
        entry_id: String,
    },
    NewLogin {
        title: String,
        username: String,
        url: String,
    },
}

pub struct CredentialSaveConfirmInput {
    pub save_id: String,
    pub target: CredentialSaveTargetInput,
    pub cross_site_confirmed: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CredentialSaveOutcomeView {
    Saved { updated: bool },
    Failed { issue: DraftSaveIssueView },
    Unchanged,
}

impl From<keeva_core::CredentialCaptureKind> for CredentialCaptureKindView {
    fn from(kind: keeva_core::CredentialCaptureKind) -> Self {
        match kind {
            keeva_core::CredentialCaptureKind::Login => Self::Login,
            keeva_core::CredentialCaptureKind::Signup => Self::Signup,
            keeva_core::CredentialCaptureKind::ChangePassword => Self::ChangePassword,
        }
    }
}

impl From<keeva_core::CredentialSaveMode> for CredentialSaveModeView {
    fn from(mode: keeva_core::CredentialSaveMode) -> Self {
        match mode {
            keeva_core::CredentialSaveMode::UpdatePassword => Self::UpdatePassword,
            keeva_core::CredentialSaveMode::SaveNew => Self::SaveNew,
        }
    }
}

impl From<keeva_core::CredentialMatchLevel> for CredentialMatchLevelView {
    fn from(level: keeva_core::CredentialMatchLevel) -> Self {
        match level {
            keeva_core::CredentialMatchLevel::App => Self::App,
            keeva_core::CredentialMatchLevel::Host => Self::Host,
            keeva_core::CredentialMatchLevel::Site => Self::Site,
            keeva_core::CredentialMatchLevel::Manual => Self::Manual,
        }
    }
}

impl From<keeva_core::CredentialSaveError> for CredentialSaveErrorView {
    fn from(error: keeva_core::CredentialSaveError) -> Self {
        use keeva_core::CredentialSaveError as E;
        match error {
            E::Unsupported => Self::Unsupported,
            E::Unavailable => Self::Unavailable,
            E::Busy => Self::Busy,
            E::Denied => Self::Denied,
            E::Cancelled => Self::Cancelled,
            E::Timeout => Self::Timeout,
            E::ReadOnly => Self::ReadOnly,
            E::OfflineCache => Self::OfflineCache,
            E::DraftActive => Self::DraftActive,
            E::SaveBlocked => Self::SaveBlocked,
            E::InvalidCredential => Self::InvalidCredential,
            E::SaveFailed => Self::SaveFailed,
            E::ReadbackUncertain => Self::ReadbackUncertain,
        }
    }
}

impl From<keeva_core::CredentialSavePhase> for CredentialSavePhaseView {
    fn from(phase: keeva_core::CredentialSavePhase) -> Self {
        use keeva_core::CredentialSavePhase as P;
        match phase {
            P::PendingConfirm => Self::PendingConfirm,
            P::Saving => Self::Saving,
            P::ReadbackUncertain => Self::ReadbackUncertain,
            P::Completed {
                entry,
                group,
                updated,
            } => Self::Completed {
                entry_id: entry,
                group_id: group,
                updated,
            },
            P::Failed { error } => Self::Failed {
                error: error.into(),
            },
        }
    }
}

impl From<keeva_core::CredentialSaveView> for CredentialSaveView {
    fn from(view: keeva_core::CredentialSaveView) -> Self {
        Self {
            save_id: view.save_id,
            request_id: view.request_id,
            session: view.session,
            origin_label: view.origin_label,
            top_origin: view.top_origin,
            cross_site_iframe: view.cross_site_iframe,
            is_android: view.is_android,
            mode: view.mode.into(),
            captured_kind: view.captured_kind.into(),
            prefill_title: view.prefill_title,
            prefill_username: view.prefill_username,
            prefill_url: view.prefill_url,
            password_length: view.password_length,
            suggested_entry_id: view.suggested_entry,
            entries: view
                .entries
                .into_iter()
                .map(|entry| CredentialSaveEntryView {
                    entry_id: entry.entry,
                    group_id: entry.group,
                    title: entry.title,
                    username: entry.username,
                    match_level: entry.match_level.into(),
                    same_username: entry.same_username,
                    matched_current_password: entry.matched_current_password,
                    requires_cross_site_confirm: entry.requires_cross_site_confirm,
                })
                .collect(),
            phase: view.phase.into(),
            can_save: view.can_save,
        }
    }
}

impl From<CredentialSaveTargetInput> for keeva_core::CredentialSaveTarget {
    fn from(target: CredentialSaveTargetInput) -> Self {
        match target {
            CredentialSaveTargetInput::Existing { entry_id } => Self::Existing { entry: entry_id },
            CredentialSaveTargetInput::NewLogin {
                title,
                username,
                url,
            } => Self::NewLogin {
                title,
                username,
                url,
            },
        }
    }
}

impl From<CredentialSaveConfirmInput> for keeva_core::CredentialSaveConfirm {
    fn from(input: CredentialSaveConfirmInput) -> Self {
        Self {
            save_id: input.save_id,
            target: input.target.into(),
            cross_site_confirmed: input.cross_site_confirmed,
        }
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn credential_save_view(
    save_id: Option<String>,
) -> Result<Option<CredentialSaveView>, super::session::OpenErrorView> {
    Ok(core()
        .credential_save_view_now(save_id.as_deref())?
        .map(Into::into))
}

#[flutter_rust_bridge::frb(sync)]
pub fn can_save_credential(input: CredentialSaveConfirmInput) -> bool {
    core().can_save_credential(input.into())
}

pub(crate) fn credential_save_outcome_from_events(
    events: Vec<keeva_core::Event>,
) -> CredentialSaveOutcomeView {
    events
        .into_iter()
        .rev()
        .find_map(|event| match event {
            keeva_core::Event::Save(keeva_core::save::Event::Failed(issue)) => {
                Some(CredentialSaveOutcomeView::Failed {
                    issue: issue.into(),
                })
            }
            keeva_core::Event::Save(keeva_core::save::Event::CredentialSaved {
                updated, ..
            }) => Some(CredentialSaveOutcomeView::Saved { updated }),
            _ => None,
        })
        .unwrap_or(CredentialSaveOutcomeView::Unchanged)
}

pub fn confirm_credential_save(input: CredentialSaveConfirmInput) -> CredentialSaveOutcomeView {
    credential_save_outcome_from_events(dispatch_reply_wait_events(
        core().confirm_credential_save(input.into()),
    ))
}

#[flutter_rust_bridge::frb(sync)]
pub fn cancel_credential_save(save_id: String) {
    dispatch_reply_events(core().cancel_credential_save(&save_id));
}

#[flutter_rust_bridge::frb(sync)]
pub fn dismiss_credential_save(save_id: String) {
    dispatch_reply_events(core().dismiss_credential_save(&save_id));
}

pub fn retry_credential_save_readback(
    session: String,
    save_id: String,
) -> CredentialSaveOutcomeView {
    match core().retry_credential_save_readback(&session, &save_id) {
        Ok(reply) => credential_save_outcome_from_events(dispatch_reply_wait_events(reply)),
        Err(issue) => CredentialSaveOutcomeView::Failed {
            issue: issue.into(),
        },
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SystemAutofillFieldSetView {
    Username,
    Password,
    UsernamePassword,
    Totp,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SystemAutofillTargetView {
    pub app_id: Option<String>,
    pub web_domain: Option<String>,
    pub web_scheme: Option<String>,
    pub web_origin_verified_by_os: bool,
    pub raw_verified_origin: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SystemAutofillQueryView {
    pub target: SystemAutofillTargetView,
    pub field_set: SystemAutofillFieldSetView,
    pub search: Option<String>,
    pub require_username_and_password: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SystemAutofillMatchLevelView {
    App,
    Host,
    Site,
    Manual,
}

#[derive(Clone, PartialEq, Eq)]
pub struct SystemAutofillCandidateView {
    pub entry_token: String,
    pub title: String,
    pub username: String,
    pub primary_display: Option<String>,
    pub secondary_display: Option<String>,
    pub has_totp: bool,
    pub match_level: SystemAutofillMatchLevelView,
    pub requires_confirmation: bool,
    pub remember_app_id: Option<String>,
}

impl std::fmt::Debug for SystemAutofillCandidateView {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SystemAutofillCandidateView")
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

#[derive(Clone, PartialEq, Eq)]
pub enum SystemAutofillQueryResultView {
    Locked {
        has_target_vault: bool,
    },
    Candidates {
        target_label: String,
        show_app_search: bool,
        items: Vec<SystemAutofillCandidateView>,
    },
}

impl std::fmt::Debug for SystemAutofillQueryResultView {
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
        }
    }
}

pub fn system_autofill_query(
    query: SystemAutofillQueryView,
    now_ms: Option<u64>,
) -> SystemAutofillQueryResultView {
    let query: keeva_core::SystemFillQuery = query.into();
    let now_ms = now_ms.unwrap_or_else(crate::runtime::wake::now_wall_ms);
    core().system_autofill_query(&query, now_ms).into()
}

#[cfg(test)]
mod tests {
    use super::{
        SystemAutofillCandidateView, SystemAutofillFieldSetView, SystemAutofillMatchLevelView,
        SystemAutofillQueryResultView, SystemAutofillQueryView, SystemAutofillTargetView,
        WebTotpBindConfirmInput, WebTotpBindPhaseView, WebTotpBindTargetInput, WebTotpBindView,
        autofill_can_save_web_totp_bind, system_autofill_query,
    };
    use keeva_core::{
        SystemFillCandidate, SystemFillMatchLevel, SystemFillQueryResult, WebTotpBindConfirm,
        WebTotpBindPhase, WebTotpBindTarget, Zeroizing,
    };

    #[test]
    fn raw_verified_origin_delegates_to_core_and_untrusted_flag_is_ignored() {
        let verified: keeva_core::SystemFillTarget = SystemAutofillTargetView {
            app_id: Some("com.android.chrome".into()),
            web_domain: Some("spoofed.invalid".into()),
            web_scheme: Some("http".into()),
            web_origin_verified_by_os: false,
            raw_verified_origin: Some("https://Login.Example.Invalid:8443".into()),
        }
        .into();
        assert_eq!(verified.app_id.as_deref(), Some("com.android.chrome"));
        assert_eq!(
            verified.web_domain.as_deref(),
            Some("login.example.invalid:8443")
        );
        assert_eq!(verified.web_scheme.as_deref(), Some("https"));
        assert!(verified.web_origin_verified_by_os);

        let invalid_raw: keeva_core::SystemFillTarget = SystemAutofillTargetView {
            app_id: Some("com.android.chrome".into()),
            web_domain: Some("spoofed.invalid".into()),
            web_scheme: Some("https".into()),
            web_origin_verified_by_os: true,
            raw_verified_origin: Some("https://login.example.invalid/path".into()),
        }
        .into();
        assert!(!invalid_raw.web_origin_verified_by_os);
        assert!(invalid_raw.web_domain.is_none());
        assert!(invalid_raw.web_scheme.is_none());

        let autofill_service: keeva_core::SystemFillTarget = SystemAutofillTargetView {
            app_id: Some("com.android.chrome".into()),
            web_domain: Some("login.example.invalid".into()),
            web_scheme: Some("https".into()),
            web_origin_verified_by_os: true,
            raw_verified_origin: None,
        }
        .into();
        assert_eq!(
            autofill_service.web_domain.as_deref(),
            Some("login.example.invalid")
        );
        assert_eq!(autofill_service.web_scheme.as_deref(), Some("https"));
        assert!(!autofill_service.web_origin_verified_by_os);

        let reply = system_autofill_query(
            SystemAutofillQueryView {
                target: SystemAutofillTargetView {
                    app_id: Some("com.android.chrome".into()),
                    web_domain: None,
                    web_scheme: None,
                    web_origin_verified_by_os: false,
                    raw_verified_origin: Some("https://login.example.invalid".into()),
                },
                field_set: SystemAutofillFieldSetView::UsernamePassword,
                search: None,
                require_username_and_password: true,
            },
            Some(1_000),
        );
        assert!(matches!(
            reply,
            super::SystemAutofillQueryResultView::Locked { .. }
        ));
    }

    #[test]
    fn system_autofill_candidate_and_result_preserve_display_flags_and_redact_debug() {
        let candidate = SystemAutofillCandidateView::from(SystemFillCandidate {
            entry_token: "synthetic-entry-token-sentinel".into(),
            title: "Synthetic Title Sentinel".into(),
            username: "synthetic-user-sentinel".into(),
            primary_display: Some("Synthetic Primary Sentinel".into()),
            secondary_display: Some("Synthetic Secondary Sentinel".into()),
            has_totp: true,
            match_level: SystemFillMatchLevel::Host,
            requires_confirmation: false,
            remember_app_id: None,
        });
        assert_eq!(
            candidate.primary_display.as_deref(),
            Some("Synthetic Primary Sentinel")
        );
        assert_eq!(
            candidate.secondary_display.as_deref(),
            Some("Synthetic Secondary Sentinel")
        );
        assert_eq!(candidate.match_level, SystemAutofillMatchLevelView::Host);

        let result = SystemAutofillQueryResultView::from(SystemFillQueryResult::Candidates {
            target_label: "https://target.example.invalid".into(),
            show_app_search: true,
            items: vec![SystemFillCandidate {
                entry_token: "synthetic-entry-token-sentinel".into(),
                title: "Synthetic Title Sentinel".into(),
                username: "synthetic-user-sentinel".into(),
                primary_display: Some("Synthetic Primary Sentinel".into()),
                secondary_display: Some("Synthetic Secondary Sentinel".into()),
                has_totp: true,
                match_level: SystemFillMatchLevel::Host,
                requires_confirmation: false,
                remember_app_id: None,
            }],
        });
        assert!(matches!(
            result,
            SystemAutofillQueryResultView::Candidates {
                show_app_search: true,
                ref items,
                ..
            } if items.len() == 1
        ));

        for rendered in [
            format!("{candidate:?}"),
            format!("{candidate:#?}"),
            format!("{result:?}"),
            format!("{result:#?}"),
        ] {
            for secret in [
                "synthetic-entry-token-sentinel",
                "Synthetic Title Sentinel",
                "synthetic-user-sentinel",
                "Synthetic Primary Sentinel",
                "Synthetic Secondary Sentinel",
                "target.example.invalid",
            ] {
                assert!(!rendered.contains(secret));
            }
        }
    }

    #[test]
    fn web_totp_bind_view_projects_can_save_and_preflight_delegates_to_core() {
        let view = WebTotpBindView::from(keeva_core::WebTotpBindView {
            bind_id: "bind-1".into(),
            request_id: "req-1".into(),
            session: "sess-1".into(),
            page_url: "https://example.invalid/totp".into(),
            top_origin: "https://example.invalid".into(),
            frame_origin: "https://example.invalid".into(),
            cross_site_iframe: false,
            issuer: None,
            account: "alice".into(),
            digits: 6,
            period: 30,
            current_code: Some(Zeroizing::new("123456".into())),
            valid_until_ms: Some(30_000),
            prefill_title: "Example".into(),
            prefill_username: "alice".into(),
            prefill_url: "https://example.invalid/totp".into(),
            entries: Vec::new(),
            phase: WebTotpBindPhase::PendingConfirm,
            can_save: true,
        });
        assert!(view.can_save);
        assert!(!autofill_can_save_web_totp_bind(WebTotpBindConfirmInput {
            bind_id: "missing-bind".into(),
            target: WebTotpBindTargetInput::Existing {
                entry_id: "missing-entry".into(),
            },
            overwrite_confirmed: false,
            cross_site_confirmed: false,
        }));
    }

    #[test]
    fn confirm_input_keeps_target_and_both_confirmations() {
        let core: WebTotpBindConfirm = WebTotpBindConfirmInput {
            bind_id: "synthetic-bind".into(),
            target: WebTotpBindTargetInput::Existing {
                entry_id: "synthetic-entry".into(),
            },
            overwrite_confirmed: true,
            cross_site_confirmed: false,
        }
        .into();
        assert_eq!(core.bind_id, "synthetic-bind");
        assert_eq!(
            core.target,
            WebTotpBindTarget::Existing {
                entry: "synthetic-entry".into()
            }
        );
        assert!(core.overwrite_confirmed);
        assert!(!core.cross_site_confirmed);
    }

    #[test]
    fn new_login_target_keeps_all_three_fields() {
        let target: WebTotpBindTarget = WebTotpBindTargetInput::NewLogin {
            title: "synthetic-title".into(),
            username: "synthetic-user".into(),
            url: "https://example.invalid/".into(),
        }
        .into();
        assert_eq!(
            target,
            WebTotpBindTarget::NewLogin {
                title: "synthetic-title".into(),
                username: "synthetic-user".into(),
                url: "https://example.invalid/".into(),
            }
        );
    }

    #[test]
    fn completed_phase_keeps_the_three_state_filled_flag() {
        for filled in [None, Some(false), Some(true)] {
            let view: WebTotpBindPhaseView = WebTotpBindPhase::Completed {
                entry: "synthetic-entry".into(),
                group: "synthetic-group".into(),
                filled,
            }
            .into();
            assert!(matches!(
                view,
                WebTotpBindPhaseView::Completed { filled: got, .. } if got == filled
            ));
        }
    }

    #[test]
    fn web_totp_bind_outcome_folds_saved_failed_and_unchanged_matching_save_result() {
        use super::{
            DraftSaveIssueView, WebTotpBindOutcomeView, web_totp_bind_outcome_from_events,
        };
        use keeva_core::{Event, save};

        let saved = || {
            Event::Save(save::Event::WebTotpSaved {
                bind_id: "b1".into(),
                entry: "e1".into(),
                group: "g1".into(),
            })
        };
        let failed = |issue| Event::Save(save::Event::Failed(issue));

        assert_eq!(
            web_totp_bind_outcome_from_events(vec![]),
            WebTotpBindOutcomeView::Unchanged
        );
        assert_eq!(
            web_totp_bind_outcome_from_events(vec![Event::WebTotpBindChanged]),
            WebTotpBindOutcomeView::Unchanged
        );
        assert_eq!(
            web_totp_bind_outcome_from_events(vec![saved()]),
            WebTotpBindOutcomeView::Saved
        );
        assert_eq!(
            web_totp_bind_outcome_from_events(vec![failed(save::Error::ReadbackUnavailable)]),
            WebTotpBindOutcomeView::Failed {
                issue: DraftSaveIssueView::ReadbackUnavailable,
            }
        );
        // Matches saveResult(events): last non-RecentSaveFailed save event wins.
        assert_eq!(
            web_totp_bind_outcome_from_events(vec![
                saved(),
                failed(save::Error::ExternalModification),
            ]),
            WebTotpBindOutcomeView::Failed {
                issue: DraftSaveIssueView::ExternalModification,
            }
        );
        assert_eq!(
            web_totp_bind_outcome_from_events(vec![failed(save::Error::Busy), saved()]),
            WebTotpBindOutcomeView::Saved
        );
        assert_eq!(
            web_totp_bind_outcome_from_events(vec![
                saved(),
                Event::Save(save::Event::RecentSaveFailed),
            ]),
            WebTotpBindOutcomeView::Saved
        );
    }

    #[test]
    fn credential_save_view_projects_fields_and_preflight_delegates_to_core() {
        use super::{
            CredentialCaptureKindView, CredentialMatchLevelView, CredentialSaveConfirmInput,
            CredentialSaveErrorView, CredentialSaveModeView, CredentialSavePhaseView,
            CredentialSaveTargetInput, CredentialSaveView, can_save_credential,
        };
        use keeva_core::{
            CredentialCaptureKind, CredentialMatchLevel, CredentialSaveConfirm,
            CredentialSaveEntryView as CoreEntry, CredentialSaveError, CredentialSaveMode,
            CredentialSavePhase, CredentialSaveTarget, CredentialSaveView as CoreView,
        };

        let view = CredentialSaveView::from(CoreView {
            save_id: "save-1".into(),
            request_id: "req-1".into(),
            session: "sess-1".into(),
            origin_label: "https://example.invalid".into(),
            top_origin: "https://example.invalid".into(),
            cross_site_iframe: false,
            is_android: false,
            mode: CredentialSaveMode::UpdatePassword,
            captured_kind: CredentialCaptureKind::ChangePassword,
            prefill_title: "Example".into(),
            prefill_username: "alice".into(),
            prefill_url: "https://example.invalid/login".into(),
            password_length: 16,
            suggested_entry: Some("sess-1/e1".into()),
            entries: vec![CoreEntry {
                entry: "sess-1/e1".into(),
                group: "g1".into(),
                title: "Example".into(),
                username: "alice".into(),
                match_level: CredentialMatchLevel::Host,
                same_username: true,
                matched_current_password: true,
                requires_cross_site_confirm: false,
            }],
            phase: CredentialSavePhase::PendingConfirm,
            can_save: true,
        });
        assert_eq!(view.mode, CredentialSaveModeView::UpdatePassword);
        assert_eq!(
            view.captured_kind,
            CredentialCaptureKindView::ChangePassword
        );
        assert_eq!(view.password_length, 16);
        assert_eq!(view.suggested_entry_id.as_deref(), Some("sess-1/e1"));
        assert_eq!(view.entries.len(), 1);
        assert_eq!(view.entries[0].entry_id, "sess-1/e1");
        assert_eq!(view.entries[0].group_id, "g1");
        assert_eq!(view.entries[0].match_level, CredentialMatchLevelView::Host);
        assert!(view.entries[0].same_username);
        assert!(view.entries[0].matched_current_password);
        assert!(!view.entries[0].requires_cross_site_confirm);
        assert!(view.can_save);

        assert!(!can_save_credential(CredentialSaveConfirmInput {
            save_id: "missing-save".into(),
            target: CredentialSaveTargetInput::Existing {
                entry_id: "missing-entry".into(),
            },
            cross_site_confirmed: false,
        }));

        let existing: CredentialSaveConfirm = CredentialSaveConfirmInput {
            save_id: "synthetic-save".into(),
            target: CredentialSaveTargetInput::Existing {
                entry_id: "synthetic-entry".into(),
            },
            cross_site_confirmed: true,
        }
        .into();
        assert_eq!(existing.save_id, "synthetic-save");
        assert_eq!(
            existing.target,
            CredentialSaveTarget::Existing {
                entry: "synthetic-entry".into(),
            }
        );
        assert!(existing.cross_site_confirmed);

        let new_login: CredentialSaveTarget = CredentialSaveTargetInput::NewLogin {
            title: "synthetic-title".into(),
            username: "synthetic-user".into(),
            url: "https://example.invalid/".into(),
        }
        .into();
        assert_eq!(
            new_login,
            CredentialSaveTarget::NewLogin {
                title: "synthetic-title".into(),
                username: "synthetic-user".into(),
                url: "https://example.invalid/".into(),
            }
        );

        for updated in [false, true] {
            let phase: CredentialSavePhaseView = CredentialSavePhase::Completed {
                entry: "e1".into(),
                group: "g1".into(),
                updated,
            }
            .into();
            assert!(matches!(
                phase,
                CredentialSavePhaseView::Completed {
                    entry_id,
                    group_id,
                    updated: got,
                } if entry_id == "e1" && group_id == "g1" && got == updated
            ));
        }

        let errors = [
            (
                CredentialSaveError::Unsupported,
                CredentialSaveErrorView::Unsupported,
            ),
            (
                CredentialSaveError::Unavailable,
                CredentialSaveErrorView::Unavailable,
            ),
            (CredentialSaveError::Busy, CredentialSaveErrorView::Busy),
            (CredentialSaveError::Denied, CredentialSaveErrorView::Denied),
            (
                CredentialSaveError::Cancelled,
                CredentialSaveErrorView::Cancelled,
            ),
            (
                CredentialSaveError::Timeout,
                CredentialSaveErrorView::Timeout,
            ),
            (
                CredentialSaveError::ReadOnly,
                CredentialSaveErrorView::ReadOnly,
            ),
            (
                CredentialSaveError::OfflineCache,
                CredentialSaveErrorView::OfflineCache,
            ),
            (
                CredentialSaveError::DraftActive,
                CredentialSaveErrorView::DraftActive,
            ),
            (
                CredentialSaveError::SaveBlocked,
                CredentialSaveErrorView::SaveBlocked,
            ),
            (
                CredentialSaveError::InvalidCredential,
                CredentialSaveErrorView::InvalidCredential,
            ),
            (
                CredentialSaveError::SaveFailed,
                CredentialSaveErrorView::SaveFailed,
            ),
            (
                CredentialSaveError::ReadbackUncertain,
                CredentialSaveErrorView::ReadbackUncertain,
            ),
        ];
        for (core_err, expected) in errors {
            assert_eq!(CredentialSaveErrorView::from(core_err), expected);
        }
    }

    #[test]
    fn credential_save_outcome_folds_saved_failed_and_unchanged() {
        use super::{
            CredentialSaveOutcomeView, DraftSaveIssueView, credential_save_outcome_from_events,
            retry_credential_save_readback,
        };
        use keeva_core::{Event, save};

        let saved = |updated| {
            Event::Save(save::Event::CredentialSaved {
                save_id: "s1".into(),
                entry: "e1".into(),
                group: "g1".into(),
                updated,
            })
        };
        let failed = |issue| Event::Save(save::Event::Failed(issue));

        assert_eq!(
            credential_save_outcome_from_events(vec![]),
            CredentialSaveOutcomeView::Unchanged
        );
        assert_eq!(
            credential_save_outcome_from_events(vec![Event::CredentialSaveChanged]),
            CredentialSaveOutcomeView::Unchanged
        );
        assert_eq!(
            credential_save_outcome_from_events(vec![saved(true)]),
            CredentialSaveOutcomeView::Saved { updated: true }
        );
        assert_eq!(
            credential_save_outcome_from_events(vec![saved(false)]),
            CredentialSaveOutcomeView::Saved { updated: false }
        );
        assert_eq!(
            credential_save_outcome_from_events(vec![failed(save::Error::ReadbackUnavailable)]),
            CredentialSaveOutcomeView::Failed {
                issue: DraftSaveIssueView::ReadbackUnavailable,
            }
        );
        assert_eq!(
            credential_save_outcome_from_events(vec![
                saved(true),
                failed(save::Error::ExternalModification),
            ]),
            CredentialSaveOutcomeView::Failed {
                issue: DraftSaveIssueView::ExternalModification,
            }
        );
        assert_eq!(
            credential_save_outcome_from_events(vec![failed(save::Error::Busy), saved(false)]),
            CredentialSaveOutcomeView::Saved { updated: false }
        );
        assert_eq!(
            credential_save_outcome_from_events(vec![
                saved(true),
                Event::Save(save::Event::RecentSaveFailed),
            ]),
            CredentialSaveOutcomeView::Saved { updated: true }
        );
        assert_eq!(
            retry_credential_save_readback("missing-session".into(), "missing-save".into()),
            CredentialSaveOutcomeView::Failed {
                issue: DraftSaveIssueView::Expired,
            }
        );
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AutoTypeCapabilityView {
    Ready,
    PermissionRequired,
    Unsupported,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AutoTypeErrorView {
    PermissionDenied,
    FocusChanged,
    HotkeyConflict,
    Cancelled,
    Unsupported,
    Failed,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AutoTypeMatchLevelView {
    Association,
    Title,
    Manual,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AutoTypePhaseView {
    PendingConfirm,
    Performing,
    Completed,
    Failed { error: AutoTypeErrorView },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AutoTypeHotkeyView {
    pub modifiers: u32,
    pub key: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AutoTypeSettingsView {
    pub enabled: bool,
    pub hotkey: Option<AutoTypeHotkeyView>,
    pub always_confirm: bool,
    pub capability: AutoTypeCapabilityView,
    pub hotkey_error: Option<AutoTypeErrorView>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AutoTypeCandidateView {
    pub entry_id: String,
    pub group_id: String,
    pub title: String,
    pub username: String,
    pub match_level: AutoTypeMatchLevelView,
    pub matched_pattern: Option<String>,
    pub sequence_preview: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AutoTypeView {
    pub session_id: String,
    pub target_title: String,
    pub target_app: String,
    pub phase: AutoTypePhaseView,
    pub candidates: Vec<AutoTypeCandidateView>,
    pub can_perform: bool,
    pub remember_pattern: Option<String>,
}

fn map_autotype_capability(cap: keeva_core::InputInjectionCapability) -> AutoTypeCapabilityView {
    match cap {
        keeva_core::InputInjectionCapability::Ready => AutoTypeCapabilityView::Ready,
        keeva_core::InputInjectionCapability::PermissionRequired => {
            AutoTypeCapabilityView::PermissionRequired
        }
        keeva_core::InputInjectionCapability::Unsupported => AutoTypeCapabilityView::Unsupported,
    }
}

fn map_autotype_error(err: keeva_core::InputInjectionError) -> AutoTypeErrorView {
    match err {
        keeva_core::InputInjectionError::PermissionDenied => AutoTypeErrorView::PermissionDenied,
        keeva_core::InputInjectionError::FocusChanged => AutoTypeErrorView::FocusChanged,
        keeva_core::InputInjectionError::HotkeyConflict => AutoTypeErrorView::HotkeyConflict,
        keeva_core::InputInjectionError::Cancelled => AutoTypeErrorView::Cancelled,
        keeva_core::InputInjectionError::Unsupported => AutoTypeErrorView::Unsupported,
        keeva_core::InputInjectionError::Failed => AutoTypeErrorView::Failed,
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn autotype_settings_view() -> AutoTypeSettingsView {
    let settings = core().autotype_settings();
    AutoTypeSettingsView {
        enabled: settings.enabled,
        hotkey: settings.hotkey.map(|hk| AutoTypeHotkeyView {
            modifiers: hk.modifiers,
            key: hk.key.wire_name().to_owned(),
        }),
        always_confirm: settings.always_confirm,
        capability: map_autotype_capability(core().autotype_capability()),
        hotkey_error: core().autotype_hotkey_error().map(map_autotype_error),
    }
}

pub fn autotype_save_settings(
    enabled: bool,
    hotkey: Option<AutoTypeHotkeyView>,
    always_confirm: bool,
) -> AutoTypeSettingsView {
    let parsed_hotkey = hotkey.and_then(|hk| {
        let key = keeva_core::HotkeyKey::from_wire_name(&hk.key)?;
        let candidate = keeva_core::GlobalHotkey {
            modifiers: hk.modifiers,
            key,
        };
        candidate.is_valid().then_some(candidate)
    });
    let settings = keeva_core::AutoTypeSettings {
        enabled: enabled && parsed_hotkey.is_some(),
        hotkey: parsed_hotkey,
        always_confirm,
    };
    dispatch_reply_wait_events(core().set_autotype_settings(settings.clone()));
    if let Some(rt) = crate::runtime::HostRuntime::global() {
        rt.persist_autotype_settings(&settings);
    }
    autotype_settings_view()
}

pub fn autotype_refresh_capability() -> AutoTypeCapabilityView {
    dispatch_reply_wait_events(core().request_autotype_capability());
    map_autotype_capability(core().autotype_capability())
}

#[flutter_rust_bridge::frb(sync)]
pub fn autotype_view(search: Option<String>) -> Option<AutoTypeView> {
    let now_ms = crate::runtime::wake::now_wall_ms();
    let view = core().autotype_view(search.as_deref(), now_ms)?;
    Some(AutoTypeView {
        session_id: view.session_id,
        target_title: view.target_title,
        target_app: view.target_app,
        phase: match view.phase {
            keeva_core::AutoTypePhase::PendingConfirm => AutoTypePhaseView::PendingConfirm,
            keeva_core::AutoTypePhase::Performing => AutoTypePhaseView::Performing,
            keeva_core::AutoTypePhase::Completed => AutoTypePhaseView::Completed,
            keeva_core::AutoTypePhase::Failed(err) => AutoTypePhaseView::Failed {
                error: map_autotype_error(err),
            },
        },
        candidates: view
            .candidates
            .into_iter()
            .map(|c| AutoTypeCandidateView {
                entry_id: c.entry,
                group_id: c.group,
                title: c.title,
                username: c.username,
                match_level: match c.match_level {
                    keeva_core::AutoTypeMatchLevel::Association => {
                        AutoTypeMatchLevelView::Association
                    }
                    keeva_core::AutoTypeMatchLevel::Title => AutoTypeMatchLevelView::Title,
                    keeva_core::AutoTypeMatchLevel::Manual => AutoTypeMatchLevelView::Manual,
                },
                matched_pattern: c.matched_pattern,
                sequence_preview: c.sequence_preview,
            })
            .collect(),
        can_perform: view.can_perform,
        remember_pattern: view.remember_pattern,
    })
}

pub fn autotype_confirm(
    session_id: String,
    entry_id: String,
    remember_window: bool,
) -> Result<(), AutoTypeErrorView> {
    let now_ms = crate::runtime::wake::now_wall_ms();
    let reply = core()
        .confirm_autotype(&session_id, &entry_id, remember_window, now_ms)
        .map_err(map_autotype_error)?;
    dispatch_reply_wait_events(reply);
    Ok(())
}

#[flutter_rust_bridge::frb(sync)]
pub fn autotype_cancel(session_id: String) {
    dispatch_reply_events(core().cancel_autotype(&session_id));
}

#[flutter_rust_bridge::frb(sync)]
pub fn autotype_dismiss(session_id: String) {
    dispatch_reply_events(core().dismiss_autotype(&session_id));
}

pub async fn autotype_open_accessibility_settings() -> bool {
    crate::runtime::HostRuntime::global()
        .map(|rt| rt.platform().open_input_injection_settings())
        .unwrap_or(false)
}
