//! Keeva 业务核心：规则、会话、epoch/generation 撤销。
//! 使用 keepass-rs 模型。加密候选只接受能验证无损往返的内容。

#![forbid(unsafe_code)]

pub const APP_VERSION: &str = env!("APP_VERSION");
pub const APP_BUILD_NUMBER_STR: &str = env!("APP_BUILD_NUMBER");

pub fn app_build_number() -> u64 {
    APP_BUILD_NUMBER_STR
        .parse::<u64>()
        .expect("APP_BUILD_NUMBER emitted by build.rs must be a valid u64")
}

pub mod autofill;
pub mod backup;
pub use autofill::autotype::{
    AUTOTYPE_SESSION_TTL_MS, AutoTypeCandidateView, AutoTypeMatchLevel, AutoTypePhase,
    AutoTypeSettings, AutoTypeTriggerResult, AutoTypeView, DEFAULT_AUTOTYPE_SEQUENCE,
    DesktopWindowTarget, MAX_AUTOTYPE_STEPS, MAX_AUTOTYPE_TOTAL_DELAY_MS, SequenceError,
    expand_sequence, is_own_desktop_window, wildcard_match,
};
pub use autofill::credential_save::{
    CapturedCredential, CredentialCaptureKind, CredentialMatchLevel, CredentialSaveConfirm,
    CredentialSaveEntryView, CredentialSaveError, CredentialSaveMode, CredentialSavePhase,
    CredentialSaveTarget, CredentialSaveView, CredentialSource, SYSTEM_CREDENTIAL_SAVE_TTL_MS,
    SystemCredentialBeginCreateStatus, SystemCredentialCaptureResult,
};
pub use autofill::policy::{
    BUILTIN_AUTOTYPE_DISABLED_ID, BUILTIN_EXACT_HOST_ID, BUILTIN_FULL_URL_ID, BUILTIN_STANDARD_ID,
    BUILTIN_TWO_STEP_ID, BUILTIN_WITH_TOTP_ID, FillPolicy, FillPolicyImpact, GroupFillPolicyView,
    InheritedFillPolicy, PolicyAssignment, UrlMatchMode,
};
pub use autofill::system::{
    OWN_ANDROID_PACKAGE, PRIVILEGED_ANDROID_BROWSERS_JSON, SystemAssistNode, SystemAssistSaveSpec,
    SystemFieldHint, SystemFillCandidate, SystemFillConfirmedRelease, SystemFillFieldSet,
    SystemFillMatchLevel, SystemFillQuery, SystemFillQueryResult, SystemFillRelease,
    SystemFillReleaseError, SystemFillTarget, SystemParsedAssistForm, SystemRawOriginQuery,
    classify_assist_form,
};
pub use autofill::web_passkey::{WebPasskeyCreatePhase, WebPasskeyCreateView};
pub use autofill::web_totp::{
    WebTotpBindConfirm, WebTotpBindEntry, WebTotpBindError, WebTotpBindPhase, WebTotpBindTarget,
    WebTotpBindView, WebTotpMatchLevel,
};
mod clock;
pub use clock::{Clock, SystemClock};
pub mod http;
pub use http::{HttpError, HttpHeader, HttpMethod, HttpRequest, HttpResponse, TransportPolicy};
pub mod passkey;
pub use autofill::passkey_session::{
    PasskeyAssertCandidate, PasskeyAssertQueryResult, PasskeyAssertSignOutcome,
    PasskeyBeginCreateStatus, PasskeyBlockReason, PasskeyCreateCandidate, PasskeyCreateConfirm,
    PasskeyCreatePreview, PasskeyCreateTarget, PasskeyRequestContext, PasskeySessionError,
};
pub use passkey::{PasskeyCallerOrigin, PasskeyError, PasskeyMatch, PasskeyRecord, PasskeySummary};
pub mod connections;
#[path = "generator.rs"]
mod credential_generator;
mod diagnostics;
mod kdbx;
mod psl;
mod recent;
pub mod remote;
pub mod secure_envelope;
mod session;
mod settings;
mod strength;
mod template;
pub mod totp;
pub mod transfer;
pub mod update;
mod url;
mod view;

