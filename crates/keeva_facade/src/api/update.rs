//! FRB API surface for Stable-channel cross-platform auto-update.

use keeva_core::update::{UpdateErrorKind, UpdatePhase, UpdateReleaseInfo, UpdateSnapshot};
use keeva_core::{APP_VERSION, app_build_number};

use super::ui::publish_domain;
use crate::runtime::HostRuntime;
use crate::runtime::ui_hub::UiDomain;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UpdatePhaseView {
    Idle,
    Checking,
    UpToDate,
    Available,
    Downloading,
    Verifying,
    ReadyToInstall,
    Installing,
    FallbackOpened,
    PermissionRequired,
    Error,
}

impl From<UpdatePhase> for UpdatePhaseView {
    fn from(value: UpdatePhase) -> Self {
        match value {
            UpdatePhase::Idle => Self::Idle,
            UpdatePhase::Checking => Self::Checking,
            UpdatePhase::UpToDate => Self::UpToDate,
            UpdatePhase::Available => Self::Available,
            UpdatePhase::Downloading => Self::Downloading,
            UpdatePhase::Verifying => Self::Verifying,
            UpdatePhase::ReadyToInstall => Self::ReadyToInstall,
            UpdatePhase::Installing => Self::Installing,
            UpdatePhase::FallbackOpened => Self::FallbackOpened,
            UpdatePhase::PermissionRequired => Self::PermissionRequired,
            UpdatePhase::Error => Self::Error,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UpdateErrorView {
    Network,
    Timeout,
    SignatureInvalid,
    KeyNotConfigured,
    ManifestInvalid,
    ArtifactMissing,
    DownloadTooLarge,
    ChecksumMismatch,
    Cancelled,
    HostNotAllowed,
    InstallFailed,
    Unsupported,
    Io,
}

impl From<UpdateErrorKind> for UpdateErrorView {
    fn from(value: UpdateErrorKind) -> Self {
        match value {
            UpdateErrorKind::Network => Self::Network,
            UpdateErrorKind::Timeout => Self::Timeout,
            UpdateErrorKind::SignatureInvalid => Self::SignatureInvalid,
            UpdateErrorKind::KeyNotConfigured => Self::KeyNotConfigured,
            UpdateErrorKind::ManifestInvalid => Self::ManifestInvalid,
            UpdateErrorKind::ArtifactMissing => Self::ArtifactMissing,
            UpdateErrorKind::DownloadTooLarge => Self::DownloadTooLarge,
            UpdateErrorKind::ChecksumMismatch => Self::ChecksumMismatch,
            UpdateErrorKind::Cancelled => Self::Cancelled,
            UpdateErrorKind::HostNotAllowed => Self::HostNotAllowed,
            UpdateErrorKind::InstallFailed => Self::InstallFailed,
            UpdateErrorKind::Unsupported => Self::Unsupported,
            UpdateErrorKind::Io => Self::Io,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateReleaseView {
    pub version: String,
    pub build_number: u64,
    pub published_at: String,
    pub release_url: String,
    pub notes: String,
    pub file_size: u64,
}

impl From<UpdateReleaseInfo> for UpdateReleaseView {
    fn from(value: UpdateReleaseInfo) -> Self {
        Self {
            version: value.version,
            build_number: value.build_number,
            published_at: value.published_at,
            release_url: value.release_url,
            notes: value.notes,
            file_size: value.artifact.size,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateStateView {
    pub current_version: String,
    pub current_build: u64,
    pub phase: UpdatePhaseView,
    pub available: Option<UpdateReleaseView>,
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    pub last_checked_ms: Option<u64>,
    pub fallback_hint: Option<String>,
    pub error: Option<UpdateErrorView>,
    pub show_banner: bool,
}

impl From<UpdateSnapshot> for UpdateStateView {
    fn from(value: UpdateSnapshot) -> Self {
        Self {
            current_version: value.current_version,
            current_build: value.current_build,
            phase: value.phase.into(),
            available: value.available.map(Into::into),
            downloaded_bytes: value.downloaded_bytes,
            total_bytes: value.total_bytes,
            last_checked_ms: value.last_checked_ms,
            fallback_hint: value.fallback_hint,
            error: value.error.map(Into::into),
            show_banner: value.show_banner,
        }
    }
}

fn default_state() -> UpdateStateView {
    UpdateStateView {
        current_version: APP_VERSION.to_owned(),
        current_build: app_build_number(),
        phase: UpdatePhaseView::Idle,
        available: None,
        downloaded_bytes: 0,
        total_bytes: 0,
        last_checked_ms: None,
        fallback_hint: None,
        error: None,
        show_banner: false,
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn update_state() -> UpdateStateView {
    HostRuntime::global()
        .map(|rt| rt.updates().snapshot(rt).into())
        .unwrap_or_else(default_state)
}

pub async fn update_check(manual: bool) -> UpdateStateView {
    HostRuntime::global()
        .map(|rt| rt.updates().check(rt, manual).into())
        .unwrap_or_else(default_state)
}

pub async fn update_download() -> UpdateStateView {
    HostRuntime::global()
        .map(|rt| rt.updates().download(rt).into())
        .unwrap_or_else(default_state)
}

pub async fn update_cancel_download() -> UpdateStateView {
    HostRuntime::global()
        .map(|rt| rt.updates().cancel_download(rt).into())
        .unwrap_or_else(default_state)
}

pub async fn update_install() -> UpdateStateView {
    HostRuntime::global()
        .map(|rt| rt.updates().install(rt).into())
        .unwrap_or_else(default_state)
}

pub async fn update_remind_later() -> UpdateStateView {
    HostRuntime::global()
        .map(|rt| rt.updates().remind_later(rt).into())
        .unwrap_or_else(default_state)
}

pub async fn update_skip_version() -> UpdateStateView {
    HostRuntime::global()
        .map(|rt| rt.updates().skip_version(rt).into())
        .unwrap_or_else(default_state)
}

pub async fn set_auto_check_updates(enabled: bool) -> bool {
    let ok = super::session::core().set_auto_check_updates(enabled);
    if ok {
        publish_domain(UiDomain::Settings);
    }
    ok
}
