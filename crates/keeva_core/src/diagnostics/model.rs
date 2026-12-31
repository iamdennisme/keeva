//! Redacted diagnostic event schema, status projections, and error mappers.

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::{
    FileError, FileIdentity, KdfKind, KeychainError, OpenError, ReadError, SystemErrorDetail,
};

pub const DIAGNOSTICS_DIR_NAME: &str = "diagnostics";
pub const DIAGNOSTICS_FILE_NAME: &str = "diagnostics.jsonl";
pub const MAX_DIAGNOSTIC_FILE_BYTES: usize = 2 * 1024 * 1024;
pub const MAX_DIAGNOSTIC_FILES: usize = 3;
pub const DIAGNOSTIC_EXPORT_SUGGESTED_NAME: &str = "keeva-diagnostics.jsonl";
pub const DIAGNOSTIC_EXPORT_EXTENSION: &str = "jsonl";
const MAX_UTC_OFFSET_SECS: i64 = 18 * 3600;

/// Formats a local-time default filename `keeva-diagnostics-YYYYMMDD-HHMMSS.jsonl`
/// using pure-integer Gregorian conversion (Howard Hinnant's civil-from-days algorithm).
/// Falls back to [`DIAGNOSTIC_EXPORT_SUGGESTED_NAME`] when the timestamp or offset is out of range.
pub fn diagnostic_export_suggested_name(wall_ms: u64, utc_offset_secs: i32) -> String {
    let Some((year, month, day, hour, minute, second)) =
        local_datetime_components(wall_ms, utc_offset_secs)
    else {
        return DIAGNOSTIC_EXPORT_SUGGESTED_NAME.to_owned();
    };
    format!("keeva-diagnostics-{year:04}{month:02}{day:02}-{hour:02}{minute:02}{second:02}.jsonl")
}

fn local_datetime_components(
    wall_ms: u64,
    utc_offset_secs: i32,
) -> Option<(i64, u32, u32, u32, u32, u32)> {
    let offset = i64::from(utc_offset_secs);
    if !(-MAX_UTC_OFFSET_SECS..=MAX_UTC_OFFSET_SECS).contains(&offset) {
        return None;
    }
    let utc_secs = i64::try_from(wall_ms / 1000).ok()?;
    let local_secs = utc_secs.checked_add(offset)?;
    let days = local_secs.div_euclid(86_400);
    let secs_of_day = local_secs.rem_euclid(86_400) as u32;
    let (year, month, day) = civil_from_days(days)?;
    if !(0..=9999).contains(&year) {
        return None;
    }
    let hour = secs_of_day / 3600;
    let minute = (secs_of_day % 3600) / 60;
    let second = secs_of_day % 60;
    Some((year, month, day, hour, minute, second))
}