pub use backup::{
    BackupError, BackupFailureReason, BackupPersistedStatus, BackupStatusKind, BackupStore,
    BackupTarget, BackupTargetKind, VaultBackupRecord, VaultBackupSummary,
};
pub use connections::OAuthProviderKind;
pub use diagnostics::{
    DIAGNOSTICS_DIR_NAME, DIAGNOSTICS_FILE_NAME, DiagnosticClearError, DiagnosticExportError,
    DiagnosticExportOutcome, DiagnosticLevel, DiagnosticOp, DiagnosticOutcome, DiagnosticReason,
    DiagnosticRecord, DiagnosticStage, DiagnosticStatus, MAX_DIAGNOSTIC_FILES,
};
pub use kdbx::writer::vault_settings::{
    format_history_count, format_history_size_mib, parse_history_count, parse_history_size_mib,
};
pub use kdbx::{
    InnerCipherKind, KdbxVersion, KdfKind, KdfUpgradePolicy, MAX_DATABASE_BYTES,
    MAX_PASSWORD_BYTES, MIGRATION_STEPS, MigratedVault, MigrationError, MigrationOptions,
    MigrationReport, MigrationStepRecord, MigrationStepSpec, ReadError, VersionCapability,
    classify_version, inspect_header, inspect_kdf, inspect_version, migrate_with_password,
    plan_steps, plan_steps_in, read,
};
pub use keeva_platform::{
    BiometricMethod, ClipboardClearResult, CloseScope, CreatedFile, Effect, FileError,
    FileIdentity, FileRead, FileSelection, GlobalHotkey, HOTKEY_MOD_ALT, HOTKEY_MOD_CTRL,
    HOTKEY_MOD_MASK, HOTKEY_MOD_META, HOTKEY_MOD_SHIFT, HotkeyKey, ImageReadError,
    InputInjectionCapability, InputInjectionError, InputKey, InputStep, InstallPackageError,
    InstallPackageOutcome, KeychainError, KeychainInteraction, KeychainPolicy, LocalIpcEvent,
    Outcome, PackageKind, SaveGrant, SystemErrorDetail, SystemErrorDomain, SystemEvent, Token,
    WebAuthError,
};
pub use recent::UnavailableReason;
pub use remote::dropbox::{
    LOOPBACK_CALLBACK_SCHEME as DROPBOX_LOOPBACK_CALLBACK_SCHEME,
    LOOPBACK_REDIRECT_URI as DROPBOX_LOOPBACK_REDIRECT_URI, REDIRECT_URI as DROPBOX_REDIRECT_URI,
};
pub use remote::{
    ConnectionSummary, CoreConfig, OAuthSecret, ONEDRIVE_CALLBACK_SCHEME,
    ONEDRIVE_LOOPBACK_CALLBACK_SCHEME, ONEDRIVE_LOOPBACK_REDIRECT_URI, ONEDRIVE_REDIRECT_URI,
    RemoteError, RemoteVersion, SourceSelection, VaultSource, VaultSourceKind,
};
pub use session::access::{
    AccessAction, AccessActionKind, AccessIntent, AccessIssue, AccessIssueKind, AccessPhase,
    AccessRecovery, AccessView, RecoveryAction, RecoveryActionKind, VaultSummary,
};
pub use session::close::{
    CloseCoordinationKind, CloseCoordinationStep, TERMINATION_STEP_TIMEOUT_MS,
};
pub use session::draft::{
    DraftAutoType, DraftAutoTypeAssociation, DropContext, DropTotpTarget, TemplateFieldKind,
};
pub use session::generator::{CharacterClass, CharacterClasses};
pub use session::menu::{MenuItemAction, StatusAction, StatusProjection, StatusTitleKind};
pub use session::transfer::{
    ExportPhase, ImportPhase, TransferApiError, TransferFailure, TransferStatus,
};
pub use session::workspace::DraftGroup;
pub use session::{
    AUTO_QUICK_POST_BUSY_COOLDOWN_MS, ClipboardCopyInfo, ClipboardField, ClipboardSource, Core,
    CreateDestination, CreateKeyFileMode, CreateValidationError, CreatedKeyFileState,
    DEFAULT_CLIPBOARD_MS, DROPBOX_WEB_AUTH_TIMEOUT_MS, DropboxAppKeyBlockReason, Event,
    HttpTaskSpec, LockReason, MigrationOffer, OAUTH_WEB_AUTH_TIMEOUT_MS, OAuthClientIdBlockReason,
    OpenError, PreparedMigration, QuickUnlockError, RelocateError, RelocateOutcome,
    RelocateTransaction, RemoteSubmitError, RemoteSubmitKind, RemoteSubmitNavigation,
    RemoteSubmitOutcome, Reply, SettingsProjection, UnlockPresentation, WindowVisibility,
    app_data_dir_from_support, remote_error_for_unavailable, suggested_migrated_file_name,
    validate_create_vault_input,
};
pub use session::{DropboxRedirectKind, OAuthRedirectKind};
pub use session::{close, draft, generator, menu, save, structure, workspace, workspace_media};
pub use settings::{
    AppLanguage, AppSettings, AppearanceMode, ClipboardTimeout, ColorStyle, DropboxSupportError,
    IconPack, IdleTimeout, OAuthSupportError, SettingsSnapshot, StableSection, SurfaceMaterial,
    UnlockLanding,
};
pub use strength::{Strength, password_strength};
pub use totp::qr::probe_luma_qr_presence;
pub use transfer::{
    AnomalyKind, ExportAudit, ExportFormat, FieldAnomaly, ImportAppliedSummary, ImportBlockReason,
    ImportDestination, ImportOptions, ImportPreview, RawAttachment, RawImportSource, RawNamedField,
    RawRecord, RawValue, ResolvedCustomField, ResolvedEntry, ResolvedGroup, ResolvedImportPlan,
    SlotId, SourceKind, SourceSlot, StagedSlotView, TargetSlot, TransferError, UnimportableReason,
};
pub use url::is_safe_external_url;
pub use view::{EntryDetail, EntryGlyphKind, FieldRole, FieldView, GroupNode, RemoveMenuKind};
pub use zeroize::Zeroizing;

