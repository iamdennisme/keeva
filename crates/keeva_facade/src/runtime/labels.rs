//! Runtime-owned localized strings for headless tray menus, biometric prompts,
//! and fallback save names (Option 3A). Mirrors `app/lib/pages/shared/core_labels.dart`.

use keeva_core::{MenuItemAction, StatusTitleKind};
use keeva_platform::{KeychainPromptKind, StatusItem, StatusItemAction};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum ResolvedLocale {
    En,
    ZhHans,
}

impl ResolvedLocale {
    pub(crate) fn from_tag(locale: &str) -> Self {
        if locale.trim().to_ascii_lowercase().starts_with("zh") {
            Self::ZhHans
        } else {
            Self::En
        }
    }

    pub(crate) const fn is_zh(self) -> bool {
        matches!(self, Self::ZhHans)
    }
}

pub(crate) fn biometric_prompt_text(kind: KeychainPromptKind, locale: &str) -> &'static str {
    match (kind, ResolvedLocale::from_tag(locale)) {
        (KeychainPromptKind::Access, ResolvedLocale::ZhHans) => "验证身份以解锁密码库",
        (KeychainPromptKind::Access, ResolvedLocale::En) => "Authenticate to unlock the vault",
        (KeychainPromptKind::Enroll, ResolvedLocale::ZhHans) => "验证身份以开启快速解锁",
        (KeychainPromptKind::Enroll, ResolvedLocale::En) => "Authenticate to enable quick unlock",
    }
}

pub(crate) fn fallback_save_name(extensions: &[String], locale: &str) -> &'static str {
    let is_log = extensions
        .iter()
        .any(|ext| ext.trim().eq_ignore_ascii_case("log"));
    if is_log {
        "keeva-diagnostics.log"
    } else if ResolvedLocale::from_tag(locale).is_zh() {
        "未命名文件"
    } else {
        "Untitled"
    }
}

pub(crate) fn menu_item_label(id: &str, locale: &str) -> Option<&'static str> {
    let zh = ResolvedLocale::from_tag(locale).is_zh();
    Some(match id {
        "openMain" if zh => "打开主窗口",
        "openMain" => "Open Main Window",
        "generator" if zh => "生成密码",
        "generator" => "Password Generator",
        "lock" if zh => "锁定密码库",
        "lock" => "Lock Vault",
        "appSettings" if zh => "应用设置…",
        "appSettings" => "Settings…",
        "quit" if zh => "退出 Keeva",
        "quit" => "Quit Keeva",
        _ => return None,
    })
}

fn status_title_suffix(key: &str, locale: &str) -> Option<&'static str> {
    let zh = ResolvedLocale::from_tag(locale).is_zh();
    Some(match key {
        "noVault" if zh => "未选择密码库",
        "noVault" => "No Vault Selected",
        "locked" if zh => "已锁定",
        "locked" => "Locked",
        "unlocked" if zh => "已解锁",
        "unlocked" => "Unlocked",
        "unlockedReadOnly" if zh => "已解锁 · 只读",
        "unlockedReadOnly" => "Unlocked · Read-only",
        _ => return None,
    })
}

pub(crate) fn format_status_header(raw_header: &str, locale: &str) -> String {
    let zh = ResolvedLocale::from_tag(locale).is_zh();
    if raw_header == StatusTitleKind::NoVault.key() {
        return status_title_suffix(raw_header, locale)
            .unwrap_or(raw_header)
            .to_owned();
    }
    if let Some(label) = status_title_suffix(raw_header, locale) {
        let unnamed = if zh {
            "未命名密码库"
        } else {
            "Untitled Vault"
        };
        return format!("{unnamed} · {label}");
    }
    if let Some((vault_name, key)) = raw_header.rsplit_once(" · ")
        && let Some(label) = status_title_suffix(key, locale)
    {
        let trimmed = vault_name.trim();
        let name = if trimmed.is_empty() {
            if zh {
                "未命名密码库"
            } else {
                "Untitled Vault"
            }
        } else {
            trimmed
        };
        return format!("{name} · {label}");
    }
    raw_header.to_owned()
}

pub(crate) fn format_status_item(item: StatusItem, locale: &str) -> StatusItem {
    let header = format_status_header(&item.header, locale);
    let actions = item
        .actions
        .into_iter()
        .map(|action| {
            let title = menu_item_label(&action.id, locale)
                .map(str::to_owned)
                .unwrap_or(action.title);
            StatusItemAction { title, ..action }
        })
        .collect();
    StatusItem {
        header,
        primary_reference: item.primary_reference,
        actions,
    }
}

#[allow(dead_code)]
pub(crate) const STATUS_ACTION_IDS: [&str; 5] = [
    MenuItemAction::OpenMain.id(),
    MenuItemAction::Generator.id(),
    MenuItemAction::Lock.id(),
    MenuItemAction::AppSettings.id(),
    MenuItemAction::Quit.id(),
];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_status_headers_and_prompts_for_zh_and_en() {
        assert_eq!(format_status_header("noVault", "zh-CN"), "未选择密码库");
        assert_eq!(
            format_status_header("work.kdbx · unlockedReadOnly", "zh-CN"),
            "work.kdbx · 已解锁 · 只读"
        );
        assert_eq!(
            format_status_header("work.kdbx · locked", "en-US"),
            "work.kdbx · Locked"
        );
        assert_eq!(
            format_status_header("unlocked", "zh-CN"),
            "未命名密码库 · 已解锁"
        );
        assert_eq!(
            biometric_prompt_text(KeychainPromptKind::Access, "zh"),
            "验证身份以解锁密码库"
        );
        assert_eq!(
            biometric_prompt_text(KeychainPromptKind::Enroll, "en"),
            "Authenticate to enable quick unlock"
        );
        assert_eq!(
            fallback_save_name(&["log".into()], "zh"),
            "keeva-diagnostics.log"
        );
        assert_eq!(fallback_save_name(&["kdbx".into()], "zh"), "未命名文件");
        assert_eq!(fallback_save_name(&["kdbx".into()], "en"), "Untitled");

        let item = format_status_item(
            StatusItem {
                header: "demo · locked".into(),
                primary_reference: "r1".into(),
                actions: vec![StatusItemAction {
                    id: "openMain".into(),
                    title: "openMain".into(),
                    enabled: true,
                    reference: "r1".into(),
                    separator_before: false,
                }],
            },
            "zh-CN",
        );
        assert_eq!(item.header, "demo · 已锁定");
        assert_eq!(item.actions[0].title, "打开主窗口");

        // Unknown and empty locales default to English (matching Android values/ default).
        assert_eq!(format_status_header("noVault", ""), "No Vault Selected");
        assert_eq!(
            format_status_header("noVault", "fr-FR"),
            "No Vault Selected"
        );
        assert_eq!(fallback_save_name(&["kdbx".into()], ""), "Untitled");
        assert_eq!(
            biometric_prompt_text(KeychainPromptKind::Access, "de-DE"),
            "Authenticate to unlock the vault"
        );
        assert_eq!(
            biometric_prompt_text(KeychainPromptKind::Enroll, "zh-Hans"),
            "验证身份以开启快速解锁"
        );
    }
}
