//! 应用设置（product.md §11）。持久化到 `dir/settings.json`，与最近列表同目录。
//! 文件缺失或损坏时用默认值；未知字段忽略，便于以后增加设置项。

use crate::connections::OAuthProviderKind;
use crate::write_json;
use keeva_platform::AppStorage;
use std::collections::BTreeMap;
use std::io;
use std::sync::{Arc, Mutex, MutexGuard};

use serde::{Deserialize, Serialize};

const FILE_NAME: &str = "settings.json";
const MAX_SETTINGS_BYTES: usize = 256 * 1024;

/// 配色风格（design/tokens.json styles）。
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ColorStyle {
    #[default]
    Ocean,
    Violet,
    Emerald,
    Terracotta,
    Amber,
    Berry,
}

/// 应用亮度偏好。跟随系统时由宿主提供当前亮度。
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AppearanceMode {
    #[default]
    System,
    Light,
    Dark,
}

/// 应用显示语言。跟随系统时使用原生宿主上报的 OS locale。
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AppLanguage {
    #[default]
    System,
    En,
    ZhHans,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SurfaceMaterial {
    #[default]
    Liquid,
    Standard,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IconPack {
    #[default]
    Mingcute,
    Solar,
    Phosphor,
    Hugeicons,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum UnlockLanding {
    #[default]
    All,
    Totp,
    LastSection,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum StableSection {
    #[default]
    All,
    Favorites,
    Totp,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IdleTimeout {
    OneMinute,
    #[default]
    FiveMinutes,
    FifteenMinutes,
    ThirtyMinutes,
}

impl IdleTimeout {
    pub(crate) const fn as_ms(self) -> u64 {
        let minutes = match self {
            Self::OneMinute => 1,
            Self::FiveMinutes => 5,
            Self::FifteenMinutes => 15,
            Self::ThirtyMinutes => 30,
        };
        minutes * 60_000
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ClipboardTimeout {
    FifteenSeconds,
    #[default]
    ThirtySeconds,
    OneMinute,
}

impl ClipboardTimeout {
    pub(crate) const fn as_ms(self) -> u64 {
        let seconds = match self {
            Self::FifteenSeconds => 15,
            Self::ThirtySeconds => 30,
            Self::OneMinute => 60,
        };
        seconds * 1000
    }
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SettingsSnapshot {
    #[serde(deserialize_with = "deserialize_preference")]
    pub color_style: ColorStyle,
    #[serde(deserialize_with = "deserialize_preference")]
    pub appearance_mode: AppearanceMode,
    #[serde(deserialize_with = "deserialize_preference")]
    pub app_language: AppLanguage,
    #[serde(deserialize_with = "deserialize_preference")]
    pub surface_material: SurfaceMaterial,
    #[serde(deserialize_with = "deserialize_preference")]
    pub icon_pack: IconPack,
    #[serde(deserialize_with = "deserialize_preference")]
    pub unlock_landing: UnlockLanding,
    #[serde(deserialize_with = "deserialize_preference")]
    pub last_stable_section: StableSection,
    #[serde(deserialize_with = "deserialize_preference")]
    pub idle_timeout: IdleTimeout,
    pub lock_on_screen_sleep: bool,
    #[serde(deserialize_with = "deserialize_preference")]
    pub clipboard_timeout: ClipboardTimeout,
    #[serde(default)]
    pub diagnostic_logging_enabled: bool,
    #[serde(
        default = "default_true",
        deserialize_with = "deserialize_bool_default_true"
    )]
    pub auto_check_updates: bool,
    #[serde(default)]
    pub skipped_update_version: Option<String>,
    #[serde(default)]
    pub last_update_check_ms: Option<u64>,
    #[serde(default)]
    pub remind_update_after_ms: Option<u64>,
    #[serde(default)]
    pub dropbox_app_key: Option<String>,
    #[serde(default, deserialize_with = "deserialize_provider_client_ids")]
    pub provider_client_ids: BTreeMap<OAuthProviderKind, String>,
    #[serde(default)]
    pub last_local_vault_dir: Option<String>,
}

impl std::fmt::Debug for SettingsSnapshot {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let provider_keys: Vec<_> = self.provider_client_ids.keys().copied().collect();
        f.debug_struct("SettingsSnapshot")
            .field("color_style", &self.color_style)
            .field("appearance_mode", &self.appearance_mode)
            .field("app_language", &self.app_language)
            .field("surface_material", &self.surface_material)
            .field("icon_pack", &self.icon_pack)
            .field("unlock_landing", &self.unlock_landing)
            .field("last_stable_section", &self.last_stable_section)
            .field("idle_timeout", &self.idle_timeout)
            .field("lock_on_screen_sleep", &self.lock_on_screen_sleep)
            .field("clipboard_timeout", &self.clipboard_timeout)
            .field(
                "diagnostic_logging_enabled",
                &self.diagnostic_logging_enabled,
            )
            .field(
                "dropbox_app_key_present",
                &self.custom_dropbox_app_key().is_some(),
            )
            .field(
                "onedrive_client_id_present",
                &self
                    .custom_oauth_client_id(OAuthProviderKind::OneDrive)
                    .is_some(),
            )
            .field("provider_client_ids_keys", &provider_keys)
            .field(
                "last_local_vault_dir_present",
                &self.last_local_vault_dir.is_some(),
            )
            .field("auto_check_updates", &self.auto_check_updates)
            .field("skipped_update_version", &self.skipped_update_version)
            .field("last_update_check_ms", &self.last_update_check_ms)
            .field("remind_update_after_ms", &self.remind_update_after_ms)
            .finish()
    }
}

pub fn sanitize_local_vault_dir(raw: &str) -> Option<&str> {
    let trimmed = raw.trim();
    (!trimmed.is_empty() && trimmed.len() <= 4096 && !trimmed.chars().any(char::is_control))
        .then_some(trimmed)
}

impl SettingsSnapshot {
    pub fn migrate_legacy_fields(&mut self) {
        if !self
            .provider_client_ids
            .contains_key(&OAuthProviderKind::Dropbox)
            && let Some(key) = self
                .dropbox_app_key
                .as_deref()
                .and_then(crate::remote::sanitize_oauth_client_id)
                .map(str::to_owned)
        {
            self.provider_client_ids
                .insert(OAuthProviderKind::Dropbox, key);
        }
        self.last_local_vault_dir = self
            .last_local_vault_dir
            .as_deref()
            .and_then(sanitize_local_vault_dir)
            .map(str::to_owned);
    }

    pub fn custom_oauth_client_id(&self, provider: OAuthProviderKind) -> Option<&str> {
        let candidate = self
            .provider_client_ids
            .get(&provider)
            .map(String::as_str)
            .or(match provider {
                OAuthProviderKind::Dropbox => self.dropbox_app_key.as_deref(),
                OAuthProviderKind::OneDrive => None,
            });
        candidate.and_then(crate::remote::sanitize_oauth_client_id)
    }

    pub fn effective_oauth_client_id<'a>(
        &'a self,
        provider: OAuthProviderKind,
        builtin: Option<&'a str>,
    ) -> Option<&'a str> {
        self.custom_oauth_client_id(provider)
            .or_else(|| builtin.and_then(crate::remote::sanitize_oauth_client_id))
    }

    pub fn set_custom_oauth_client_id(
        &mut self,
        provider: OAuthProviderKind,
        custom: Option<&str>,
    ) {
        match custom.and_then(crate::remote::sanitize_oauth_client_id) {
            Some(key) => {
                self.provider_client_ids.insert(provider, key.to_owned());
                if provider == OAuthProviderKind::Dropbox {
                    self.dropbox_app_key = Some(key.to_owned());
                }
            }
            None => {
                self.provider_client_ids.remove(&provider);
                if provider == OAuthProviderKind::Dropbox {
                    self.dropbox_app_key = None;
                }
            }
        }
    }

    pub fn custom_dropbox_app_key(&self) -> Option<&str> {
        self.custom_oauth_client_id(OAuthProviderKind::Dropbox)
    }

    pub fn effective_dropbox_app_key<'a>(&'a self, builtin: Option<&'a str>) -> Option<&'a str> {
        self.effective_oauth_client_id(OAuthProviderKind::Dropbox, builtin)
    }

    pub fn set_custom_dropbox_app_key(&mut self, custom: Option<&str>) {
        self.set_custom_oauth_client_id(OAuthProviderKind::Dropbox, custom);
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OAuthSupportError {
    InvalidClientId,
    ActiveVault,
    Storage,
}

impl std::fmt::Display for OAuthSupportError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::InvalidClientId => "OAuth client ID is invalid",
            Self::ActiveVault => "an unlocked cloud vault prevents changing the provider client ID",
            Self::Storage => "OAuth application settings could not be saved",
        })
    }
}

impl std::error::Error for OAuthSupportError {}

impl From<io::Error> for OAuthSupportError {
    fn from(_: io::Error) -> Self {
        Self::Storage
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DropboxSupportError {
    InvalidAppKey,
    ActiveDropboxVault,
    Storage,
}

impl From<OAuthSupportError> for DropboxSupportError {
    fn from(value: OAuthSupportError) -> Self {
        match value {
            OAuthSupportError::InvalidClientId => Self::InvalidAppKey,
            OAuthSupportError::ActiveVault => Self::ActiveDropboxVault,
            OAuthSupportError::Storage => Self::Storage,
        }
    }
}

impl std::fmt::Display for DropboxSupportError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::InvalidAppKey => "Dropbox application key is invalid",
            Self::ActiveDropboxVault => {
                "an unlocked Dropbox vault prevents changing the Dropbox application key"
            }
            Self::Storage => "Dropbox application settings could not be saved",
        })
    }
}