pub(crate) fn write_json(
    storage: &dyn keeva_platform::AppStorage,
    key: &str,
    value: &impl serde::Serialize,
) -> std::io::Result<()> {
    let data = serde_json::to_vec_pretty(value).map_err(std::io::Error::other)?;
    storage
        .write_atomic(key, &data)
        .map_err(keeva_platform::AppStorageWriteError::into_io)
}

#[cfg(test)]
mod version_tests {
    use super::*;

    #[test]
    fn app_version_and_build_number_come_from_pubspec() {
        let pubspec_path =
            std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/pubspec.yaml");
        let content = std::fs::read_to_string(&pubspec_path).expect("read app/pubspec.yaml");
        let raw = content
            .lines()
            .find_map(|line| {
                line.strip_prefix("version")
                    .and_then(|rest| rest.trim_start_matches([' ', '\t']).strip_prefix(':'))
            })
            .expect("top-level version line in app/pubspec.yaml");
        let value = raw.split('#').next().unwrap_or("").trim();
        let (expected_version, expected_build_str) = value
            .split_once('+')
            .expect("version: X.Y.Z+B in app/pubspec.yaml");
        let expected_build: u64 = expected_build_str
            .trim()
            .parse()
            .expect("numeric build number");
        assert_eq!(APP_VERSION, expected_version.trim());
        assert_eq!(APP_BUILD_NUMBER_STR, expected_build_str.trim());
        assert_eq!(app_build_number(), expected_build);
    }
}
