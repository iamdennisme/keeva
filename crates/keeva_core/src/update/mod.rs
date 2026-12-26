//! Pure cross-platform Stable-channel auto-update domain and state machine.

pub mod keys;
pub mod manifest;

use std::fmt;

use keeva_platform::PackageKind;

pub use keys::{PRODUCTION_KEYS, TrustedKey};
pub use manifest::{
    ArtifactEntry, MAX_MANIFEST_BYTES, ManifestEnvelope, ManifestError, ManifestPayload,
    verify_manifest, verify_manifest_with_keys,
};

pub const DEFAULT_MANIFEST_URL: &str =
    "https://github.com/iamdennisme/keeva/releases/latest/download/update-manifest.json";
pub const ALLOWED_UPDATE_HOSTS: &[&str] = &[
    "github.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
];
pub const AUTO_CHECK_COOLDOWN_MS: u64 = 24 * 60 * 60 * 1000;
pub const REMIND_LATER_MS: u64 = 24 * 60 * 60 * 1000;
pub const UPDATE_CHECK_TIMEOUT_MS: u64 = 30_000;
pub const UPDATE_DOWNLOAD_TIMEOUT_MS: u64 = 900_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum UpdateTarget {
    MacosArm64,
    WindowsX64,
    LinuxX64Tar,
    LinuxX64Deb,
    AndroidArm64,
}

impl UpdateTarget {
    pub const ALL: &[Self] = &[
        Self::MacosArm64,
        Self::WindowsX64,
        Self::LinuxX64Tar,
        Self::LinuxX64Deb,
        Self::AndroidArm64,
    ];

    pub const fn artifact_key(self) -> &'static str {
        match self {
            Self::MacosArm64 => "macos-arm64",
            Self::WindowsX64 => "windows-x64",
            Self::LinuxX64Tar => "linux-x64-tar",
            Self::LinuxX64Deb => "linux-x64-deb",
            Self::AndroidArm64 => "android-arm64",
        }
    }

    pub fn from_artifact_key(key: &str) -> Option<Self> {
        match key {
            "macos-arm64" => Some(Self::MacosArm64),
            "windows-x64" => Some(Self::WindowsX64),
            "linux-x64-tar" => Some(Self::LinuxX64Tar),
            "linux-x64-deb" => Some(Self::LinuxX64Deb),
            "android-arm64" => Some(Self::AndroidArm64),
            _ => None,
        }
    }

    pub const fn package_kind(self) -> PackageKind {
        match self {
            Self::MacosArm64 => PackageKind::MacosDmg,
            Self::WindowsX64 => PackageKind::WindowsInstaller,
            Self::LinuxX64Tar => PackageKind::LinuxTarGz,
            Self::LinuxX64Deb => PackageKind::LinuxDeb,
            Self::AndroidArm64 => PackageKind::AndroidApk,
        }
    }

    pub fn expected_filename(self, version: &str) -> String {
        match self {
            Self::MacosArm64 => format!("Keeva-{version}-macos-arm64.dmg"),
            Self::WindowsX64 => format!("Keeva-{version}-windows-x64-setup.exe"),
            Self::LinuxX64Tar => format!("Keeva-{version}-linux-x64.tar.gz"),
            Self::LinuxX64Deb => format!("Keeva-{version}-linux-x64.deb"),
            Self::AndroidArm64 => format!("Keeva-{version}-android-arm64.apk"),
        }
    }

    pub const fn requires_termination_before_install(self) -> bool {
        matches!(
            self,
            Self::MacosArm64 | Self::WindowsX64 | Self::LinuxX64Tar
        )
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct SemVer {
    pub major: u64,
    pub minor: u64,
    pub patch: u64,
}

impl SemVer {
    pub fn parse(raw: &str) -> Option<Self> {
        let mut parts = raw.split('.');
        let major = parse_component(parts.next()?)?;
        let minor = parse_component(parts.next()?)?;
        let patch = parse_component(parts.next()?)?;
        if parts.next().is_some() {
            return None;
        }
        Some(Self {
            major,
            minor,
            patch,
        })
    }

    pub fn is_newer_than_with_build(
        self,
        candidate_build: u64,
        current: Self,
        current_build: u64,
    ) -> bool {
        (self, candidate_build) > (current, current_build)
    }
}

impl fmt::Display for SemVer {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}.{}.{}", self.major, self.minor, self.patch)
    }
}