impl std::error::Error for DropboxSupportError {}

impl From<io::Error> for DropboxSupportError {
    fn from(_: io::Error) -> Self {
        Self::Storage
    }
}

// Read the whole field before applying the fallback so other settings survive.
fn deserialize_preference<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    T: serde::de::DeserializeOwned + Default,
    D: serde::Deserializer<'de>,
{
    let value = serde_json::Value::deserialize(deserializer)?;
    Ok(T::deserialize(value).unwrap_or_default())
}

fn default_true() -> bool {
    true
}

fn deserialize_bool_default_true<'de, D>(deserializer: D) -> Result<bool, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let value = serde_json::Value::deserialize(deserializer)?;
    Ok(value.as_bool().unwrap_or(true))
}

fn deserialize_provider_client_ids<'de, D>(
    deserializer: D,
) -> Result<BTreeMap<OAuthProviderKind, String>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let value = serde_json::Value::deserialize(deserializer)?;
    let mut out = BTreeMap::new();
    if let serde_json::Value::Object(map) = value {
        for (raw_key, raw_val) in map {
            if let Ok(provider) =
                serde_json::from_value::<OAuthProviderKind>(serde_json::Value::String(raw_key))
                && let Some(client_id) = raw_val
                    .as_str()
                    .and_then(crate::remote::sanitize_oauth_client_id)
            {
                out.insert(provider, client_id.to_owned());
            }
        }
    }
    Ok(out)
}