fn civil_from_days(days: i64) -> Option<(i64, u32, u32)> {
    let z = days.checked_add(719_468)?;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = (yoe as i64)
        .checked_add(era.checked_mul(400)?)?
        .checked_add(i64::from(m <= 2))?;
    Some((y, m as u32, d as u32))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum DiagnosticLevel {
    INFO,
    WARN,
    ERROR,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DiagnosticOp {
    StartupRestore,
    OpenVault,
    RetryVault,
    ReauthorizeVault,
    ReloadVault,
    ChooseKeyFile,
    CreateVault,
    UnlockPassword,
    UnlockQuick,
    QuickUnlockEnroll,
    QuickUnlockDisable,
    Lock,
    CloseWindow,
    Quit,
    SafeSave,
    ClipboardWrite,
    ClipboardClear,
    AttachmentExport,
    VaultImport,
    VaultExport,
    SettingsSave,
    DiagnosticExport,
    DiagnosticClear,
    RemoteRefresh,
    ConnectionStore,
    AutofillExtension,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DiagnosticStage {
    Request,
    ReferenceResolve,
    FileRead,
    IdentityCheck,
    PreflightSize,
    PreflightHeader,
    PreflightVersion,
    PreflightKdf,
    Preflight,
    SystemPick,
    DeviceAuth,
    RustVerify,
    ExclusiveCreate,
    Readback,
    DraftDecision,
    WaitSave,
    Revoke,
    LateReceipt,
    FinalAllow,
    PrewriteCheck,
    ExternalModification,
    AtomicReplace,
    PostUncertainCheck,
    OsOutcome,
    RustDecision,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DiagnosticOutcome {
    Started,
    Succeeded,
    Failed,
    Cancelled,
    Blocked,
    Revoked,
    Skipped,
    ConfirmRequired,
    Waiting,
    Allowed,
    Uncertain,
    Unresolved,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DiagnosticReason {
    NotFound,
    PermissionDenied,
    AlreadyExists,
    TooLarge,
    InvalidReference,
    Unsupported,
    Io,
    OutcomeUncertain,
    Unexpected,
    KeychainCancelled,
    KeychainNotForeground,
    KeychainNotFound,
    KeychainUnavailable,
    KeychainFailed,
    QuickUnlockInvalidated,
    QuickUnlockUnavailable,
    IdentityMissing,
    IdentityMismatch,
    NotKdbx,
    UnsupportedVersion,
    ResourceLimit,
    Corrupted,
    WrongPassword,
    InvalidKeyFile,
    EmptyPassword,
    PasswordTooLong,
    ExternalModification,
    Conflict,
    ReadbackUnavailable,
    UncertainOriginal,
    UncertainCandidate,
    StaleSession,
    Busy,
    RecentSaveFailed,
    RecentCorrupted,
    SaveBlocked,
    WriteRestricted,
    SaveFailed,
    LockManual,
    LockIdle,
    LockScreenLocked,
    LockSleep,
    LockSwitched,
    CloseWindow,
    CloseProcess,
    DecisionContinue,
    DecisionDiscard,
    DecisionSave,
    ClipboardTokenChanged,
    ClipboardWriteFailed,
    ClipboardClearFailed,
    ClipboardTimeout,
    Superseded,
    NoLogs,
    SettingColorStyle,
    SettingAppearanceMode,
    SettingAppLanguage,
    SettingSurfaceMaterial,
    SettingIconPack,
    SettingUnlockLanding,
    SettingIdleTimeout,
    SettingLockOnScreenSleep,
    SettingClipboardTimeout,
    SettingDiagnosticLogging,
    AuthExpired,
    NetworkUnavailable,
    TlsFailed,
    InvalidResponse,
    RemoteRetryUnauthorized,
    SettingAutoCheckUpdates,
    SettingDropbox,
    SettingOneDrive,
    AutofillIdentityUnreadable,
    AutofillReset,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(deny_unknown_fields)]
pub struct DiagnosticMeta {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kdbx_minor: Option<u16>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kdf: Option<KdfKind>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub quick: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub has_key_file: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub writable: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub can_save: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub http_status: Option<u16>,
}

impl DiagnosticMeta {
    pub(super) fn is_empty(&self) -> bool {
        self.kdbx_minor.is_none()
            && self.kdf.is_none()
            && self.quick.is_none()
            && self.has_key_file.is_none()
            && self.writable.is_none()
            && self.can_save.is_none()
            && self.http_status.is_none()
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DiagnosticRecord {
    pub ts_ms: u64,
    pub level: DiagnosticLevel,
    pub op: DiagnosticOp,
    pub stage: DiagnosticStage,
    pub outcome: DiagnosticOutcome,
    pub op_id: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub vault_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub related_op_id: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub identity_fingerprint: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub system_error: Option<SystemErrorDetail>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reason: Option<DiagnosticReason>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub meta: Option<DiagnosticMeta>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticClearError {
    Busy,
    Unavailable,
    Io,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticExportError {
    NoLogs,
    Busy,
    Unavailable,
    File(FileError),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticExportOutcome {
    Succeeded,
    Cancelled,
    OutcomeUncertain,
    Failed(DiagnosticExportError),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DiagnosticStatus {
    pub enabled: bool,
    pub has_logs: Option<bool>,
    pub clearing: bool,
    pub export_in_progress: bool,
    pub can_export: bool,
    pub can_clear: bool,
    pub last_export: Option<DiagnosticExportOutcome>,
}

pub(crate) struct DiagnosticEvent {
    pub level: DiagnosticLevel,
    pub op: DiagnosticOp,
    pub stage: DiagnosticStage,
    pub outcome: DiagnosticOutcome,
    pub op_id: u64,
    pub vault_id: Option<String>,
    pub related_op_id: Option<u64>,
    pub identity_fingerprint: Option<String>,
    pub system_error: Option<SystemErrorDetail>,
    pub reason: Option<DiagnosticReason>,
    pub meta: Option<DiagnosticMeta>,
}

impl DiagnosticEvent {
    pub(crate) fn new(
        level: DiagnosticLevel,
        op: DiagnosticOp,
        stage: DiagnosticStage,
        outcome: DiagnosticOutcome,
        op_id: u64,
    ) -> Self {
        Self {
            level,
            op,
            stage,
            outcome,
            op_id,
            vault_id: None,
            related_op_id: None,
            identity_fingerprint: None,
            system_error: None,
            reason: None,
            meta: None,
        }
    }

    pub(crate) fn vault(mut self, vault_id: Option<String>) -> Self {
        self.vault_id = vault_id.filter(|id| !id.is_empty());
        self
    }

    pub(crate) fn related_op(mut self, related_op_id: Option<u64>) -> Self {
        self.related_op_id = related_op_id;
        self
    }

    pub(crate) fn fingerprint(mut self, fingerprint: Option<String>) -> Self {
        self.identity_fingerprint = fingerprint;
        self
    }

    pub(crate) fn system_error(mut self, system_error: Option<SystemErrorDetail>) -> Self {
        self.system_error = system_error;
        self
    }

    pub(crate) fn reason(mut self, reason: Option<DiagnosticReason>) -> Self {
        self.reason = reason;
        self
    }

    pub(crate) fn meta(mut self, meta: DiagnosticMeta) -> Self {
        self.meta = (!meta.is_empty()).then_some(meta);
        self
    }
}

/// Computes the 8-lowercase-hex-char diagnostic fingerprint for a file identity.
/// Diagnostic-only; never used for authorization or file-equivalence checks.
pub(crate) fn identity_fingerprint(identity: &FileIdentity) -> Option<String> {
    if identity.scope.is_empty() && identity.value.is_empty() {
        return None;
    }
    let mut hasher = Sha256::new();
    hasher.update(identity.scope.as_bytes());
    hasher.update(b"\0");
    hasher.update(identity.value.as_bytes());
    let digest = hasher.finalize();
    Some(hex::encode(&digest[..4]))
}

pub(crate) const fn reason_from_file_error(error: FileError) -> DiagnosticReason {
    match error {
        FileError::NotFound => DiagnosticReason::NotFound,
        FileError::PermissionDenied => DiagnosticReason::PermissionDenied,
        FileError::AlreadyExists => DiagnosticReason::AlreadyExists,
        FileError::TooLarge => DiagnosticReason::TooLarge,
        FileError::InvalidReference => DiagnosticReason::InvalidReference,
        FileError::Unsupported => DiagnosticReason::Unsupported,
        FileError::Io => DiagnosticReason::Io,
        FileError::OutcomeUncertain => DiagnosticReason::OutcomeUncertain,
        FileError::Unexpected => DiagnosticReason::Unexpected,
    }
}

pub(crate) const fn reason_from_keychain_error(error: KeychainError) -> DiagnosticReason {
    match error {
        KeychainError::Cancelled => DiagnosticReason::KeychainCancelled,
        KeychainError::NotForeground => DiagnosticReason::KeychainNotForeground,
        KeychainError::NotFound => DiagnosticReason::KeychainNotFound,
        KeychainError::Unavailable => DiagnosticReason::KeychainUnavailable,
        KeychainError::Failed => DiagnosticReason::KeychainFailed,
    }
}

pub(crate) const fn reason_from_read_error(error: ReadError) -> DiagnosticReason {
    match error {
        ReadError::TooLarge => DiagnosticReason::TooLarge,
        ReadError::PasswordTooLong => DiagnosticReason::PasswordTooLong,
        ReadError::NotKdbx => DiagnosticReason::NotKdbx,
        ReadError::UnsupportedVersion => DiagnosticReason::UnsupportedVersion,
        ReadError::ResourceLimit => DiagnosticReason::ResourceLimit,
        ReadError::WrongPassword => DiagnosticReason::WrongPassword,
        ReadError::InvalidKeyFile => DiagnosticReason::InvalidKeyFile,
        ReadError::Corrupted => DiagnosticReason::Corrupted,
    }
}

pub(crate) const fn reason_from_open_error(error: OpenError) -> DiagnosticReason {
    match error {
        OpenError::Read(read) => reason_from_read_error(read),
        OpenError::NotFound => DiagnosticReason::NotFound,
        OpenError::PermissionDenied => DiagnosticReason::PermissionDenied,
        OpenError::Io => DiagnosticReason::Io,
        OpenError::StaleSession => DiagnosticReason::StaleSession,
        OpenError::Busy => DiagnosticReason::Busy,
        OpenError::NoSuchItem | OpenError::InvalidWebsite => DiagnosticReason::Unsupported,
        OpenError::EmptyPassword => DiagnosticReason::EmptyPassword,
        OpenError::AlreadyExists => DiagnosticReason::AlreadyExists,
        OpenError::Unsupported => DiagnosticReason::Unsupported,
        OpenError::TooLarge => DiagnosticReason::TooLarge,
        OpenError::OutcomeUncertain => DiagnosticReason::OutcomeUncertain,
        OpenError::NetworkUnavailable => DiagnosticReason::NetworkUnavailable,
        OpenError::TlsFailed => DiagnosticReason::TlsFailed,
        OpenError::InvalidResponse => DiagnosticReason::InvalidResponse,
    }
}

pub(crate) const fn reason_from_remote_error(
    error: crate::remote::RemoteError,
) -> DiagnosticReason {
    use crate::remote::RemoteError;
    match error {
        RemoteError::AuthExpired => DiagnosticReason::AuthExpired,
        RemoteError::NetworkUnavailable => DiagnosticReason::NetworkUnavailable,
        RemoteError::TlsFailed => DiagnosticReason::TlsFailed,
        RemoteError::TooLarge => DiagnosticReason::TooLarge,
        RemoteError::NotFound => DiagnosticReason::NotFound,
        RemoteError::Busy => DiagnosticReason::Busy,
        RemoteError::Keychain => DiagnosticReason::KeychainFailed,
        RemoteError::Storage => DiagnosticReason::Io,
        RemoteError::InvalidResponse
        | RemoteError::InvalidUrl
        | RemoteError::InvalidPath
        | RemoteError::InvalidConnection
        | RemoteError::InsecureTransport => DiagnosticReason::InvalidResponse,
        RemoteError::NotStarted => DiagnosticReason::StaleSession,
        RemoteError::Unsupported
        | RemoteError::DropboxNotConfigured
        | RemoteError::OneDriveNotConfigured => DiagnosticReason::Unsupported,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn diagnostic_export_suggested_name_formats_local_timestamps_and_fallbacks() {
        assert_eq!(
            diagnostic_export_suggested_name(0, 0),
            "keeva-diagnostics-19700101-000000.jsonl"
        );
        // 2026-04-05 16:00:00Z at +08:00 crosses into 2026-04-06 00:00:00.
        assert_eq!(
            diagnostic_export_suggested_name(1_775_404_800_000, 8 * 3600),
            "keeva-diagnostics-20260406-000000.jsonl"
        );
        // 2025-12-31 16:30:45Z at +08:00 crosses into 2026-01-01 00:30:45.
        assert_eq!(
            diagnostic_export_suggested_name(1_767_198_645_999, 8 * 3600),
            "keeva-diagnostics-20260101-003045.jsonl"
        );
        // 2026-04-06 04:59:59Z at -05:00 crosses back into 2026-04-05 23:59:59.
        assert_eq!(
            diagnostic_export_suggested_name(1_775_451_599_000, -5 * 3600),
            "keeva-diagnostics-20260405-235959.jsonl"
        );
        // Leap day 2024-02-29 12:34:56Z.
        assert_eq!(
            diagnostic_export_suggested_name(1_709_210_096_000, 0),
            "keeva-diagnostics-20240229-123456.jsonl"
        );
        // Crossing into leap day from 2024-02-28 23:30:00Z at +01:00.
        assert_eq!(
            diagnostic_export_suggested_name(1_709_163_000_000, 3600),
            "keeva-diagnostics-20240229-003000.jsonl"
        );
        // Out-of-range year and timestamp fall back to the default filename.
        assert_eq!(
            diagnostic_export_suggested_name(u64::MAX, 0),
            DIAGNOSTIC_EXPORT_SUGGESTED_NAME
        );
        assert_eq!(
            diagnostic_export_suggested_name(253_402_300_800_000, 0),
            DIAGNOSTIC_EXPORT_SUGGESTED_NAME
        );
        // Out-of-range UTC offsets fall back to the default filename.
        assert_eq!(
            diagnostic_export_suggested_name(1_709_210_096_000, 18 * 3600 + 1),
            DIAGNOSTIC_EXPORT_SUGGESTED_NAME
        );
        assert_eq!(
            diagnostic_export_suggested_name(1_709_210_096_000, -18 * 3600 - 1),
            DIAGNOSTIC_EXPORT_SUGGESTED_NAME
        );
        assert_eq!(
            diagnostic_export_suggested_name(1_709_210_096_000, i32::MAX),
            DIAGNOSTIC_EXPORT_SUGGESTED_NAME
        );
        assert_eq!(
            diagnostic_export_suggested_name(1_709_210_096_000, i32::MIN),
            DIAGNOSTIC_EXPORT_SUGGESTED_NAME
        );
    }
}
