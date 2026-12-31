//! 工作区、新建库和应用偏好接口。只暴露 facade 自有的视图类型。

use super::session::core;
use super::ui::{
    ClipboardCopyOutcomeView, clipboard_copy_outcome_from_events, dispatch_reply_events,
    dispatch_reply_wait_events,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RemoveMenuKindView {
    MoveToRecycle,
    DeletePermanently,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EntryGlyphKindView {
    Key,
    Note,
    Card,
    Identity,
    Terminal,
    Wifi,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FieldRoleView {
    Title,
    Username,
    Password,
    Url,
    Notes,
    Custom,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GroupNodeView {
    pub id: String,
    pub name: String,
    pub children: Vec<GroupNodeView>,
    pub entry_count: u32,
    pub remove_menu: RemoveMenuKindView,
}

/// 受保护字段的 value 为 None；需要时调用 reveal_field。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FieldViewDto {
    pub key: String,
    pub role: FieldRoleView,
    pub protected: bool,
    pub value: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PasskeySummaryView {
    pub rp_id: String,
    pub username: String,
    pub user_display_name: Option<String>,
    pub credential_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EntryDetailView {
    pub id: String,
    pub fields: Vec<FieldViewDto>,
    pub tags: Vec<String>,
    pub notes: Option<String>,
    pub passkey: Option<PasskeySummaryView>,
    pub totp_only: bool,
    pub created_at: Option<i64>,
    pub modified_at: Option<i64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UnavailableReasonView {
    NotFound,
    PermissionDenied,
    Unreadable,
    AuthExpired,
    NetworkUnavailable,
}

/// 主密码强度：score 0（极弱）到 4（很强）。
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct StrengthView {
    pub score: u8,
    pub guesses_log10: f64,
}

/// 评估新主密码强度（新建库强度条）。不保存密码。
#[flutter_rust_bridge::frb(sync)]
pub fn password_strength(password: String) -> StrengthView {
    let password = keeva_core::Zeroizing::new(password);
    let s = keeva_core::password_strength(&password);
    StrengthView {
        score: s.score,
        guesses_log10: s.guesses_log10,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ColorStyleView {
    Ocean,
    Violet,
    Emerald,
    Terracotta,
    Amber,
    Berry,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AppearanceModeView {
    System,
    Light,
    Dark,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AppLanguageView {
    System,
    En,
    ZhHans,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SurfaceMaterialView {
    Liquid,
    Standard,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IconPackView {
    Mingcute,
    Solar,
    Phosphor,
    Hugeicons,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UnlockLandingView {
    All,
    Totp,
    LastSection,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IdleTimeoutView {
    OneMinute,
    FiveMinutes,
    FifteenMinutes,
    ThirtyMinutes,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClipboardTimeoutView {
    FifteenSeconds,
    ThirtySeconds,
    OneMinute,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OAuthClientIdBlockReasonView {
    ActiveVault,
    Unavailable,
}

#[derive(Clone, PartialEq, Eq)]
pub struct SettingsProjectionView {
    pub color_style: ColorStyleView,
    pub appearance_mode: AppearanceModeView,
    pub app_language: AppLanguageView,
    pub surface_material: SurfaceMaterialView,
    pub icon_pack: IconPackView,
    pub unlock_landing: UnlockLandingView,
    pub idle_timeout: IdleTimeoutView,
    pub lock_on_screen_sleep: bool,
    pub clipboard_timeout: ClipboardTimeoutView,
    pub diagnostic_logging_enabled: bool,
    pub auto_check_updates: bool,
    pub dropbox_enabled: bool,
    pub has_builtin_dropbox_app_key: bool,
    pub custom_dropbox_app_key: Option<String>,
    pub can_change_dropbox_app_key: bool,
    pub dropbox_app_key_block_reason: Option<OAuthClientIdBlockReasonView>,
    pub can_reset_dropbox_app_key: bool,
    pub onedrive_enabled: bool,
    pub has_builtin_onedrive_client_id: bool,
    pub custom_onedrive_client_id: Option<String>,
    pub can_change_onedrive_client_id: bool,
    pub onedrive_client_id_block_reason: Option<OAuthClientIdBlockReasonView>,
    pub can_reset_onedrive_client_id: bool,
    pub quick_unlock_configured: bool,
    pub can_toggle_quick_unlock: bool,
}

impl std::fmt::Debug for SettingsProjectionView {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SettingsProjectionView")
            .field("color_style", &self.color_style)
            .field("appearance_mode", &self.appearance_mode)
            .field("app_language", &self.app_language)
            .field("surface_material", &self.surface_material)
            .field("icon_pack", &self.icon_pack)
            .field("unlock_landing", &self.unlock_landing)
            .field("idle_timeout", &self.idle_timeout)
            .field("lock_on_screen_sleep", &self.lock_on_screen_sleep)
            .field("clipboard_timeout", &self.clipboard_timeout)
            .field(
                "diagnostic_logging_enabled",
                &self.diagnostic_logging_enabled,
            )
            .field("auto_check_updates", &self.auto_check_updates)
            .field("dropbox_enabled", &self.dropbox_enabled)
            .field(
                "has_builtin_dropbox_app_key",
                &self.has_builtin_dropbox_app_key,
            )
            .field(
                "has_custom_dropbox_app_key",
                &self.custom_dropbox_app_key.is_some(),
            )
            .field(
                "can_change_dropbox_app_key",
                &self.can_change_dropbox_app_key,
            )
            .field(
                "dropbox_app_key_block_reason",
                &self.dropbox_app_key_block_reason,
            )
            .field("can_reset_dropbox_app_key", &self.can_reset_dropbox_app_key)
            .field("onedrive_enabled", &self.onedrive_enabled)
            .field(
                "has_builtin_onedrive_client_id",
                &self.has_builtin_onedrive_client_id,
            )
            .field(
                "has_custom_onedrive_client_id",
                &self.custom_onedrive_client_id.is_some(),
            )
            .field(
                "can_change_onedrive_client_id",
                &self.can_change_onedrive_client_id,
            )
            .field(
                "onedrive_client_id_block_reason",
                &self.onedrive_client_id_block_reason,
            )
            .field(
                "can_reset_onedrive_client_id",
                &self.can_reset_onedrive_client_id,
            )
            .field("quick_unlock_configured", &self.quick_unlock_configured)
            .field("can_toggle_quick_unlock", &self.can_toggle_quick_unlock)
            .finish_non_exhaustive()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OAuthRedirectKindView {
    CustomScheme,
    Loopback,
}

impl From<keeva_core::OAuthRedirectKind> for OAuthRedirectKindView {
    fn from(kind: keeva_core::OAuthRedirectKind) -> Self {
        match kind {
            keeva_core::OAuthRedirectKind::CustomScheme => Self::CustomScheme,
            keeva_core::OAuthRedirectKind::Loopback => Self::Loopback,
        }
    }
}

impl From<OAuthRedirectKindView> for keeva_core::OAuthRedirectKind {
    fn from(kind: OAuthRedirectKindView) -> Self {
        match kind {
            OAuthRedirectKindView::CustomScheme => Self::CustomScheme,
            OAuthRedirectKindView::Loopback => Self::Loopback,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OAuthRedirectUriView {
    pub kind: OAuthRedirectKindView,
    pub uri: String,
}

#[flutter_rust_bridge::frb(sync)]
pub fn oauth_redirect_uris(
    provider: super::remote::OAuthProviderKindView,
) -> Vec<OAuthRedirectUriView> {
    let provider: keeva_core::OAuthProviderKind = provider.into();
    keeva_core::OAuthRedirectKind::ALL
        .into_iter()
        .map(|kind| OAuthRedirectUriView {
            kind: kind.into(),
            uri: kind.uri_for(provider).to_owned(),
        })
        .collect()
}

pub fn copy_oauth_redirect_uri(
    provider: super::remote::OAuthProviderKindView,
    kind: OAuthRedirectKindView,
) -> ClipboardCopyOutcomeView {
    clipboard_copy_outcome_from_events(dispatch_reply_wait_events(
        core().copy_oauth_redirect_uri_for(provider.into(), kind.into()),
    ))
}

#[flutter_rust_bridge::frb(sync)]
pub fn settings_projection() -> SettingsProjectionView {
    core().settings_projection().into()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OAuthSupportErrorView {
    InvalidClientId,
    ActiveVault,
    Storage,
}

pub fn set_custom_oauth_client_id(
    provider: super::remote::OAuthProviderKindView,
    client_id: Option<String>,
) -> Result<(), OAuthSupportErrorView> {
    let reply = core()
        .set_custom_oauth_client_id(provider.into(), client_id.as_deref())
        .map_err(OAuthSupportErrorView::from)?;
    let _ = dispatch_reply_wait_events(reply);
    Ok(())
}

/// 修改配色风格并保存。未初始化或保存失败时返回 false，保留原配色。
pub fn set_color_style(style: ColorStyleView) -> bool {
    let ok = core().set_color_style(style.into());
    if ok {
        sync_appearance_side_effects();
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_appearance_mode(mode: AppearanceModeView) -> bool {
    let ok = core().set_appearance_mode(mode.into());
    if ok {
        sync_appearance_side_effects();
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_app_language(language: AppLanguageView) -> bool {
    let ok = core().set_app_language(language.into());
    if ok {
        if let Some(rt) = crate::runtime::HostRuntime::global() {
            rt.refresh_background_status();
        }
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_surface_material(material: SurfaceMaterialView) -> bool {
    let ok = core().set_surface_material(material.into());
    if ok {
        sync_appearance_side_effects();
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_icon_pack(pack: IconPackView) -> bool {
    let ok = core().set_icon_pack(pack.into());
    if ok {
        sync_appearance_side_effects();
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_unlock_landing(landing: UnlockLandingView) -> bool {
    let ok = core().set_unlock_landing(landing.into());
    if ok {
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_idle_timeout(timeout: IdleTimeoutView) -> bool {
    let ok = core().set_idle_timeout(timeout.into());
    if ok {
        let _ = dispatch_reply_events(core().reschedule_settings_timers());
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_lock_on_screen_sleep(enabled: bool) -> bool {
    let ok = core().set_lock_on_screen_sleep(enabled);
    if ok {
        let _ = dispatch_reply_events(core().reschedule_settings_timers());
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

pub fn set_clipboard_timeout(timeout: ClipboardTimeoutView) -> bool {
    let ok = core().set_clipboard_timeout(timeout.into());
    if ok {
        let _ = dispatch_reply_events(core().reschedule_settings_timers());
        super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Settings);
    }
    ok
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RelocateErrorView {
    NotFound,
    Busy,
    InstallDirectory,
    NotWritable,
    SameLocation,
    BackupConflict,
    InvalidPath,
    WriteFailed,
    VerifyFailed,
    HeaderInvalid,
    StorageFailed,
    Remote,
}

impl From<keeva_core::RelocateError> for RelocateErrorView {
    fn from(value: keeva_core::RelocateError) -> Self {
        match value {
            keeva_core::RelocateError::NotFound => Self::NotFound,
            keeva_core::RelocateError::Busy => Self::Busy,
            keeva_core::RelocateError::InstallDirectory => Self::InstallDirectory,
            keeva_core::RelocateError::NotWritable => Self::NotWritable,
            keeva_core::RelocateError::SameLocation => Self::SameLocation,
            keeva_core::RelocateError::BackupConflict => Self::BackupConflict,
            keeva_core::RelocateError::InvalidPath => Self::InvalidPath,
            keeva_core::RelocateError::WriteFailed => Self::WriteFailed,
            keeva_core::RelocateError::VerifyFailed => Self::VerifyFailed,
            keeva_core::RelocateError::HeaderInvalid => Self::HeaderInvalid,
            keeva_core::RelocateError::StorageFailed => Self::StorageFailed,
            keeva_core::RelocateError::Remote(_) => Self::Remote,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RelocateOutcomeView {
    Relocated {
        new_directory: String,
        new_file_name: Option<String>,
    },
    Cancelled,
    Failed {
        error: RelocateErrorView,
    },
}

fn read_source_bytes_for_relocate(
    rt: &crate::runtime::HostRuntime,
    source: &keeva_core::VaultSource,
) -> Result<keeva_core::Zeroizing<Vec<u8>>, RelocateErrorView> {
    match source {
        keeva_core::VaultSource::Local { reference } => rt
            .platform()
            .read_file(reference, keeva_core::MAX_DATABASE_BYTES as u64)
            .map(|read| read.bytes)
            .map_err(|_| RelocateErrorView::NotFound),
        remote @ (keeva_core::VaultSource::WebDav { connection_id, .. }
        | keeva_core::VaultSource::Dropbox { connection_id, .. }
        | keeva_core::VaultSource::OneDrive { connection_id, .. }) => {
            let conn = core()
                .connection_record(connection_id)
                .ok_or(RelocateErrorView::NotFound)?;
            let mut secret = rt
                .keychain_get(
                    &conn.keychain_account,
                    keeva_platform::KeychainInteraction::Silent,
                    None,
                )
                .map_err(|_| RelocateErrorView::Remote)?;
            let mut persist = |account: &str, bytes: &[u8]| {
                rt.keychain_put(
                    account,
                    bytes,
                    keeva_platform::KeychainPolicy::DeviceUnlocked,
                    None,
                )
                .map_err(|f| f.error)
            };
            let clock = keeva_core::SystemClock::default();
            core()
                .execute_relocate_remote_download(
                    &conn,
                    &mut secret,
                    remote,
                    crate::http::transport(),
                    &clock,
                    &mut persist,
                )
                .map(|(bytes, _, _)| bytes)
                .map_err(RelocateErrorView::from)
        }
    }
}

/// Four-step local relocation transaction. Always preserves the original file as backup.
pub fn relocate_vault_local(vault_id: String) -> RelocateOutcomeView {
    let Some(rt) = crate::runtime::HostRuntime::global() else {
        return RelocateOutcomeView::Failed {
            error: RelocateErrorView::StorageFailed,
        };
    };
    let platform = rt.platform();
    let snapshot = match core().vault_relocate_snapshot(&vault_id) {
        Ok(s) => s,
        Err(err) => {
            return RelocateOutcomeView::Failed { error: err.into() };
        }
    };
    let suggested = snapshot
        .file_name
        .clone()
        .or_else(|| snapshot.display_name.clone().map(|n| format!("{n}.kdbx")))
        .unwrap_or_else(|| "Vault.kdbx".into());
    let initial_dir = core().effective_local_vault_dir();
    let grant = match platform.pick_save_file(&suggested, &["kdbx".into()], initial_dir.as_deref())
    {
        Ok(Some(grant)) => grant,
        Ok(None) => return RelocateOutcomeView::Cancelled,
        Err(_) => {
            return RelocateOutcomeView::Failed {
                error: RelocateErrorView::WriteFailed,
            };
        }
    };
    let source_bytes = match read_source_bytes_for_relocate(rt.as_ref(), &snapshot.source) {
        Ok(bytes) => bytes,
        Err(error) => {
            platform.discard_save_grant(&grant.token);
            return RelocateOutcomeView::Failed { error };
        }
    };
    let target_dir = grant.directory.clone().unwrap_or_default();
    let target_name = grant.display_name.clone();
    let provisional_source = keeva_core::VaultSource::Local {
        reference: "pending".into(),
    };
    // Step 1: validate destination (rejects install dir, same location, backup conflict, empty path).
    let mut tx = match keeva_core::RelocateTransaction::prepare(
        &snapshot,
        provisional_source.clone(),
        target_dir.clone(),
        target_name.clone(),
        Some(true),
        core().forbidden_vault_dirs(),
        &source_bytes,
    ) {
        Ok(tx) => tx,
        Err(err) => {
            platform.discard_save_grant(&grant.token);
            return RelocateOutcomeView::Failed { error: err.into() };
        }
    };
    if let Err(err) = core().check_relocate_backup_conflict(
        &vault_id,
        &provisional_source,
        &target_dir,
        target_name.as_deref(),
        grant.destination_identity.as_ref(),
    ) {
        platform.discard_save_grant(&grant.token);
        return RelocateOutcomeView::Failed { error: err.into() };
    }
    // Step 2: write target file exclusively.
    let created = match platform.write_new_file(&grant.token, &source_bytes) {
        Ok(file) => file,
        Err(_) => {
            return RelocateOutcomeView::Failed {
                error: RelocateErrorView::WriteFailed,
            };
        }
    };
    // Step 3: full readback + SHA-256 + KDBX header verification.
    let readback =
        match platform.read_file(&created.reference, keeva_core::MAX_DATABASE_BYTES as u64) {
            Ok(read) => read,
            Err(_) => {
                platform.release_reference(&created.reference);
                return RelocateOutcomeView::Failed {
                    error: RelocateErrorView::VerifyFailed,
                };
            }
        };
    tx.target_source = keeva_core::VaultSource::Local {
        reference: created.reference.clone(),
    };
    tx.target_directory = created.directory.clone().unwrap_or(target_dir);
    tx.target_file_name = created.display_name.clone().or(target_name);
    tx.target_identity = created.identity.clone();
    // Step 4: atomic metadata commit (never deletes original file).
    match core().commit_relocated_vault(tx, &readback.bytes) {
        Ok((outcome, reply)) => {
            let _ = dispatch_reply_events(reply);
            RelocateOutcomeView::Relocated {
                new_directory: outcome.new_directory,
                new_file_name: outcome.new_file_name,
            }
        }
        Err(err) => {
            platform.release_reference(&created.reference);
            RelocateOutcomeView::Failed { error: err.into() }
        }
    }
}

/// Four-step remote relocation transaction. Always preserves the original file as backup.
pub fn relocate_vault_remote(
    vault_id: String,
    connection_id: String,
    folder_path: String,
) -> RelocateOutcomeView {
    let Some(rt) = crate::runtime::HostRuntime::global() else {
        return RelocateOutcomeView::Failed {
            error: RelocateErrorView::StorageFailed,
        };
    };
    let platform = rt.platform();
    let snapshot = match core().vault_relocate_snapshot(&vault_id) {
        Ok(s) => s,
        Err(err) => {
            return RelocateOutcomeView::Failed { error: err.into() };
        }
    };
    let file_name = snapshot
        .file_name
        .clone()
        .or_else(|| snapshot.display_name.clone().map(|n| format!("{n}.kdbx")))
        .unwrap_or_else(|| "Vault.kdbx".into());
    let (_, target_path) =
        match core().validate_remote_relocate_destination(&connection_id, &folder_path, &file_name)
        {
            Ok(pair) => pair,
            Err(err) => {
                return RelocateOutcomeView::Failed { error: err.into() };
            }
        };
    let Some(conn) = core().connection_record(&connection_id) else {
        return RelocateOutcomeView::Failed {
            error: RelocateErrorView::NotFound,
        };
    };
    // Read source bytes before loading destination secret so a same-connection refresh persists first.
    let source_bytes = match read_source_bytes_for_relocate(rt.as_ref(), &snapshot.source) {
        Ok(bytes) => bytes,
        Err(error) => return RelocateOutcomeView::Failed { error },
    };
    let mut secret = match rt.keychain_get(
        &conn.keychain_account,
        keeva_platform::KeychainInteraction::Silent,
        None,
    ) {
        Ok(secret) => secret,
        Err(_) => {
            return RelocateOutcomeView::Failed {
                error: RelocateErrorView::Remote,
            };
        }
    };
    let _ = &platform;
    let provisional_source = match conn.kind {
        keeva_core::connections::ConnectionKind::WebDav => keeva_core::VaultSource::WebDav {
            connection_id: connection_id.clone(),
            remote_path: target_path.clone(),
        },
        keeva_core::connections::ConnectionKind::Dropbox => keeva_core::VaultSource::Dropbox {
            connection_id: connection_id.clone(),
            file_id: "pending".into(),
            path_display: target_path.clone(),
        },
        keeva_core::connections::ConnectionKind::OneDrive => keeva_core::VaultSource::OneDrive {
            connection_id: connection_id.clone(),
            drive_id: conn.onedrive_drive_id().unwrap_or("pending").to_owned(),
            item_id: "pending".into(),
            path_display: target_path.clone(),
        },
    };
    let target_directory = match conn.kind {
        keeva_core::connections::ConnectionKind::Dropbox
        | keeva_core::connections::ConnectionKind::OneDrive
            if folder_path.trim().is_empty() =>
        {
            "/".to_owned()
        }
        _ => folder_path.clone(),
    };
    // Step 1: validate destination.
    let mut tx = match keeva_core::RelocateTransaction::prepare(
        &snapshot,
        provisional_source.clone(),
        target_directory.clone(),
        Some(file_name.clone()),
        Some(true),
        core().forbidden_vault_dirs(),
        &source_bytes,
    ) {
        Ok(tx) => tx,
        Err(err) => {
            return RelocateOutcomeView::Failed { error: err.into() };
        }
    };
    if let Err(err) = core().check_relocate_backup_conflict(
        &vault_id,
        &provisional_source,
        &target_directory,
        Some(&file_name),
        None,
    ) {
        return RelocateOutcomeView::Failed { error: err.into() };
    }
    // Step 2: upload target file via RemoteProvider (1-step or 2-step upload session).
    let clock = keeva_core::SystemClock::default();
    let mut persist = |account: &str, bytes: &[u8]| {
        rt.keychain_put(
            account,
            bytes,
            keeva_platform::KeychainPolicy::DeviceUnlocked,
            None,
        )
        .map_err(|f| f.error)
    };
    let (new_source, created_version, created_identity) = match core()
        .execute_relocate_remote_create(
            &conn,
            &mut secret,
            &target_path,
            source_bytes,
            crate::http::transport(),
            &clock,
            &mut persist,
        ) {
        Ok(info) => info,
        Err(err) => {
            return RelocateOutcomeView::Failed { error: err.into() };
        }
    };
    // Step 3: full remote readback + SHA-256 + KDBX header verify.
    let (readback_bytes, read_version, read_identity) = match core()
        .execute_relocate_remote_download(
            &conn,
            &mut secret,
            &new_source,
            crate::http::transport(),
            &clock,
            &mut persist,
        ) {
        Ok(info) => info,
        Err(err) => {
            return RelocateOutcomeView::Failed { error: err.into() };
        }
    };
    tx.target_source = new_source;
    tx.target_remote_version = read_version.or(created_version);
    tx.target_identity = read_identity.or(created_identity);
    // Step 4: atomic metadata commit (original file preserved).
    match core().commit_relocated_vault(tx, &readback_bytes) {
        Ok((outcome, reply)) => {
            let _ = dispatch_reply_events(reply);
            RelocateOutcomeView::Relocated {
                new_directory: outcome.new_directory,
                new_file_name: outcome.new_file_name,
            }
        }
        Err(err) => RelocateOutcomeView::Failed { error: err.into() },
    }
}

fn sync_appearance_side_effects() {
    #[cfg(not(target_os = "android"))]
    {
        let _ = dispatch_reply_events(core().autofill_sync_appearance());
    }
}

#[cfg(test)]
mod remote_projection_tests {
    use super::*;
    use crate::api::remote::OAuthProviderKindView;
    use keeva_core::{
        AppLanguage, AppearanceMode, ClipboardTimeout, ColorStyle, EntryDetail, GroupNode,
        IconPack, IdleTimeout, OAuthClientIdBlockReason, OAuthSupportError, SettingsProjection,
        SurfaceMaterial, UnavailableReason, UnlockLanding,
        workspace::{EntryGlyphKind, FieldRole, RemoveMenuKind},
    };

    fn sample_projection(
        dropbox_enabled: bool,
        has_builtin_dropbox_app_key: bool,
        custom_dropbox_app_key: Option<String>,
        dropbox_app_key_block_reason: Option<OAuthClientIdBlockReason>,
    ) -> SettingsProjection {
        let can_change_dropbox_app_key = dropbox_app_key_block_reason.is_none();
        SettingsProjection {
            color_style: ColorStyle::Ocean,
            appearance_mode: AppearanceMode::System,
            app_language: AppLanguage::System,
            surface_material: SurfaceMaterial::Liquid,
            icon_pack: IconPack::Mingcute,
            unlock_landing: UnlockLanding::All,
            idle_timeout: IdleTimeout::FiveMinutes,
            lock_on_screen_sleep: true,
            clipboard_timeout: ClipboardTimeout::ThirtySeconds,
            diagnostic_logging_enabled: false,
            auto_check_updates: true,
            dropbox_enabled,
            has_builtin_dropbox_app_key,
            can_reset_dropbox_app_key: can_change_dropbox_app_key
                && custom_dropbox_app_key.is_some(),
            custom_dropbox_app_key,
            can_change_dropbox_app_key,
            dropbox_app_key_block_reason,
            onedrive_enabled: false,
            has_builtin_onedrive_client_id: false,
            custom_onedrive_client_id: Some("synthetic-onedrive-secret".into()),
            can_change_onedrive_client_id: true,
            onedrive_client_id_block_reason: None,
            can_reset_onedrive_client_id: true,
            quick_unlock_configured: false,
            can_toggle_quick_unlock: false,
        }
    }

    #[test]
    fn dropbox_settings_projection_preserves_builtin_custom_and_domain_availability() {
        let unconfigured_core = sample_projection(false, false, None, None);
        let unconfigured_view = SettingsProjectionView::from(unconfigured_core);
        assert!(
            !unconfigured_view.dropbox_enabled
                && !unconfigured_view.has_builtin_dropbox_app_key
                && unconfigured_view.can_change_dropbox_app_key
                && unconfigured_view.dropbox_app_key_block_reason.is_none()
                && !unconfigured_view.can_reset_dropbox_app_key
                && unconfigured_view.custom_dropbox_app_key.is_none(),
            "unconfigured projection must report no built-in key and no custom override"
        );

        let builtin_core = sample_projection(true, true, None, None);
        let builtin_only = SettingsProjectionView::from(builtin_core);
        assert!(
            builtin_only.dropbox_enabled
                && builtin_only.has_builtin_dropbox_app_key
                && builtin_only.custom_dropbox_app_key.is_none()
                && builtin_only.can_change_dropbox_app_key
                && builtin_only.dropbox_app_key_block_reason.is_none(),
            "built-in Dropbox key must enable Dropbox while keeping custom override empty"
        );

        let custom_core = sample_projection(
            true,
            true,
            Some("synthetic-custom-key".into()),
            Some(OAuthClientIdBlockReason::ActiveVault),
        );
        let custom_view = SettingsProjectionView::from(custom_core);
        let custom_debug = format!("{custom_view:?}");
        let custom_alt_debug = format!("{custom_view:#?}");
        assert!(!custom_debug.contains("synthetic-custom-key"));
        assert!(!custom_alt_debug.contains("synthetic-custom-key"));
        assert!(!custom_debug.contains("synthetic-onedrive-secret"));
        assert!(!custom_alt_debug.contains("synthetic-onedrive-secret"));
        assert!(custom_debug.contains("has_custom_dropbox_app_key: true"));
        assert!(custom_debug.contains("has_custom_onedrive_client_id: true"));
        assert!(
            custom_view.dropbox_enabled
                && custom_view.has_builtin_dropbox_app_key
                && !custom_view.can_change_dropbox_app_key
                && custom_view.dropbox_app_key_block_reason
                    == Some(OAuthClientIdBlockReasonView::ActiveVault)
                && custom_view.custom_dropbox_app_key.as_deref() == Some("synthetic-custom-key")
                && !custom_view.can_reset_dropbox_app_key,
            "the facade must project custom override and unlocked-vault lock state"
        );

        let unavailable_view = SettingsProjectionView::from(sample_projection(
            false,
            false,
            None,
            Some(OAuthClientIdBlockReason::Unavailable),
        ));
        assert!(!unavailable_view.can_change_dropbox_app_key);
        assert_eq!(
            unavailable_view.dropbox_app_key_block_reason,
            Some(OAuthClientIdBlockReasonView::Unavailable)
        );
    }

    #[test]
    fn settings_projection_preserves_redirect_copy_and_role_glyph_remove_enums() {
        let uris = oauth_redirect_uris(OAuthProviderKindView::Dropbox);
        assert_eq!(uris.len(), 2);
        assert_eq!(uris[0].kind, OAuthRedirectKindView::CustomScheme);
        assert_eq!(uris[0].uri, keeva_core::DROPBOX_REDIRECT_URI);
        assert_eq!(uris[1].kind, OAuthRedirectKindView::Loopback);
        assert_eq!(uris[1].uri, keeva_core::DROPBOX_LOOPBACK_REDIRECT_URI);

        let onedrive_uris = oauth_redirect_uris(OAuthProviderKindView::OneDrive);
        assert_eq!(onedrive_uris.len(), 2);
        assert_eq!(onedrive_uris[0].kind, OAuthRedirectKindView::CustomScheme);
        assert_eq!(onedrive_uris[0].uri, keeva_core::ONEDRIVE_REDIRECT_URI);
        assert_eq!(onedrive_uris[1].kind, OAuthRedirectKindView::Loopback);
        assert_eq!(
            onedrive_uris[1].uri,
            keeva_core::ONEDRIVE_LOOPBACK_REDIRECT_URI
        );

        let core_reply =
            core().copy_dropbox_redirect_uri_for(keeva_core::DropboxRedirectKind::Loopback);
        assert!(!core_reply.changed());
        assert_eq!(
            copy_oauth_redirect_uri(
                OAuthProviderKindView::Dropbox,
                OAuthRedirectKindView::CustomScheme
            ),
            ClipboardCopyOutcomeView::Failed
        );
        assert_eq!(
            FieldRoleView::from(FieldRole::Password),
            FieldRoleView::Password
        );
        assert_eq!(
            EntryGlyphKindView::from(EntryGlyphKind::Terminal),
            EntryGlyphKindView::Terminal
        );
        assert_eq!(
            RemoveMenuKindView::from(RemoveMenuKind::MoveToRecycle),
            RemoveMenuKindView::MoveToRecycle
        );
        assert_eq!(
            RemoveMenuKindView::from(RemoveMenuKind::DeletePermanently),
            RemoveMenuKindView::DeletePermanently
        );

        let group = GroupNodeView::from(GroupNode {
            id: "g-1".into(),
            name: "Group".into(),
            children: Vec::new(),
            entry_count: 2,
            remove_menu: RemoveMenuKind::MoveToRecycle,
        });
        assert_eq!(group.remove_menu, RemoveMenuKindView::MoveToRecycle);

        let detail = EntryDetailView::from(EntryDetail {
            id: "e-1".into(),
            fields: vec![
                keeva_core::FieldView {
                    key: "Title".into(),
                    protected: false,
                    value: Some("Example".into()),
                },
                keeva_core::FieldView {
                    key: "Password".into(),
                    protected: true,
                    value: None,
                },
                keeva_core::FieldView {
                    key: "CustomKey".into(),
                    protected: false,
                    value: Some("Val".into()),
                },
            ],
            tags: Vec::new(),
            notes: None,
            passkey: None,
            totp_only: false,
            created_at: None,
            modified_at: None,
        });
        assert_eq!(detail.fields[0].role, FieldRoleView::Title);
        assert_eq!(detail.fields[1].role, FieldRoleView::Password);
        assert_eq!(detail.fields[2].role, FieldRoleView::Custom);
    }

    #[test]
    fn oauth_settings_errors_preserve_domain_failure_categories() {
        for (domain, matches) in [
            (OAuthSupportError::InvalidClientId, 0),
            (OAuthSupportError::ActiveVault, 1),
            (OAuthSupportError::Storage, 2),
        ] {
            let view = OAuthSupportErrorView::from(domain);
            assert!(
                matches!(
                    (matches, view),
                    (0, OAuthSupportErrorView::InvalidClientId)
                        | (1, OAuthSupportErrorView::ActiveVault)
                        | (2, OAuthSupportErrorView::Storage)
                ),
                "the facade must not merge distinct OAuth settings failures"
            );
        }
    }

    #[test]
    fn remote_unavailability_preserves_the_core_recovery_reason() {
        assert_eq!(
            UnavailableReasonView::from(UnavailableReason::AuthExpired),
            UnavailableReasonView::AuthExpired
        );
        assert_eq!(
            UnavailableReasonView::from(UnavailableReason::NetworkUnavailable),
            UnavailableReasonView::NetworkUnavailable
        );
    }

    struct ClipboardMockPlatform {
        write_token: Option<String>,
    }

    impl keeva_platform::Platform for ClipboardMockPlatform {
        fn pick_open_file(
            &self,
            _: &[String],
        ) -> keeva_platform::PlatformResult<
            Option<keeva_platform::FileSelection>,
            keeva_core::FileError,
        > {
            Ok(None)
        }
        fn pick_save_file(
            &self,
            _: &str,
            _: &[String],
            _: Option<&str>,
        ) -> keeva_platform::PlatformResult<Option<keeva_core::SaveGrant>, keeva_core::FileError>
        {
            Ok(None)
        }
        fn application_support_directory(
            &self,
        ) -> keeva_platform::PlatformResult<String, keeva_core::FileError> {
            Ok("/synthetic".into())
        }
        fn create_reference(
            &self,
            _: &str,
        ) -> keeva_platform::PlatformResult<keeva_platform::FileSelection, keeva_core::FileError>
        {
            Err(keeva_platform::PlatformFailure::new(
                keeva_core::FileError::InvalidReference,
            ))
        }
        fn release_reference(&self, _: &str) {}
        fn discard_handle(&self, _: &str) {}
        fn read_file(
            &self,
            _: &str,
            _: u64,
        ) -> keeva_platform::PlatformResult<keeva_platform::FileRead, keeva_core::FileError>
        {
            Err(keeva_platform::PlatformFailure::new(
                keeva_core::FileError::NotFound,
            ))
        }
        fn atomic_replace(
            &self,
            _: &str,
            _: &[u8],
        ) -> keeva_platform::PlatformResult<
            Option<keeva_platform::FileIdentity>,
            keeva_core::FileError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_core::FileError::NotFound,
            ))
        }
        fn write_new_file(
            &self,
            _: &str,
            _: &[u8],
        ) -> keeva_platform::PlatformResult<keeva_platform::CreatedFile, keeva_core::FileError>
        {
            Err(keeva_platform::PlatformFailure::new(
                keeva_core::FileError::InvalidReference,
            ))
        }
        fn discard_save_grant(&self, _: &str) {}
        fn keychain_put(
            &self,
            _: &str,
            _: &[u8],
            _: keeva_platform::KeychainPolicy,
            _: Option<keeva_platform::KeychainPromptKind>,
        ) -> keeva_platform::PlatformResult<(), keeva_platform::KeychainError> {
            Ok(())
        }
        fn keychain_get(
            &self,
            _: &str,
            _: keeva_platform::KeychainInteraction,
            _: Option<keeva_platform::KeychainPromptKind>,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::KeychainError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::KeychainError::NotFound,
            ))
        }
        fn keychain_delete(
            &self,
            _: &str,
        ) -> keeva_platform::PlatformResult<(), keeva_platform::KeychainError> {
            Ok(())
        }
        fn keychain_list(
            &self,
        ) -> keeva_platform::PlatformResult<Vec<String>, keeva_platform::KeychainError> {
            Ok(Vec::new())
        }
        fn biometric_capability(&self) -> Option<keeva_platform::BiometricMethod> {
            None
        }
        fn clipboard_write(&self, _: &str, _: bool) -> Option<String> {
            self.write_token.clone()
        }
        fn clipboard_clear_if_token(
            &self,
            _: &str,
        ) -> (
            keeva_platform::ClipboardClearResult,
            Option<keeva_core::SystemErrorDetail>,
        ) {
            (keeva_platform::ClipboardClearResult::Cleared, None)
        }
        fn clipboard_read_image(
            &self,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Empty,
            ))
        }
        fn capture_screen_image(
            &self,
            _: Option<u32>,
            _: bool,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Unavailable,
            ))
        }
        fn pick_photo_image(
            &self,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Cancelled,
            ))
        }
        fn capture_camera_image(
            &self,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Unavailable,
            ))
        }
        fn set_status_item(&self, _: Option<&keeva_platform::StatusItem>) {}
        fn activate_window(&self) {}
        fn hide_window(&self) {}
        fn request_application_termination(&self) {}
        fn open_url(&self, _: &str) -> bool {
            false
        }
        fn open_web_auth(
            &self,
            _: &str,
            _: &str,
        ) -> keeva_platform::PlatformResult<zeroize::Zeroizing<String>, keeva_platform::WebAuthError>
        {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::WebAuthError::Unsupported,
            ))
        }
        fn reveal_in_file_manager(&self, _: &str) {}
    }

    impl crate::runtime::close_driver::CloseHostCallbacks for ClipboardMockPlatform {
        fn prompt_window_close(&self, _: &str, _: &str, _: keeva_core::CloseScope) {}
        fn complete_termination(&self) {}
    }

    #[test]
    fn copy_dropbox_redirect_uri_maps_clipboard_success_and_failure_via_host_runtime() {
        for (token, expected) in [
            (
                Some("clip-tok-1".to_owned()),
                ClipboardCopyOutcomeView::Copied {
                    clear_after_ms: 30_000,
                },
            ),
            (None, ClipboardCopyOutcomeView::Failed),
        ] {
            let local_core = std::sync::Arc::new(keeva_core::Core::new());
            let host = std::sync::Arc::new(ClipboardMockPlatform { write_token: token });
            let rt = crate::runtime::HostRuntime::new_for_test(
                std::sync::Arc::clone(&local_core),
                host.clone(),
                host,
                "zh-CN".into(),
            );
            let events = rt.submit_and_wait_events(
                local_core.copy_dropbox_redirect_uri_for(keeva_core::DropboxRedirectKind::Loopback),
            );
            assert_eq!(clipboard_copy_outcome_from_events(events), expected);
        }
    }
}