impl Default for SettingsSnapshot {
    fn default() -> Self {
        Self {
            color_style: ColorStyle::default(),
            appearance_mode: AppearanceMode::default(),
            app_language: AppLanguage::default(),
            surface_material: SurfaceMaterial::default(),
            icon_pack: IconPack::default(),
            unlock_landing: UnlockLanding::default(),
            last_stable_section: StableSection::default(),
            idle_timeout: IdleTimeout::default(),
            lock_on_screen_sleep: true,
            clipboard_timeout: ClipboardTimeout::default(),
            diagnostic_logging_enabled: false,
            auto_check_updates: true,
            skipped_update_version: None,
            last_update_check_ms: None,
            remind_update_after_ms: None,
            dropbox_app_key: None,
            provider_client_ids: BTreeMap::new(),
            last_local_vault_dir: None,
        }
    }
}

pub struct AppSettings {
    storage: Arc<dyn AppStorage>,
    state: Mutex<SettingsSnapshot>,
}

impl AppSettings {
    /// 读取 `settings.json`；缺失或损坏时用默认值。
    pub fn load(storage: Arc<dyn AppStorage>) -> Self {
        let mut state = storage
            .read_bounded(FILE_NAME, MAX_SETTINGS_BYTES)
            .ok()
            .flatten()
            .and_then(|b| serde_json::from_slice::<SettingsSnapshot>(&b).ok())
            .unwrap_or_default();
        state.migrate_legacy_fields();
        Self {
            storage,
            state: Mutex::new(state),
        }
    }

    pub fn set_last_local_vault_dir(&self, dir: Option<&str>) -> io::Result<()> {
        let sanitized = dir.and_then(sanitize_local_vault_dir).map(str::to_owned);
        self.update(|s| s.last_local_vault_dir = sanitized)
    }

    pub fn color_style(&self) -> ColorStyle {
        self.snapshot().color_style
    }

    pub fn snapshot(&self) -> SettingsSnapshot {
        self.lock().clone()
    }

    /// 仅在保存成功后发布新设置。
    pub fn set_color_style(&self, style: ColorStyle) -> io::Result<()> {
        self.update(|s| s.color_style = style)
    }

    pub(crate) fn update(&self, change: impl FnOnce(&mut SettingsSnapshot)) -> io::Result<()> {
        self.update_then(change, || {})
    }

