//! Platform-neutral credential save and update model shared across browser extensions
//! and Android (`AutofillService` and `CredentialProviderService`).
//! Plaintext passwords are always held in `Zeroizing<String>` and never appear in `Debug`
//! output or cross the UI/FRB/Intent boundary.

use std::collections::HashMap;
use std::fmt;
use std::sync::Arc;

use keepass::Database;
use keepass::db::{EntryId, fields};
use zeroize::Zeroizing;

pub use super::CredentialCaptureKind;
use super::lookup::{CachedUrl, SnapshotLookup, is_entry_in_recycle_bin};
use super::matching::{MatchLevel, ParsedWebUrl, Target};
use super::requests::{Vault, nonce, public_summary};
use super::system::allowlist::{is_own_android_package, resolve_target_components};
use super::system::{SystemFillFieldSet, SystemFillTarget};
use crate::session::save::{CredentialSaveTargetOp, Error as SaveError};

pub(crate) const WEB_CREDENTIAL_CAPABILITY: u32 = 128;
pub(crate) const MAX_CREDENTIAL_PASSWORD_BYTES: usize = 4096;
pub(crate) const MAX_CREDENTIAL_USERNAME_BYTES: usize = 2048;
pub const SYSTEM_CREDENTIAL_SAVE_TTL_MS: u64 = 120_000;
pub const SYSTEM_STAGED_USERNAME_TTL_MS: u64 = 300_000;
const MAX_SYSTEM_SAVE_SESSIONS: usize = 8;
const MAX_SYSTEM_STAGED_USERNAMES: usize = 8;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CredentialSaveMode {
    UpdatePassword,
    SaveNew,
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum CredentialMatchLevel {
    App,
    Host,
    Site,
    Manual,
}

/// Safe user-facing status. Captured passwords never cross this boundary.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CredentialSaveError {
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

impl CredentialSaveError {
    pub(crate) fn code(&self) -> &'static str {
        match self {
            Self::Unsupported => "unsupported",
            Self::Unavailable => "unavailable",
            Self::Busy => "busy",
            Self::Denied => "denied",
            Self::Cancelled => "cancelled",
            Self::Timeout => "timeout",
            Self::ReadOnly | Self::OfflineCache => "readOnly",
            Self::DraftActive => "draftActive",
            Self::SaveBlocked => "saveBlocked",
            Self::InvalidCredential => "invalidCredential",
            Self::SaveFailed => "saveFailed",
            Self::ReadbackUncertain => "readbackUncertain",
        }
    }

    pub(crate) fn from_code(code: &str) -> Self {
        match code {
            "unsupported" => Self::Unsupported,
            "unavailable" => Self::Unavailable,
            "busy" => Self::Busy,
            "denied" => Self::Denied,
            "cancelled" => Self::Cancelled,
            "timeout" => Self::Timeout,
            "readOnly" => Self::ReadOnly,
            "draftActive" => Self::DraftActive,
            "saveBlocked" => Self::SaveBlocked,
            "invalidCredential" => Self::InvalidCredential,
            "readbackUncertain" => Self::ReadbackUncertain,
            _ => Self::SaveFailed,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CredentialSavePhase {
    PendingConfirm,
    Saving,
    ReadbackUncertain,
    Completed {
        entry: String,
        group: String,
        updated: bool,
    },
    Failed {
        error: CredentialSaveError,
    },
}

#[derive(Clone, PartialEq, Eq)]
pub enum CredentialSource {
    WebExtension {
        page_url: String,
        top_origin: String,
        frame_origin: String,
        cross_site_iframe: bool,
    },
    AndroidAutofill {
        app_id: String,
        web_domain: Option<String>,
        web_scheme: Option<String>,
    },
    AndroidCredMan {
        app_id: String,
        raw_verified_origin: Option<String>,
    },
}

impl fmt::Debug for CredentialSource {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::WebExtension {
                cross_site_iframe, ..
            } => f
                .debug_struct("WebExtension")
                .field("cross_site_iframe", cross_site_iframe)
                .finish_non_exhaustive(),
            Self::AndroidAutofill { web_domain, .. } => f
                .debug_struct("AndroidAutofill")
                .field("has_web_domain", &web_domain.is_some())
                .finish_non_exhaustive(),
            Self::AndroidCredMan {
                raw_verified_origin,
                ..
            } => f
                .debug_struct("AndroidCredMan")
                .field("has_verified_origin", &raw_verified_origin.is_some())
                .finish_non_exhaustive(),
        }
    }
}

#[derive(Clone)]
pub struct CapturedCredential {
    pub source: CredentialSource,
    pub kind: CredentialCaptureKind,
    pub username: String,
    pub password: Zeroizing<String>,
    pub current_password: Option<Zeroizing<String>>,
    pub confirm_password: Option<Zeroizing<String>>,
}

impl fmt::Debug for CapturedCredential {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("CapturedCredential")
            .field("source", &self.source)
            .field("kind", &self.kind)
            .field("has_username", &!self.username.trim().is_empty())
            .field("password_len", &self.password.len())
            .field(
                "has_current_password",
                &self
                    .current_password
                    .as_deref()
                    .is_some_and(|s| !s.is_empty()),
            )
            .field(
                "has_confirm_password",
                &self
                    .confirm_password
                    .as_deref()
                    .is_some_and(|s| !s.is_empty()),
            )
            .finish()
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CredentialSaveEntryView {
    pub entry: String,
    pub group: String,
    pub title: String,
    pub username: String,
    pub match_level: CredentialMatchLevel,
    pub same_username: bool,
    pub matched_current_password: bool,
    pub requires_cross_site_confirm: bool,
}

#[derive(Clone, PartialEq, Eq)]
pub struct CredentialSaveView {
    pub save_id: String,
    pub request_id: String,
    pub session: String,
    pub origin_label: String,
    pub top_origin: String,
    pub cross_site_iframe: bool,
    pub is_android: bool,
    pub mode: CredentialSaveMode,
    pub captured_kind: CredentialCaptureKind,
    pub prefill_title: String,
    pub prefill_username: String,
    pub prefill_url: String,
    pub password_length: u32,
    pub suggested_entry: Option<String>,
    pub entries: Vec<CredentialSaveEntryView>,
    pub phase: CredentialSavePhase,
    pub can_save: bool,
}

impl fmt::Debug for CredentialSaveView {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("CredentialSaveView")
            .field("is_android", &self.is_android)
            .field("mode", &self.mode)
            .field("captured_kind", &self.captured_kind)
            .field("password_length", &self.password_length)
            .field("has_suggested_entry", &self.suggested_entry.is_some())
            .field("entry_count", &self.entries.len())
            .field("phase", &self.phase)
            .field("can_save", &self.can_save)
            .finish_non_exhaustive()
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CredentialSaveTarget {
    Existing {
        entry: String,
    },
    NewLogin {
        title: String,
        username: String,
        url: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CredentialSaveConfirm {
    pub save_id: String,
    pub target: CredentialSaveTarget,
    pub cross_site_confirmed: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum CredentialOffer {
    Noop,
    Update {
        entry_id: EntryId,
        suggested_title: String,
    },
    UpdateAmbiguous,
    Save,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SystemCredentialCaptureResult {
    Noop,
    Invalid,
    Pending { save_id: String, locked: bool },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SystemCredentialBeginCreateStatus {
    Locked,
    Ready,
    Blocked(CredentialSaveError),
}

pub(crate) struct ResolvedSourceTarget {
    pub(crate) app_id: Option<String>,
    pub(crate) trusted_web: Option<Target>,
    pub(crate) origin_label: String,
    pub(crate) top_origin: String,
    pub(crate) cross_site_iframe: bool,
    pub(crate) is_android: bool,
    pub(crate) prefill_title: String,
    pub(crate) prefill_url: String,
}

pub(crate) fn default_title_for_url(page_url: &str, top_origin: &str) -> String {
    crate::url::website_address(page_url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_owned))
        .or_else(|| {
            crate::url::website_address(top_origin)
                .ok()
                .and_then(|u| u.host_str().map(str::to_owned))
        })
        .unwrap_or_default()
}

pub(crate) fn validate_credential_secrets(
    username: &str,
    password: &str,
    current_password: Option<&str>,
    confirm_password: Option<&str>,
) -> Result<(), CredentialSaveError> {
    if password.is_empty() || password.len() > MAX_CREDENTIAL_PASSWORD_BYTES {
        return Err(CredentialSaveError::InvalidCredential);
    }
    if username.len() > MAX_CREDENTIAL_USERNAME_BYTES || username.chars().any(char::is_control) {
        return Err(CredentialSaveError::InvalidCredential);
    }
    if current_password.is_some_and(|cp| cp.len() > MAX_CREDENTIAL_PASSWORD_BYTES) {
        return Err(CredentialSaveError::InvalidCredential);
    }
    if confirm_password.is_some_and(|cp| cp.len() > MAX_CREDENTIAL_PASSWORD_BYTES) {
        return Err(CredentialSaveError::InvalidCredential);
    }
    Ok(())
}

pub(crate) fn confirm_password_mismatch(password: &str, confirm_password: Option<&str>) -> bool {
    confirm_password
        .filter(|s| !s.is_empty())
        .is_some_and(|c| c != password)
}

pub(crate) fn resolve_source_target(
    source: &CredentialSource,
) -> Result<ResolvedSourceTarget, CredentialSaveError> {
    match source {
        CredentialSource::WebExtension {
            page_url,
            top_origin,
            frame_origin,
            cross_site_iframe,
        } => {
            if !super::protocol_constants::is_valid_page_url(page_url) {
                return Err(CredentialSaveError::Denied);
            }
            let address =
                crate::url::website_address(page_url).map_err(|_| CredentialSaveError::Denied)?;
            if address.origin().ascii_serialization() != *frame_origin {
                return Err(CredentialSaveError::Denied);
            }
            if top_origin != frame_origin {
                Target::parse_single_origin(top_origin).ok_or(CredentialSaveError::Denied)?;
            }
            let target = Target::from_origin_url(address);
            let prefill_title = default_title_for_url(page_url, top_origin);
            Ok(ResolvedSourceTarget {
                app_id: None,
                trusted_web: Some(target),
                origin_label: frame_origin.clone(),
                top_origin: top_origin.clone(),
                cross_site_iframe: *cross_site_iframe,
                is_android: false,
                prefill_title,
                prefill_url: page_url.clone(),
            })
        }
        CredentialSource::AndroidAutofill {
            app_id,
            web_domain,
            web_scheme,
        } => {
            if is_own_android_package(Some(app_id)) {
                return Err(CredentialSaveError::Denied);
            }
            let target = SystemFillTarget {
                app_id: Some(app_id.clone()),
                web_domain: web_domain.clone(),
                web_scheme: web_scheme.clone(),
                web_origin_verified_by_os: false,
            };
            build_android_source_target(target)
        }
        CredentialSource::AndroidCredMan {
            app_id,
            raw_verified_origin,
        } => {
            if is_own_android_package(Some(app_id)) {
                return Err(CredentialSaveError::Denied);
            }
            let target = SystemFillTarget::from_raw_calling_origin(
                Some(app_id.as_str()),
                raw_verified_origin.as_deref(),
            );
            build_android_source_target(target)
        }
    }
}

fn build_android_source_target(
    target: SystemFillTarget,
) -> Result<ResolvedSourceTarget, CredentialSaveError> {
    let (app_id, trusted_web, target_label) = resolve_target_components(&target);
    if app_id.is_none() && trusted_web.is_none() {
        return Err(CredentialSaveError::Denied);
    }
    let (prefill_title, prefill_url) = if let Some(web) = trusted_web.as_ref() {
        let origin = web.origin_str();
        let host = default_title_for_url(&origin, &origin);
        let title = if host.is_empty() {
            app_id.clone().unwrap_or_default()
        } else {
            host
        };
        (title, origin)
    } else {
        let pkg = app_id.clone().unwrap_or_default();
        (pkg.clone(), format!("androidapp://{pkg}"))
    };
    Ok(ResolvedSourceTarget {
        app_id,
        trusted_web,
        origin_label: target_label.clone(),
        top_origin: target_label,
        cross_site_iframe: false,
        is_android: true,
        prefill_title,
        prefill_url,
    })
}

pub(crate) fn validate_captured_credential(
    captured: &CapturedCredential,
) -> Result<ResolvedSourceTarget, CredentialSaveError> {
    validate_credential_secrets(
        &captured.username,
        captured.password.as_str(),
        captured.current_password.as_deref().map(String::as_str),
        captured.confirm_password.as_deref().map(String::as_str),
    )?;
    resolve_source_target(&captured.source)
}

pub(crate) fn classify_entry_urls(
    standard_url: &CachedUrl,
    standard_url_protected: bool,
    extra_system_urls: &[CachedUrl],
    app_id: Option<&str>,
    trusted_web: Option<&Target>,
) -> (Option<CredentialMatchLevel>, bool) {
    let mut best: Option<CredentialMatchLevel> = None;
    let mut blocked_downgrade = false;
    let standard = (!standard_url_protected).then_some(standard_url);
    for url in standard.into_iter().chain(extra_system_urls.iter()) {
        match url {
            CachedUrl::AndroidApp(pkg) if app_id.is_some_and(|expected| pkg == expected) => {
                best = Some(best.map_or(CredentialMatchLevel::App, |prev| {
                    prev.min(CredentialMatchLevel::App)
                }));
            }
            CachedUrl::Web(web) => {
                if let Some(web_target) = trusted_web {
                    match web_target.classify_parsed(web) {
                        Some(MatchLevel::Exact) => {
                            best = Some(best.map_or(CredentialMatchLevel::Host, |prev| {
                                prev.min(CredentialMatchLevel::Host)
                            }));
                        }
                        Some(MatchLevel::Domain) => {
                            best = Some(best.map_or(CredentialMatchLevel::Site, |prev| {
                                prev.min(CredentialMatchLevel::Site)
                            }));
                        }
                        Some(MatchLevel::Manual) => {}
                        None if web.is_https() => blocked_downgrade = true,
                        None => {}
                    }
                }
            }
            CachedUrl::AndroidApp(_) | CachedUrl::Empty | CachedUrl::Invalid => {}
        }
    }
    if blocked_downgrade && best.is_none() {
        return (None, true);
    }
    (best, false)
}

fn classify_entry_url(
    cached: &super::lookup::CachedEntry,
    app_id: Option<&str>,
    trusted_web: Option<&Target>,
) -> Option<CredentialMatchLevel> {
    classify_entry_urls(
        &cached.standard_url,
        cached.standard_url_protected,
        &cached.extra_system_urls,
        app_id,
        trusted_web,
    )
    .0
}

pub(crate) fn classify_entry_ref_urls(
    entry: &keepass::db::EntryRef<'_>,
    app_id: Option<&str>,
    trusted_web: Option<&Target>,
) -> (Option<CredentialMatchLevel>, bool) {
    let (standard_url, standard_url_protected) = match entry.fields.get(fields::URL) {
        Some(v) => (CachedUrl::parse(v.get().as_str()), v.is_protected()),
        None => (CachedUrl::Empty, false),
    };
    let extras = super::lookup::collect_extra_system_urls(entry);
    classify_entry_urls(
        &standard_url,
        standard_url_protected,
        &extras,
        app_id,
        trusted_web,
    )
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn evaluate_credential_offer(
    lookup: &SnapshotLookup,
    database: &Database,
    app_id: Option<&str>,
    trusted_web: Option<&Target>,
    kind: CredentialCaptureKind,
    username: &str,
    password: &str,
    current_password: Option<&str>,
    confirm_password: Option<&str>,
) -> CredentialOffer {
    if confirm_password_mismatch(password, confirm_password) {
        return CredentialOffer::Noop;
    }
    let trimmed_user = username.trim();
    let has_user = !trimmed_user.is_empty();
    let current_pw = current_password.filter(|s| !s.is_empty());

    struct Candidate {
        entry_id: EntryId,
        level: CredentialMatchLevel,
        title: String,
        empty_username: bool,
        same_username: bool,
        same_current_pw: bool,
        same_new_pw: bool,
    }

    let mut matches = Vec::new();
    for cached in lookup.entries() {
        let Some(level) = classify_entry_url(cached, app_id, trusted_web) else {
            continue;
        };
        let Some(entry) = database.entry(cached.entry_id) else {
            continue;
        };
        let entry_user = entry
            .fields
            .get(fields::USERNAME)
            .map(|v| v.get().as_str().trim())
            .unwrap_or("");
        let entry_pw = entry
            .fields
            .get(fields::PASSWORD)
            .map(|v| v.get().as_str())
            .unwrap_or("");
        let same_username = has_user && entry_user.eq_ignore_ascii_case(trimmed_user);
        let same_current_pw = current_pw.is_some_and(|cp| !entry_pw.is_empty() && entry_pw == cp);
        let same_new_pw = entry_pw == password;
        matches.push(Candidate {
            entry_id: cached.entry_id,
            level,
            title: public_summary(&entry, fields::TITLE),
            empty_username: entry_user.is_empty(),
            same_username,
            same_current_pw,
            same_new_pw,
        });
    }

    // Never prompt when a matching account already has the exact submitted password.
    let exact_noop = matches.iter().any(|c| {
        let matched_account =
            c.same_username || (!has_user && (c.same_current_pw || c.empty_username));
        matched_account && c.same_new_pw
    });
    if exact_noop {
        return CredentialOffer::Noop;
    }

    let strong_matches: Vec<&Candidate> = matches
        .iter()
        .filter(|c| {
            matches!(
                c.level,
                CredentialMatchLevel::App | CredentialMatchLevel::Host
            )
        })
        .collect();
    if !has_user
        && current_pw.is_none()
        && kind == CredentialCaptureKind::Login
        && strong_matches.iter().any(|c| c.same_new_pw)
    {
        return CredentialOffer::Noop;
    }
    if !has_user
        && current_pw.is_none()
        && kind == CredentialCaptureKind::ChangePassword
        && strong_matches.len() == 1
        && strong_matches[0].same_new_pw
    {
        return CredentialOffer::Noop;
    }

    // Priority 1: matching currentPassword with differing new password.
    if let Some(best) = matches
        .iter()
        .filter(|c| c.same_current_pw && !c.same_new_pw)
        .min_by(|a, b| {
            a.level
                .cmp(&b.level)
                .then(b.same_username.cmp(&a.same_username))
                .then(a.title.cmp(&b.title))
                .then(a.entry_id.uuid().cmp(&b.entry_id.uuid()))
        })
    {
        return CredentialOffer::Update {
            entry_id: best.entry_id,
            suggested_title: best.title.clone(),
        };
    }

    // Priority 2: same username with differing password.
    if let Some(best) = matches
        .iter()
        .filter(|c| c.same_username && !c.same_new_pw)
        .min_by(|a, b| {
            a.level
                .cmp(&b.level)
                .then(a.title.cmp(&b.title))
                .then(a.entry_id.uuid().cmp(&b.entry_id.uuid()))
        })
    {
        return CredentialOffer::Update {
            entry_id: best.entry_id,
            suggested_title: best.title.clone(),
        };
    }

    // Priority 3: single strong (app or exact host) match on change-password form.
    if kind == CredentialCaptureKind::ChangePassword && strong_matches.len() == 1 {
        let single = strong_matches[0];
        if !single.same_new_pw {
            return CredentialOffer::Update {
                entry_id: single.entry_id,
                suggested_title: single.title.clone(),
            };
        }
    }

    // Priority 4: multiple matches on username-less change-password form without current_pw match.
    // Never guess which account to overwrite; require explicit user selection.
    if kind == CredentialCaptureKind::ChangePassword && !has_user && strong_matches.len() > 1 {
        return CredentialOffer::UpdateAmbiguous;
    }

    CredentialOffer::Save
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn collect_credential_entries(
    lookup: &SnapshotLookup,
    database: &Database,
    workspace: &str,
    app_id: Option<&str>,
    trusted_web: Option<&Target>,
    captured_username: &str,
    current_password: Option<&str>,
    cross_site: bool,
    include_manual_web: bool,
) -> Vec<CredentialSaveEntryView> {
    let trimmed_user = captured_username.trim();
    let has_user = !trimmed_user.is_empty();
    let current_pw = current_password.filter(|s| !s.is_empty());
    let mut entries = Vec::new();
    for cached in lookup.entries() {
        let level = classify_entry_url(cached, app_id, trusted_web).or_else(|| {
            if include_manual_web && let Some(web_target) = trusted_web {
                cached
                    .standard_url
                    .classify_web(web_target)
                    .filter(|l| *l == MatchLevel::Manual)
                    .map(|_| CredentialMatchLevel::Manual)
            } else {
                None
            }
        });
        let Some(match_level) = level else {
            continue;
        };
        let Some(entry) = database.entry(cached.entry_id) else {
            continue;
        };
        let username = public_summary(&entry, fields::USERNAME);
        let entry_pw = entry
            .fields
            .get(fields::PASSWORD)
            .map(|v| v.get().as_str())
            .unwrap_or("");
        let same_username = has_user && username.trim().eq_ignore_ascii_case(trimmed_user);
        let matched_current_password =
            current_pw.is_some_and(|cp| !entry_pw.is_empty() && entry_pw == cp);
        entries.push(CredentialSaveEntryView {
            entry: format!("{workspace}/{}", entry.id().uuid()),
            group: entry.parent().id().uuid().to_string(),
            title: public_summary(&entry, fields::TITLE),
            username,
            match_level,
            same_username,
            matched_current_password,
            requires_cross_site_confirm: cross_site || match_level == CredentialMatchLevel::Manual,
        });
    }
    entries.sort_by(|a, b| {
        a.match_level
            .cmp(&b.match_level)
            .then(b.matched_current_password.cmp(&a.matched_current_password))
            .then(b.same_username.cmp(&a.same_username))
            .then(a.title.cmp(&b.title))
            .then(a.entry.cmp(&b.entry))
    });
    entries
}

pub(crate) fn classify_url_for_source(
    raw_url: &str,
    app_id: Option<&str>,
    trusted_web: Option<&Target>,
    allow_empty_manual: bool,
) -> Option<CredentialMatchLevel> {
    let trimmed = raw_url.trim();
    if trimmed.is_empty() {
        return allow_empty_manual.then_some(CredentialMatchLevel::Manual);
    }
    if let Some(pkg) = trimmed.strip_prefix("androidapp://")
        && app_id.is_some_and(|expected| pkg.trim() == expected)
    {
        return Some(CredentialMatchLevel::App);
    }
    if let Some(web_target) = trusted_web
        && let Some(parsed) = ParsedWebUrl::parse(trimmed)
        && let Some(level) = web_target.classify_parsed(&parsed)
    {
        return Some(match level {
            MatchLevel::Exact => CredentialMatchLevel::Host,
            MatchLevel::Domain => CredentialMatchLevel::Site,
            MatchLevel::Manual => CredentialMatchLevel::Manual,
        });
    }
    None
}

pub(crate) fn validate_confirm_target(
    database: &Database,
    resolved: &ResolvedSourceTarget,
    target: &CredentialSaveTarget,
    existing_entry: Option<keepass::db::EntryRef<'_>>,
    captured_username: &str,
    cross_site_confirmed: bool,
) -> Result<CredentialSaveTargetOp, Result<CredentialSaveError, SaveError>> {
    match target {
        CredentialSaveTarget::Existing { .. } => {
            let found = existing_entry.ok_or(Ok(CredentialSaveError::Denied))?;
            let entry_id = found.id();
            if is_entry_in_recycle_bin(database, &found) {
                return Err(Ok(CredentialSaveError::Denied));
            }
            let (mut level, blocked_downgrade) = classify_entry_ref_urls(
                &found,
                resolved.app_id.as_deref(),
                resolved.trusted_web.as_ref(),
            );
            if level.is_none() && !blocked_downgrade {
                let raw_url = found
                    .fields
                    .get(fields::URL)
                    .filter(|v| !v.is_protected())
                    .map(|v| v.get().as_str())
                    .unwrap_or_default();
                level = classify_url_for_source(
                    raw_url,
                    resolved.app_id.as_deref(),
                    resolved.trusted_web.as_ref(),
                    true,
                );
            }
            let Some(level) = level else {
                return Err(Ok(CredentialSaveError::Denied));
            };
            if (resolved.cross_site_iframe || level == CredentialMatchLevel::Manual)
                && !cross_site_confirmed
            {
                return Err(Ok(CredentialSaveError::Denied));
            }
            let username =
                (!captured_username.trim().is_empty()).then(|| captured_username.to_owned());
            Ok(CredentialSaveTargetOp::UpdateExisting { entry_id, username })
        }
        CredentialSaveTarget::NewLogin {
            title,
            username,
            url,
        } => {
            let level = classify_url_for_source(
                url,
                resolved.app_id.as_deref(),
                resolved.trusted_web.as_ref(),
                false,
            );
            let issue = if title.trim().is_empty() {
                Some(SaveError::TitleRequired)
            } else if title.len() > 1024 || username.len() > 2048 || url.len() > 2048 {
                Some(SaveError::Limit)
            } else if title.chars().any(char::is_control)
                || username.chars().any(char::is_control)
                || url.chars().any(char::is_control)
                || level.is_none()
            {
                Some(SaveError::Candidate)
            } else {
                None
            };
            if let Some(issue) = issue {
                return Err(Err(issue));
            }
            if (resolved.cross_site_iframe || level == Some(CredentialMatchLevel::Manual))
                && !cross_site_confirmed
            {
                return Err(Ok(CredentialSaveError::Denied));
            }
            Ok(CredentialSaveTargetOp::NewLogin {
                entry_id: EntryId::from_uuid(uuid::Uuid::new_v4()),
                title: title.trim().to_owned(),
                username: username.to_owned(),
                url: url.to_owned(),
            })
        }
    }
}

pub(crate) struct SystemCredentialSaveSession {
    pub(crate) save_id: String,
    pub(crate) captured: Option<CapturedCredential>,
    pub(crate) password_length: u32,
    pub(crate) created_wall_ms: u64,
    pub(crate) created_monotonic_ms: u64,
    pub(crate) epoch: Option<u64>,
    pub(crate) snapshot: Option<crate::Token>,
    pub(crate) library: Option<String>,
    pub(crate) phase: CredentialSavePhase,
}

impl SystemCredentialSaveSession {
    pub(crate) fn is_valid(&self, clock: &dyn crate::Clock, now_ms: u64) -> bool {
        let mono_elapsed = clock
            .monotonic_ms()
            .saturating_sub(self.created_monotonic_ms);
        let wall_elapsed = now_ms.saturating_sub(self.created_wall_ms);
        mono_elapsed < SYSTEM_CREDENTIAL_SAVE_TTL_MS && wall_elapsed < SYSTEM_CREDENTIAL_SAVE_TTL_MS
    }

    pub(crate) fn is_terminal(&self) -> bool {
        matches!(
            self.phase,
            CredentialSavePhase::Completed { .. } | CredentialSavePhase::Failed { .. }
        )
    }

    pub(crate) fn wipe_secrets(&mut self) {
        self.captured = None;
    }
}

struct StagedAutofillUsername {
    app_id: Option<String>,
    trusted_web: Option<Target>,
    username: String,
    created_wall_ms: u64,
    created_monotonic_ms: u64,
}

impl fmt::Debug for StagedAutofillUsername {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("StagedAutofillUsername")
            .field("has_app_id", &self.app_id.is_some())
            .field("has_trusted_web", &self.trusted_web.is_some())
            .field("has_username", &!self.username.is_empty())
            .finish()
    }
}

impl StagedAutofillUsername {
    fn is_valid(&self, clock: &dyn crate::Clock, now_ms: u64) -> bool {
        let mono_elapsed = clock
            .monotonic_ms()
            .saturating_sub(self.created_monotonic_ms);
        let wall_elapsed = now_ms.saturating_sub(self.created_wall_ms);
        mono_elapsed < SYSTEM_STAGED_USERNAME_TTL_MS && wall_elapsed < SYSTEM_STAGED_USERNAME_TTL_MS
    }
}

pub(crate) struct SystemCredentialSaveState {
    clock: Arc<dyn crate::Clock>,
    sessions: HashMap<String, SystemCredentialSaveSession>,
    order: Vec<String>,
    staged_usernames: Vec<StagedAutofillUsername>,
}

impl Default for SystemCredentialSaveState {
    fn default() -> Self {
        Self::with_clock(Arc::new(crate::SystemClock::default()))
    }
}

impl SystemCredentialSaveState {
    pub(crate) fn with_clock(clock: Arc<dyn crate::Clock>) -> Self {
        Self {
            clock,
            sessions: HashMap::new(),
            order: Vec::new(),
            staged_usernames: Vec::new(),
        }
    }

    pub(crate) fn clock(&self) -> Arc<dyn crate::Clock> {
        Arc::clone(&self.clock)
    }

    pub(crate) fn clear(&mut self) {
        for session in self.sessions.values_mut() {
            session.wipe_secrets();
        }
        self.sessions.clear();
        self.order.clear();
        self.staged_usernames.clear();
    }

    pub(crate) fn retain_unbound(&mut self) {
        let bound: Vec<String> = self
            .sessions
            .iter()
            .filter(|(_, s)| s.epoch.is_some())
            .map(|(k, _)| k.clone())
            .collect();
        for id in bound {
            self.remove(&id);
        }
    }

    pub(crate) fn owns(&self, save_id: &str) -> bool {
        self.sessions.contains_key(save_id)
    }

    pub(crate) fn get(&self, save_id: &str) -> Option<&SystemCredentialSaveSession> {
        self.sessions.get(save_id)
    }

    pub(crate) fn get_mut(&mut self, save_id: &str) -> Option<&mut SystemCredentialSaveSession> {
        self.sessions.get_mut(save_id)
    }

    pub(crate) fn remove(&mut self, save_id: &str) -> Option<SystemCredentialSaveSession> {
        self.order.retain(|id| id != save_id);
        self.sessions.remove(save_id).map(|mut s| {
            s.wipe_secrets();
            s
        })
    }

    pub(crate) fn prune_expired(&mut self, now_ms: u64) {
        let clock = Arc::clone(&self.clock);
        let expired: Vec<String> = self
            .sessions
            .iter()
            .filter(|(_, s)| !s.is_terminal() && !s.is_valid(clock.as_ref(), now_ms))
            .map(|(k, _)| k.clone())
            .collect();
        for id in expired {
            self.remove(&id);
        }
        self.staged_usernames
            .retain(|entry| entry.is_valid(clock.as_ref(), now_ms));
    }

    pub(crate) fn stage_autofill_username(
        &mut self,
        source: &CredentialSource,
        username: &str,
        now_ms: u64,
    ) {
        if !matches!(source, CredentialSource::AndroidAutofill { .. }) {
            return;
        }
        self.prune_expired(now_ms);
        let trimmed = username.trim();
        if trimmed.is_empty()
            || trimmed.len() > MAX_CREDENTIAL_USERNAME_BYTES
            || trimmed.chars().any(char::is_control)
        {
            return;
        }
        let Ok(resolved) = resolve_source_target(source) else {
            return;
        };
        let target_origin = resolved.trusted_web.as_ref().map(Target::origin_str);
        self.staged_usernames.retain(|entry| {
            entry.app_id != resolved.app_id
                || entry.trusted_web.as_ref().map(Target::origin_str) != target_origin
        });
        while self.staged_usernames.len() >= MAX_SYSTEM_STAGED_USERNAMES {
            self.staged_usernames.remove(0);
        }
        let created_monotonic_ms = self.clock.monotonic_ms();
        self.staged_usernames.push(StagedAutofillUsername {
            app_id: resolved.app_id,
            trusted_web: resolved.trusted_web,
            username: trimmed.to_owned(),
            created_wall_ms: now_ms,
            created_monotonic_ms,
        });
    }

    fn take_matching_staged_username(
        &mut self,
        resolved: &ResolvedSourceTarget,
        now_ms: u64,
    ) -> Option<String> {
        self.prune_expired(now_ms);
        let idx = self.staged_usernames.iter().rposition(|entry| {
            if entry.app_id != resolved.app_id {
                return false;
            }
            match (&resolved.trusted_web, &entry.trusted_web) {
                (Some(target), Some(staged_web)) => ParsedWebUrl::parse(&staged_web.origin_str())
                    .and_then(|parsed| target.classify_parsed(&parsed))
                    .is_some_and(|level| matches!(level, MatchLevel::Exact | MatchLevel::Domain)),
                (None, None) => true,
                _ => false,
            }
        })?;
        Some(self.staged_usernames.remove(idx).username)
    }

    pub(crate) fn capture(
        &mut self,
        mut captured: CapturedCredential,
        vault: Vault<'_>,
        lookup_cache: &mut super::lookup::AutofillLookupCache,
        now_ms: u64,
    ) -> SystemCredentialCaptureResult {
        self.prune_expired(now_ms);
        let Ok(resolved) = validate_captured_credential(&captured) else {
            return SystemCredentialCaptureResult::Invalid;
        };
        if matches!(captured.source, CredentialSource::AndroidAutofill { .. }) {
            if captured.username.trim().is_empty() {
                if let Some(staged) = self.take_matching_staged_username(&resolved, now_ms) {
                    captured.username = staged;
                }
            } else {
                let _ = self.take_matching_staged_username(&resolved, now_ms);
            }
        }
        if confirm_password_mismatch(
            captured.password.as_str(),
            captured.confirm_password.as_deref().map(String::as_str),
        ) {
            return SystemCredentialCaptureResult::Noop;
        }
        let locked = !matches!(vault, Vault::Open { .. });
        if let Vault::Open { database, .. } = vault
            && let Some(lookup) = lookup_cache.sync_vault(vault)
            && evaluate_credential_offer(
                lookup,
                database,
                resolved.app_id.as_deref(),
                resolved.trusted_web.as_ref(),
                captured.kind,
                &captured.username,
                captured.password.as_str(),
                captured.current_password.as_deref().map(String::as_str),
                captured.confirm_password.as_deref().map(String::as_str),
            ) == CredentialOffer::Noop
        {
            return SystemCredentialCaptureResult::Noop;
        }

        let Some(save_id) = nonce() else {
            return SystemCredentialCaptureResult::Invalid;
        };
        while self.sessions.len() >= MAX_SYSTEM_SAVE_SESSIONS {
            if let Some(oldest) = self.order.first().cloned() {
                self.remove(&oldest);
            } else {
                break;
            }
        }
        let password_length = u32::try_from(captured.password.chars().count()).unwrap_or(u32::MAX);
        let created_monotonic_ms = self.clock.monotonic_ms();
        self.order.push(save_id.clone());
        self.sessions.insert(
            save_id.clone(),
            SystemCredentialSaveSession {
                save_id: save_id.clone(),
                captured: Some(captured),
                password_length,
                created_wall_ms: now_ms,
                created_monotonic_ms,
                epoch: None,
                snapshot: None,
                library: None,
                phase: CredentialSavePhase::PendingConfirm,
            },
        );
        SystemCredentialCaptureResult::Pending { save_id, locked }
    }
}

/// Maps `SystemFillFieldSet` for completeness checks.
#[allow(dead_code)]
pub(crate) const _DEFAULT_SAVE_FIELD_SET: SystemFillFieldSet = SystemFillFieldSet::UsernamePassword;