fn parse_component(part: &str) -> Option<u64> {
    if part.is_empty() || !part.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    if part.len() > 1 && part.starts_with('0') {
        return None;
    }
    part.parse::<u64>().ok()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UpdatePhase {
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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UpdateErrorKind {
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

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateReleaseInfo {
    pub version: String,
    pub build_number: u64,
    pub published_at: String,
    pub release_url: String,
    pub notes: String,
    pub artifact: ArtifactEntry,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateSnapshot {
    pub current_version: String,
    pub current_build: u64,
    pub phase: UpdatePhase,
    pub available: Option<UpdateReleaseInfo>,
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    pub last_checked_ms: Option<u64>,
    pub fallback_hint: Option<String>,
    pub error: Option<UpdateErrorKind>,
    pub show_banner: bool,
}

#[derive(Debug, Clone)]
pub struct UpdateMachine {
    current_version: SemVer,
    current_build: u64,
    phase: UpdatePhase,
    available: Option<UpdateReleaseInfo>,
    downloaded_bytes: u64,
    total_bytes: u64,
    last_checked_ms: Option<u64>,
    fallback_hint: Option<String>,
    error: Option<UpdateErrorKind>,
    dismissed_this_session: bool,
    dismissed_for: Option<(String, u64)>,
    reminded_for: Option<(String, u64)>,
}

impl UpdateMachine {
    pub fn new(current_version: &str, current_build: u64) -> Self {
        let parsed = SemVer::parse(current_version).unwrap_or(SemVer {
            major: 0,
            minor: 0,
            patch: 0,
        });
        Self {
            current_version: parsed,
            current_build,
            phase: UpdatePhase::Idle,
            available: None,
            downloaded_bytes: 0,
            total_bytes: 0,
            last_checked_ms: None,
            fallback_hint: None,
            error: None,
            dismissed_this_session: false,
            dismissed_for: None,
            reminded_for: None,
        }
    }

    pub fn should_auto_check(
        auto_check_enabled: bool,
        last_check_ms: Option<u64>,
        now_ms: u64,
    ) -> bool {
        if !auto_check_enabled {
            return false;
        }
        match last_check_ms {
            None => true,
            Some(last) if now_ms < last => true,
            Some(last) => now_ms.saturating_sub(last) >= AUTO_CHECK_COOLDOWN_MS,
        }
    }

    pub fn should_show_banner(
        &self,
        skipped_version: Option<&str>,
        remind_after_ms: Option<u64>,
        now_ms: u64,
    ) -> bool {
        let Some(ref info) = self.available else {
            return false;
        };
        if self.dismissed_this_session
            && self
                .dismissed_for
                .as_ref()
                .is_none_or(|(ver, build)| ver == &info.version && *build == info.build_number)
        {
            return false;
        }
        if !matches!(
            self.phase,
            UpdatePhase::Available
                | UpdatePhase::Downloading
                | UpdatePhase::Verifying
                | UpdatePhase::ReadyToInstall
                | UpdatePhase::FallbackOpened
                | UpdatePhase::PermissionRequired
        ) {
            return false;
        }
        if let Some(skipped) = skipped_version {
            if let Some((ver, build_str)) = skipped.split_once('+') {
                if let Ok(build) = build_str.parse::<u64>()
                    && ver == info.version
                    && build == info.build_number
                {
                    return false;
                }
            } else if skipped == info.version.as_str() {
                return false;
            }
        }
        let remind_applies = self
            .reminded_for
            .as_ref()
            .is_none_or(|(ver, build)| ver == &info.version && *build == info.build_number);
        if remind_applies
            && let Some(after) = remind_after_ms
            && now_ms < after
        {
            return false;
        }
        true
    }

    pub fn snapshot(
        &self,
        skipped_version: Option<&str>,
        remind_after_ms: Option<u64>,
        now_ms: u64,
    ) -> UpdateSnapshot {
        UpdateSnapshot {
            current_version: self.current_version.to_string(),
            current_build: self.current_build,
            phase: self.phase,
            available: self.available.clone(),
            downloaded_bytes: self.downloaded_bytes,
            total_bytes: self.total_bytes,
            last_checked_ms: self.last_checked_ms,
            fallback_hint: self.fallback_hint.clone(),
            error: self.error,
            show_banner: self.should_show_banner(skipped_version, remind_after_ms, now_ms),
        }
    }

    pub fn begin_check(&mut self, manual: bool) -> bool {
        if matches!(
            self.phase,
            UpdatePhase::Checking
                | UpdatePhase::Downloading
                | UpdatePhase::Verifying
                | UpdatePhase::Installing
        ) {
            return false;
        }
        if manual {
            self.dismiss_banner();
        }
        self.phase = UpdatePhase::Checking;
        self.error = None;
        self.fallback_hint = None;
        true
    }

    pub fn cancel_silent_check(&mut self) {
        if self.phase == UpdatePhase::Checking {
            self.phase = if self.available.is_some() {
                UpdatePhase::Available
            } else {
                UpdatePhase::Idle
            };
            self.error = None;
        }
    }

    pub fn apply_manifest(
        &mut self,
        payload: ManifestPayload,
        target: UpdateTarget,
        checked_at_ms: u64,
        manual: bool,
    ) {
        self.last_checked_ms = Some(checked_at_ms);
        self.error = None;
        self.fallback_hint = None;
        let Some(candidate_ver) = SemVer::parse(&payload.version) else {
            self.available = None;
            self.downloaded_bytes = 0;
            self.total_bytes = 0;
            self.phase = UpdatePhase::Error;
            self.error = Some(UpdateErrorKind::ManifestInvalid);
            return;
        };
        if !candidate_ver.is_newer_than_with_build(
            payload.build_number,
            self.current_version,
            self.current_build,
        ) {
            self.available = None;
            self.downloaded_bytes = 0;
            self.total_bytes = 0;
            self.phase = UpdatePhase::UpToDate;
            return;
        }
        let Some(artifact) = payload.artifacts.get(target.artifact_key()).cloned() else {
            self.available = None;
            self.downloaded_bytes = 0;
            self.total_bytes = 0;
            self.phase = UpdatePhase::Error;
            self.error = Some(UpdateErrorKind::ArtifactMissing);
            return;
        };
        let is_same_release = self.available.as_ref().is_some_and(|cur| {
            cur.version == payload.version && cur.build_number == payload.build_number
        });
        self.total_bytes = artifact.size;
        self.downloaded_bytes = 0;
        if manual {
            self.dismissed_this_session = true;
            self.dismissed_for = Some((payload.version.clone(), payload.build_number));
        } else if !is_same_release {
            self.dismissed_this_session = false;
            self.dismissed_for = None;
        }
        self.available = Some(UpdateReleaseInfo {
            version: payload.version,
            build_number: payload.build_number,
            published_at: payload.published_at,
            release_url: payload.release_url,
            notes: payload.notes,
            artifact,
        });
        self.phase = UpdatePhase::Available;
    }

    pub fn fail(&mut self, error: UpdateErrorKind) {
        self.phase = UpdatePhase::Error;
        self.error = Some(error);
    }

    pub fn begin_download(&mut self) -> Option<UpdateReleaseInfo> {
        let info = self.available.clone()?;
        if !matches!(
            self.phase,
            UpdatePhase::Available | UpdatePhase::Error | UpdatePhase::ReadyToInstall
        ) {
            return None;
        }
        self.phase = UpdatePhase::Downloading;
        self.downloaded_bytes = 0;
        self.total_bytes = info.artifact.size;
        self.error = None;
        self.fallback_hint = None;
        Some(info)
    }

    pub fn set_progress(&mut self, downloaded_bytes: u64, total_bytes: u64) {
        if self.phase == UpdatePhase::Downloading {
            self.downloaded_bytes = downloaded_bytes;
            self.total_bytes = total_bytes;
        }
    }

    pub fn begin_verifying(&mut self) {
        if self.phase == UpdatePhase::Downloading {
            self.downloaded_bytes = self.total_bytes;
            self.phase = UpdatePhase::Verifying;
        }
    }

    pub fn mark_ready_to_install(&mut self) -> bool {
        if !matches!(
            self.phase,
            UpdatePhase::Downloading | UpdatePhase::Verifying
        ) {
            return false;
        }
        self.phase = UpdatePhase::ReadyToInstall;
        self.error = None;
        true
    }

    pub fn cancel_download(&mut self) {
        if matches!(
            self.phase,
            UpdatePhase::Downloading | UpdatePhase::Verifying
        ) {
            self.downloaded_bytes = 0;
            self.phase = if self.available.is_some() {
                UpdatePhase::Available
            } else {
                UpdatePhase::Idle
            };
            self.error = None;
        }
    }

    pub fn begin_install(&mut self) {
        self.phase = UpdatePhase::Installing;
        self.error = None;
        self.fallback_hint = None;
    }

    pub fn revert_install_to_ready(&mut self) {
        if self.phase == UpdatePhase::Installing && self.available.is_some() {
            self.phase = UpdatePhase::ReadyToInstall;
        }
    }

    pub fn mark_fallback_opened(&mut self, hint: Option<String>) {
        self.phase = UpdatePhase::FallbackOpened;
        self.fallback_hint = hint;
        self.error = None;
    }

    pub fn mark_permission_required(&mut self) {
        self.phase = UpdatePhase::PermissionRequired;
        self.error = None;
    }

    pub fn mark_reminded_later(&mut self) {
        self.reminded_for = self
            .available
            .as_ref()
            .map(|info| (info.version.clone(), info.build_number));
        self.dismiss_banner();
        self.reset_to_idle();
    }

    pub fn mark_skipped(&mut self) {
        self.dismiss_banner();
        self.reset_to_idle();
    }

    fn reset_to_idle(&mut self) {
        self.phase = UpdatePhase::Idle;
        self.available = None;
        self.downloaded_bytes = 0;
        self.total_bytes = 0;
        self.error = None;
        self.fallback_hint = None;
    }

    pub fn dismiss_banner(&mut self) {
        self.dismissed_this_session = true;
        self.dismissed_for = self
            .available
            .as_ref()
            .map(|info| (info.version.clone(), info.build_number));
    }

    pub fn available_version(&self) -> Option<&str> {
        self.available.as_ref().map(|info| info.version.as_str())
    }

    pub fn available(&self) -> Option<&UpdateReleaseInfo> {
        self.available.as_ref()
    }

    pub fn phase(&self) -> UpdatePhase {
        self.phase
    }
}

pub fn map_manifest_error(err: ManifestError) -> UpdateErrorKind {
    match err {
        ManifestError::KeyNotConfigured => UpdateErrorKind::KeyNotConfigured,
        ManifestError::UntrustedKey
        | ManifestError::InvalidPublicKey
        | ManifestError::InvalidSignatureEncoding
        | ManifestError::SignatureInvalid => UpdateErrorKind::SignatureInvalid,
        ManifestError::TooLarge
        | ManifestError::InvalidEnvelope
        | ManifestError::UnsupportedSchema
        | ManifestError::InvalidPayload
        | ManifestError::UnsupportedChannel
        | ManifestError::InvalidVersion
        | ManifestError::InvalidReleaseUrl
        | ManifestError::InvalidArtifact => UpdateErrorKind::ManifestInvalid,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    fn manifest_for(version: &str, build_number: u64) -> ManifestPayload {
        let mut artifacts = BTreeMap::new();
        for target in UpdateTarget::ALL {
            let filename = target.expected_filename(version);
            artifacts.insert(
                target.artifact_key().to_owned(),
                ArtifactEntry {
                    url: format!(
                        "https://github.com/iamdennisme/keeva/releases/download/v{version}/{filename}"
                    ),
                    filename,
                    size: 1024,
                    sha256: "b".repeat(64),
                },
            );
        }
        ManifestPayload {
            schema_version: 1,
            channel: "stable".to_owned(),
            version: version.to_owned(),
            build_number,
            published_at: "2026-12-26T00:00:00Z".to_owned(),
            release_url: format!("https://github.com/iamdennisme/keeva/releases/tag/v{version}"),
            notes: "Release notes".to_owned(),
            artifacts,
        }
    }

    #[test]
    fn semver_parsing_and_comparison_include_build_number() {
        let cur = SemVer::parse("1.1.1").unwrap();
        assert!(
            SemVer::parse("1.1.2")
                .unwrap()
                .is_newer_than_with_build(4, cur, 4)
        );
        assert!(cur.is_newer_than_with_build(5, cur, 4));
        assert!(!cur.is_newer_than_with_build(4, cur, 4));
        assert!(
            !SemVer::parse("1.1.0")
                .unwrap()
                .is_newer_than_with_build(99, cur, 4)
        );
        assert!(SemVer::parse("01.1.1").is_none());
        assert!(SemVer::parse("1.1").is_none());
        assert!(SemVer::parse("1.1.1-beta").is_none());
    }

    #[test]
    fn auto_check_cooldown_and_banner_suppression() {
        assert!(UpdateMachine::should_auto_check(true, None, 1_000));
        assert!(!UpdateMachine::should_auto_check(false, None, 1_000));
        assert!(!UpdateMachine::should_auto_check(
            true,
            Some(1_000),
            1_000 + AUTO_CHECK_COOLDOWN_MS - 1
        ));
        assert!(UpdateMachine::should_auto_check(
            true,
            Some(1_000),
            1_000 + AUTO_CHECK_COOLDOWN_MS
        ));

        let mut machine = UpdateMachine::new("1.1.1", 4);
        assert!(machine.begin_check(false));
        machine.apply_manifest(
            manifest_for("1.2.0", 5),
            UpdateTarget::MacosArm64,
            10_000,
            false,
        );
        assert_eq!(machine.phase(), UpdatePhase::Available);
        assert!(machine.should_show_banner(None, None, 10_000));
        assert!(!machine.should_show_banner(Some("1.2.0"), None, 10_000));
        assert!(machine.should_show_banner(Some("1.1.9"), None, 10_000));
        assert!(!machine.should_show_banner(None, Some(20_000), 19_999));
        assert!(machine.should_show_banner(None, Some(20_000), 20_000));

        machine.dismiss_banner();
        assert!(!machine.should_show_banner(None, None, 25_000));
    }

    #[test]
    fn same_or_older_manifest_reports_up_to_date() {
        let mut machine = UpdateMachine::new("1.1.1", 4);
        machine.begin_check(false);
        machine.apply_manifest(
            manifest_for("1.1.1", 4),
            UpdateTarget::WindowsX64,
            500,
            false,
        );
        assert_eq!(machine.phase(), UpdatePhase::UpToDate);
        assert!(machine.available().is_none());
    }

    #[test]
    fn guards_cancelled_ready_artifact_missing_rollback_and_scoping() {
        assert!(UpdateMachine::should_auto_check(true, Some(50_000), 10_000));

        let mut machine = UpdateMachine::new("1.1.1", 4);
        machine.begin_check(false);
        machine.apply_manifest(
            manifest_for("1.2.0", 5),
            UpdateTarget::MacosArm64,
            10_000,
            false,
        );
        assert!(machine.begin_download().is_some());
        machine.cancel_download();
        assert_eq!(machine.phase(), UpdatePhase::Available);
        assert!(!machine.mark_ready_to_install());
        assert_eq!(machine.phase(), UpdatePhase::Available);

        assert!(!machine.should_show_banner(Some("1.2.0+5"), None, 10_000));
        assert!(machine.should_show_banner(Some("1.2.0+4"), None, 10_000));
        machine.dismiss_banner();
        assert!(!machine.should_show_banner(None, None, 10_000));
        machine.begin_check(false);
        machine.apply_manifest(
            manifest_for("1.2.0", 5),
            UpdateTarget::MacosArm64,
            12_000,
            false,
        );
        assert!(!machine.should_show_banner(None, None, 12_000));

        let mut newer = manifest_for("1.2.0", 6);
        newer
            .artifacts
            .remove(UpdateTarget::MacosArm64.artifact_key());
        machine.begin_check(false);
        machine.apply_manifest(newer, UpdateTarget::MacosArm64, 14_000, false);
        assert_eq!(machine.phase(), UpdatePhase::Error);
        assert!(machine.available().is_none());
    }

    #[test]
    fn cancel_silent_check_restores_previous_phase_without_error() {
        let mut machine = UpdateMachine::new("1.1.1", 4);
        assert!(machine.begin_check(false));
        machine.cancel_silent_check();
        assert_eq!(machine.phase(), UpdatePhase::Idle);
        assert!(machine.snapshot(None, None, 10_000).error.is_none());

        assert!(machine.begin_check(false));
        machine.apply_manifest(
            manifest_for("1.2.0", 5),
            UpdateTarget::MacosArm64,
            10_000,
            false,
        );
        assert_eq!(machine.phase(), UpdatePhase::Available);
        assert!(machine.begin_check(false));
        machine.cancel_silent_check();
        assert_eq!(machine.phase(), UpdatePhase::Available);
        assert!(machine.snapshot(None, None, 10_000).error.is_none());
    }

    #[test]
    fn manual_check_suppresses_banner_and_skip_or_remind_resets_to_idle() {
        let mut machine = UpdateMachine::new("1.1.1", 4);
        assert!(machine.begin_check(true));
        machine.apply_manifest(
            manifest_for("1.2.0", 5),
            UpdateTarget::MacosArm64,
            10_000,
            true,
        );
        let manual_snap = machine.snapshot(Some("1.2.0+5"), None, 10_000);
        assert_eq!(manual_snap.phase, UpdatePhase::Available);
        assert!(manual_snap.available.is_some());
        assert!(!manual_snap.show_banner);

        machine.mark_skipped();
        let skipped_snap = machine.snapshot(Some("1.2.0+5"), None, 10_500);
        assert_eq!(skipped_snap.phase, UpdatePhase::Idle);
        assert!(skipped_snap.available.is_none());
        assert!(!skipped_snap.show_banner);

        // Auto check keeps skipped version hidden but shows a newer release.
        assert!(machine.begin_check(false));
        machine.apply_manifest(
            manifest_for("1.2.0", 5),
            UpdateTarget::MacosArm64,
            11_000,
            false,
        );
        assert!(!machine.should_show_banner(Some("1.2.0+5"), None, 11_000));

        assert!(machine.begin_check(false));
        machine.apply_manifest(
            manifest_for("1.3.0", 6),
            UpdateTarget::MacosArm64,
            12_000,
            false,
        );
        assert!(machine.should_show_banner(Some("1.2.0+5"), None, 12_000));

        machine.mark_reminded_later();
        let reminded_snap = machine.snapshot(None, Some(20_000), 12_500);
        assert_eq!(reminded_snap.phase, UpdatePhase::Idle);
        assert!(reminded_snap.available.is_none());
        assert!(!reminded_snap.show_banner);
    }
}