    pub(crate) fn update_then(
        &self,
        change: impl FnOnce(&mut SettingsSnapshot),
        after_commit: impl FnOnce(),
    ) -> io::Result<()> {
        let mut current = self.lock();
        let mut next = current.clone();
        change(&mut next);
        write_json(&*self.storage, FILE_NAME, &next)?;
        *current = next;
        // Runtime changes must follow the order of committed settings.
        after_commit();
        Ok(())
    }

    /// Persist candidate settings without holding the session lock, returning the previous snapshot for rollback.
    pub(crate) fn persist_candidate<E>(
        &self,
        change: impl FnOnce(&mut SettingsSnapshot) -> Result<(), E>,
    ) -> Result<(SettingsSnapshot, SettingsSnapshot), E>
    where
        E: From<io::Error>,
    {
        let mut current = self.lock();
        let previous = current.clone();
        let mut next = previous.clone();
        change(&mut next)?;
        write_json(&*self.storage, FILE_NAME, &next)?;
        *current = next.clone();
        Ok((previous, next))
    }

    pub(crate) fn restore_snapshot(&self, previous: SettingsSnapshot) -> io::Result<()> {
        let mut current = self.lock();
        write_json(&*self.storage, FILE_NAME, &previous)?;
        *current = previous;
        Ok(())
    }

    fn lock(&self) -> MutexGuard<'_, SettingsSnapshot> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_platform::MemoryAppStorage;

    #[test]
    fn builtin_dropbox_app_key_is_active_before_and_after_loading_app_data() {
        for invalid in [None, Some("   ".into()), Some("synthetic\nkey".into())] {
            let unconfigured = crate::Core::with_config(crate::remote::CoreConfig {
                dropbox_client_id: invalid,
                ..crate::remote::CoreConfig::default()
            });
            assert!(!unconfigured.has_builtin_dropbox_app_key());
            assert!(!unconfigured.is_dropbox_enabled());
            assert!(unconfigured.active_dropbox_app_key().is_none());
            assert!(unconfigured.custom_dropbox_app_key().is_none());
        }

        let storage = Arc::new(MemoryAppStorage::new());
        let core = crate::Core::with_config(crate::remote::CoreConfig {
            dropbox_client_id: Some("  synthetic-build-client-id  ".into()),
            ..crate::remote::CoreConfig::default()
        });
        assert!(core.has_builtin_dropbox_app_key());
        assert!(core.is_dropbox_enabled());
        assert_eq!(
            core.active_dropbox_app_key().as_deref(),
            Some("synthetic-build-client-id")
        );
        assert!(core.custom_dropbox_app_key().is_none());

        core.start(storage);
        assert!(core.has_builtin_dropbox_app_key());
        assert!(core.is_dropbox_enabled());
        assert_eq!(
            core.active_dropbox_app_key().as_deref(),
            Some("synthetic-build-client-id")
        );
        let auth = core.begin_dropbox_auth().unwrap();
        let [
            keeva_platform::Effect::WakeAt { .. },
            keeva_platform::Effect::OpenWebAuth { auth_url, .. },
        ] = auth.effects.as_slice()
        else {
            panic!(
                "Dropbox auth must schedule a wake timer before opening web auth with the built-in client_id"
            );
        };
        let parsed = url::Url::parse(auth_url).unwrap();
        assert_eq!(
            parsed
                .query_pairs()
                .find(|(k, _)| k == "client_id")
                .map(|(_, v)| v.into_owned())
                .as_deref(),
            Some("synthetic-build-client-id")
        );
    }

    #[test]
    fn custom_dropbox_app_key_overrides_builtin_validates_and_clears_back_to_builtin() {
        let storage = Arc::new(MemoryAppStorage::new());
        let builtin_config = crate::remote::CoreConfig {
            dropbox_client_id: Some("synthetic-builtin-id".into()),
            ..crate::remote::CoreConfig::default()
        };
        let core = crate::Core::with_config(builtin_config.clone());
        core.start(storage.clone());

        for invalid in [
            "synthetic\nkey",
            "synthetic\tkey",
            "synthetic\rkey",
            "synthetic\u{7f}key",
            "\n",
        ] {
            assert_eq!(
                core.set_custom_dropbox_app_key(Some(invalid)),
                Err(DropboxSupportError::InvalidAppKey)
            );
        }
        let oversized = "x".repeat(257);
        assert_eq!(
            core.set_custom_dropbox_app_key(Some(&oversized)),
            Err(DropboxSupportError::InvalidAppKey)
        );
        assert_eq!(
            core.set_custom_dropbox_app_key(Some(&format!("  {oversized}  "))),
            Err(DropboxSupportError::InvalidAppKey)
        );
        assert_eq!(
            core.active_dropbox_app_key().as_deref(),
            Some("synthetic-builtin-id")
        );

        let max_len_key = "k".repeat(256);
        core.set_custom_dropbox_app_key(Some(&format!("  {max_len_key}  ")))
            .unwrap();
        assert_eq!(
            core.custom_dropbox_app_key().as_deref(),
            Some(max_len_key.as_str())
        );
        assert_eq!(
            core.active_dropbox_app_key().as_deref(),
            Some(max_len_key.as_str())
        );

        core.set_custom_dropbox_app_key(Some("  synthetic-custom-id  "))
            .unwrap();
        assert!(core.is_dropbox_enabled());
        assert!(core.has_builtin_dropbox_app_key());
        assert_eq!(
            core.custom_dropbox_app_key().as_deref(),
            Some("synthetic-custom-id")
        );
        assert_eq!(
            core.active_dropbox_app_key().as_deref(),
            Some("synthetic-custom-id")
        );

        let restored = crate::Core::with_config(builtin_config.clone());
        restored.start(storage.clone());
        assert_eq!(
            restored.custom_dropbox_app_key().as_deref(),
            Some("synthetic-custom-id")
        );
        assert_eq!(
            restored.active_dropbox_app_key().as_deref(),
            Some("synthetic-custom-id")
        );

        for clear in [Some("   "), Some(""), None] {
            core.set_custom_dropbox_app_key(Some("synthetic-custom-id"))
                .unwrap();
            core.set_custom_dropbox_app_key(clear).unwrap();
            assert!(core.custom_dropbox_app_key().is_none());
            assert!(core.is_dropbox_enabled());
            assert_eq!(
                core.active_dropbox_app_key().as_deref(),
                Some("synthetic-builtin-id"),
                "clearing custom key must fall back to built-in key"
            );
        }

        let no_builtin = crate::Core::with_config(crate::remote::CoreConfig::default());
        no_builtin.start(storage);
        assert!(!no_builtin.has_builtin_dropbox_app_key());
        assert!(!no_builtin.is_dropbox_enabled());
        assert!(no_builtin.active_dropbox_app_key().is_none());
        no_builtin
            .set_custom_dropbox_app_key(Some("  synthetic-only-custom  "))
            .unwrap();
        assert!(no_builtin.is_dropbox_enabled());
        assert_eq!(
            no_builtin.active_dropbox_app_key().as_deref(),
            Some("synthetic-only-custom")
        );
        no_builtin.set_custom_dropbox_app_key(None).unwrap();
        assert!(!no_builtin.is_dropbox_enabled());
        assert!(no_builtin.active_dropbox_app_key().is_none());
    }

    #[test]
    fn legacy_dropbox_enabled_false_json_deserializes_and_uses_builtin_or_custom_key() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(
            FILE_NAME,
            br#"{"appearance_mode":"dark","dropbox_enabled":false,"dropbox_app_key":null}"#,
        );
        let legacy = AppSettings::load(storage.clone()).snapshot();
        assert_eq!(legacy.appearance_mode, AppearanceMode::Dark);
        assert!(legacy.dropbox_app_key.is_none());
        assert!(legacy.custom_dropbox_app_key().is_none());
        assert_eq!(
            legacy.effective_dropbox_app_key(Some("synthetic-builtin-id")),
            Some("synthetic-builtin-id")
        );
        assert_eq!(legacy.effective_dropbox_app_key(None), None);

        let core = crate::Core::with_config(crate::remote::CoreConfig {
            dropbox_client_id: Some("synthetic-builtin-id".into()),
            ..crate::remote::CoreConfig::default()
        });
        core.start(storage);
        assert!(core.is_dropbox_enabled());
        assert_eq!(
            core.active_dropbox_app_key().as_deref(),
            Some("synthetic-builtin-id")
        );

        let storage_custom = Arc::new(MemoryAppStorage::new());
        storage_custom.seed_bytes(
            FILE_NAME,
            br#"{"appearance_mode":"light","dropbox_enabled":false,"dropbox_app_key":"  synthetic-legacy-custom  "}"#,
        );
        let legacy_custom = AppSettings::load(storage_custom).snapshot();
        assert_eq!(
            legacy_custom.custom_dropbox_app_key(),
            Some("synthetic-legacy-custom")
        );
        assert_eq!(
            legacy_custom.effective_dropbox_app_key(Some("synthetic-builtin-id")),
            Some("synthetic-legacy-custom")
        );

        let debug = format!("{legacy_custom:?}");
        assert!(debug.contains("dropbox_app_key_present: true"));
        assert!(
            !debug.contains("synthetic-legacy-custom"),
            "settings Debug must redact the application key"
        );
    }

    #[test]
    fn failed_dropbox_settings_write_keeps_active_key_and_pending_authorization() {
        let storage = Arc::new(MemoryAppStorage::new());
        let core = crate::Core::with_config(crate::remote::CoreConfig::default());
        core.start(storage.clone());
        core.set_custom_dropbox_app_key(Some("synthetic-client-id"))
            .unwrap();
        core.begin_dropbox_auth().unwrap();
        storage.set_file_is_dir(FILE_NAME, true);
        assert!(matches!(
            core.set_custom_dropbox_app_key(None),
            Err(DropboxSupportError::Storage)
        ));
        assert!(core.is_dropbox_enabled());
        assert_eq!(
            core.active_dropbox_app_key().as_deref(),
            Some("synthetic-client-id")
        );
        assert!(
            matches!(
                core.begin_dropbox_auth(),
                Err(crate::remote::RemoteError::Busy)
            ),
            "a failed settings write must not revoke the pending authorization"
        );
    }

    #[test]
    fn defaults_to_ocean_when_missing() {
        let storage = Arc::new(MemoryAppStorage::new());
        assert_eq!(AppSettings::load(storage).color_style(), ColorStyle::Ocean);
    }

    #[test]
    fn color_styles_persist_and_reload_without_changing_appearance() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(FILE_NAME, br#"{"appearance_mode":"dark"}"#);
        let settings = AppSettings::load(storage.clone());
        assert_eq!(settings.color_style(), ColorStyle::Ocean);

        for (style, name) in [
            (ColorStyle::Violet, "violet"),
            (ColorStyle::Emerald, "emerald"),
            (ColorStyle::Terracotta, "terracotta"),
            (ColorStyle::Amber, "amber"),
            (ColorStyle::Berry, "berry"),
            (ColorStyle::Ocean, "ocean"),
        ] {
            settings.set_color_style(style).unwrap();

            let saved: serde_json::Value =
                serde_json::from_slice(&storage.read_raw(FILE_NAME).unwrap()).unwrap();
            assert_eq!(saved["color_style"], name);
            assert_eq!(
                AppSettings::load(storage.clone()).snapshot(),
                SettingsSnapshot {
                    color_style: style,
                    appearance_mode: AppearanceMode::Dark,
                    ..SettingsSnapshot::default()
                },
                "color {name} should reload without changing appearance"
            );
        }
    }

    #[test]
    fn failed_settings_write_keeps_published_value_and_unrelated_temp_file() {
        let storage = Arc::new(MemoryAppStorage::new());
        let settings = AppSettings::load(storage.clone());
        settings.set_color_style(ColorStyle::Violet).unwrap();
        storage.set_file_is_dir(FILE_NAME, true);
        storage.seed_bytes("settings.json.tmp", b"unrelated fixture");

        assert!(settings.set_color_style(ColorStyle::Ocean).is_err());
        assert_eq!(settings.color_style(), ColorStyle::Violet);
        assert_eq!(
            storage.read_raw("settings.json.tmp").as_deref(),
            Some(b"unrelated fixture".as_slice())
        );
        assert_eq!(storage.list_keys().len(), 1);
    }

    #[test]
    fn unsupported_color_preserves_other_settings() {
        let storage = Arc::new(MemoryAppStorage::new());
        for color in ["standard", "vibrant", "neon"] {
            let json = serde_json::json!({
                "color_style": color,
                "appearance_mode": "dark",
                "idle_timeout": "fifteen_minutes",
                "lock_on_screen_sleep": false,
                "clipboard_timeout": "one_minute",
            });
            storage.seed_bytes(FILE_NAME, json.to_string());

            assert_eq!(
                AppSettings::load(storage.clone()).snapshot(),
                SettingsSnapshot {
                    color_style: ColorStyle::default(),
                    appearance_mode: AppearanceMode::Dark,
                    idle_timeout: IdleTimeout::FifteenMinutes,
                    lock_on_screen_sleep: false,
                    clipboard_timeout: ClipboardTimeout::OneMinute,
                    ..SettingsSnapshot::default()
                },
                "unsupported color {color} should only reset the color style"
            );
        }
    }

    #[test]
    fn old_settings_gain_default_material_and_icons_when_saved() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(
            FILE_NAME,
            br#"{"appearance_mode":"dark","lock_on_screen_sleep":false}"#,
        );
        let settings = AppSettings::load(storage.clone());
        settings.set_color_style(ColorStyle::Violet).unwrap();
        let saved: serde_json::Value =
            serde_json::from_slice(&storage.read_raw(FILE_NAME).unwrap()).unwrap();
        assert_eq!(saved["surface_material"], "liquid");
        assert_eq!(saved["icon_pack"], "mingcute");
        assert_eq!(saved["appearance_mode"], "dark");
        assert_eq!(saved["lock_on_screen_sleep"], false);
    }

    #[test]
    fn unsupported_material_or_icons_only_reset_the_affected_preference() {
        let storage = Arc::new(MemoryAppStorage::new());
        for (material, icons, expected_material, expected_icons) in [
            ("unknown", "solar", SurfaceMaterial::Liquid, IconPack::Solar),
            (
                "standard",
                "unknown",
                SurfaceMaterial::Standard,
                IconPack::Mingcute,
            ),
        ] {
            let json = serde_json::json!({
                "surface_material": material,
                "icon_pack": icons,
                "color_style": "violet",
                "appearance_mode": "dark",
                "idle_timeout": "fifteen_minutes",
                "lock_on_screen_sleep": false,
                "clipboard_timeout": "one_minute",
            });
            storage.seed_bytes(FILE_NAME, json.to_string());
            assert_eq!(
                AppSettings::load(storage.clone()).snapshot(),
                SettingsSnapshot {
                    surface_material: expected_material,
                    icon_pack: expected_icons,
                    color_style: ColorStyle::Violet,
                    appearance_mode: AppearanceMode::Dark,
                    idle_timeout: IdleTimeout::FifteenMinutes,
                    lock_on_screen_sleep: false,
                    clipboard_timeout: ClipboardTimeout::OneMinute,
                    diagnostic_logging_enabled: false,
                    ..SettingsSnapshot::default()
                }
            );
        }
    }

    #[test]
    fn material_and_icon_changes_persist_independently_and_only_on_success() {
        let storage = Arc::new(MemoryAppStorage::new());
        let core = crate::Core::new();
        core.start(storage.clone());
        for material in [SurfaceMaterial::Standard, SurfaceMaterial::Liquid] {
            assert!(core.set_surface_material(material));
            for pack in [
                IconPack::Solar,
                IconPack::Phosphor,
                IconPack::Hugeicons,
                IconPack::Mingcute,
            ] {
                assert!(core.set_icon_pack(pack));
                let expected = SettingsSnapshot {
                    surface_material: material,
                    icon_pack: pack,
                    ..SettingsSnapshot::default()
                };
                assert_eq!(core.settings(), expected);
                assert_eq!(AppSettings::load(storage.clone()).snapshot(), expected);
            }
        }
        storage.set_file_is_dir(FILE_NAME, true);
        let previous = core.settings();
        assert!(!core.set_surface_material(SurfaceMaterial::Standard));
        assert!(!core.set_icon_pack(IconPack::Phosphor));
        assert_eq!(core.settings(), previous);
    }

    #[test]
    fn corrupted_file_falls_back_to_defaults() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(FILE_NAME, b"{not json");
        assert_eq!(
            AppSettings::load(storage).snapshot(),
            SettingsSnapshot::default()
        );
    }

    #[test]
    fn diagnostic_logging_defaults_off_and_persists_when_toggled() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(
            FILE_NAME,
            br#"{"appearance_mode":"dark","lock_on_screen_sleep":false}"#,
        );
        let loaded = AppSettings::load(storage.clone());
        assert!(!loaded.snapshot().diagnostic_logging_enabled);

        let core = crate::Core::new();
        core.start(storage.clone());
        assert!(!core.settings().diagnostic_logging_enabled);
        assert!(core.set_diagnostic_logging_enabled(true));
        assert!(core.settings().diagnostic_logging_enabled);
        assert!(
            AppSettings::load(storage.clone())
                .snapshot()
                .diagnostic_logging_enabled
        );

        assert!(core.set_diagnostic_logging_enabled(false));
        assert!(!core.settings().diagnostic_logging_enabled);
        assert!(
            !AppSettings::load(storage.clone())
                .snapshot()
                .diagnostic_logging_enabled
        );

        storage.set_file_is_dir(FILE_NAME, true);
        assert!(!core.set_diagnostic_logging_enabled(true));
        assert!(!core.settings().diagnostic_logging_enabled);
    }

    #[test]
    fn unlock_landing_and_stable_section_persist_and_fallback_on_corrupt_values() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(
            FILE_NAME,
            br#"{"unlock_landing":"bogus","last_stable_section":"invalid","appearance_mode":"dark"}"#,
        );
        let loaded = AppSettings::load(storage.clone()).snapshot();
        assert_eq!(loaded.unlock_landing, UnlockLanding::All);
        assert_eq!(loaded.last_stable_section, StableSection::All);
        assert_eq!(loaded.appearance_mode, AppearanceMode::Dark);

        let core = crate::Core::new();
        core.start(storage.clone());
        assert!(core.set_unlock_landing(UnlockLanding::Totp));
        assert_eq!(
            core.settings_projection().unlock_landing,
            UnlockLanding::Totp
        );
        assert_eq!(
            AppSettings::load(storage.clone()).snapshot().unlock_landing,
            UnlockLanding::Totp
        );
        assert!(core.set_unlock_landing(UnlockLanding::LastSection));
        assert_eq!(
            AppSettings::load(storage).snapshot().unlock_landing,
            UnlockLanding::LastSection
        );
    }

    #[test]
    fn corrupt_appearance_or_timeouts_preserve_dropbox_app_key_and_other_settings() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(
            FILE_NAME,
            br#"{
                "appearance_mode": "sepia",
                "idle_timeout": 999,
                "clipboard_timeout": "forever",
                "color_style": "berry",
                "lock_on_screen_sleep": false,
                "dropbox_app_key": "synthetic-preserved-key"
            }"#,
        );
        let loaded = AppSettings::load(storage.clone()).snapshot();
        assert_eq!(loaded.appearance_mode, AppearanceMode::default());
        assert_eq!(loaded.idle_timeout, IdleTimeout::default());
        assert_eq!(loaded.clipboard_timeout, ClipboardTimeout::default());
        assert_eq!(loaded.color_style, ColorStyle::Berry);
        assert!(!loaded.lock_on_screen_sleep);
        assert_eq!(
            loaded.custom_dropbox_app_key(),
            Some("synthetic-preserved-key")
        );

        let oversized = vec![b' '; MAX_SETTINGS_BYTES + 1];
        storage.seed_bytes(FILE_NAME, oversized);
        assert_eq!(
            AppSettings::load(storage).snapshot(),
            SettingsSnapshot::default()
        );
    }

    #[test]
    fn migrates_legacy_dropbox_app_key_and_persists_last_local_vault_dir() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(
            FILE_NAME,
            br#"{"dropbox_app_key":"synthetic-legacy-key","last_local_vault_dir":"  /synthetic/vaults  "}"#,
        );
        let settings = AppSettings::load(storage.clone());
        let snap = settings.snapshot();
        assert_eq!(
            snap.provider_client_ids
                .get(&OAuthProviderKind::Dropbox)
                .map(String::as_str),
            Some("synthetic-legacy-key")
        );
        assert_eq!(snap.custom_dropbox_app_key(), Some("synthetic-legacy-key"));
        assert_eq!(
            snap.last_local_vault_dir.as_deref(),
            Some("/synthetic/vaults")
        );
        let debug = format!("{snap:?}");
        assert!(!debug.contains("synthetic-legacy-key"));
        assert!(!debug.contains("/synthetic/vaults"));

        settings
            .set_last_local_vault_dir(Some("/synthetic/next"))
            .unwrap();
        assert_eq!(
            AppSettings::load(storage)
                .snapshot()
                .last_local_vault_dir
                .as_deref(),
            Some("/synthetic/next")
        );
    }

    #[test]
    fn app_language_defaults_persists_and_falls_back_independently() {
        let storage = Arc::new(MemoryAppStorage::new());
        assert_eq!(
            AppSettings::load(storage.clone()).snapshot().app_language,
            AppLanguage::System
        );

        let core = crate::Core::new();
        core.start(storage.clone());
        for (lang, expected_json) in [
            (AppLanguage::En, "en"),
            (AppLanguage::ZhHans, "zh_hans"),
            (AppLanguage::System, "system"),
        ] {
            assert!(core.set_app_language(lang));
            let saved: serde_json::Value =
                serde_json::from_slice(&storage.read_raw(FILE_NAME).unwrap()).unwrap();
            assert_eq!(saved["app_language"], expected_json);
            assert_eq!(
                AppSettings::load(storage.clone()).snapshot().app_language,
                lang
            );
            assert_eq!(core.settings_projection().app_language, lang);
        }

        storage.seed_bytes(
            FILE_NAME,
            br#"{"app_language":"klingon","appearance_mode":"dark","color_style":"emerald"}"#,
        );
        let loaded = AppSettings::load(storage).snapshot();
        assert_eq!(loaded.app_language, AppLanguage::System);
        assert_eq!(loaded.appearance_mode, AppearanceMode::Dark);
        assert_eq!(loaded.color_style, ColorStyle::Emerald);
    }
}
