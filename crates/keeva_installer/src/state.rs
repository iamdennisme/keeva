//! Pure installer UI state and command protocol.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InstallScope {
    CurrentUser,
    AllUsers,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Screen {
    Install,
    Upgrade,
    Conflict,
    Progress,
    Done,
    Uninstall,
    Error,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DoneKind {
    Install,
    Upgrade,
    Uninstall,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UiState {
    pub screen: Screen,
    pub version: String,
    pub previous_version: Option<String>,
    pub scope: InstallScope,
    pub install_dir: String,
    #[serde(default)]
    pub dir_error: String,
    pub desktop_shortcut: bool,
    pub progress: u8,
    pub stage: String,
    pub done_kind: DoneKind,
    pub error_title: String,
    pub error_message: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum UiCommand {
    Ready,
    SetScope {
        scope: InstallScope,
    },
    SetDir {
        path: String,
        #[serde(default)]
        append_app_dir: bool,
    },
    SetShortcut {
        enabled: bool,
    },
    StartInstall,
    CloseAndContinue,
    StartUninstall,
    LaunchAndClose,
    Close,
    Drag,
    Browse,
    Resize {
        height: u32,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum UiResponse {
    State { state: UiState },
    CloseWindow,
    Noop,
}

impl UiState {
    pub fn initial_install(version: String, scope: InstallScope, install_dir: String) -> Self {
        Self {
            screen: Screen::Install,
            version,
            previous_version: None,
            scope,
            install_dir,
            dir_error: String::new(),
            desktop_shortcut: false,
            progress: 0,
            stage: String::new(),
            done_kind: DoneKind::Install,
            error_title: String::new(),
            error_message: String::new(),
        }
    }

    pub fn initial_upgrade(
        version: String,
        previous_version: String,
        scope: InstallScope,
        install_dir: String,
    ) -> Self {
        Self {
            screen: Screen::Upgrade,
            version,
            previous_version: Some(previous_version),
            scope,
            install_dir,
            dir_error: String::new(),
            desktop_shortcut: false,
            progress: 0,
            stage: String::new(),
            done_kind: DoneKind::Upgrade,
            error_title: String::new(),
            error_message: String::new(),
        }
    }

    pub fn initial_uninstall(version: String, scope: InstallScope, install_dir: String) -> Self {
        Self {
            screen: Screen::Uninstall,
            version,
            previous_version: None,
            scope,
            install_dir,
            dir_error: String::new(),
            desktop_shortcut: false,
            progress: 0,
            stage: String::new(),
            done_kind: DoneKind::Uninstall,
            error_title: String::new(),
            error_message: String::new(),
        }
    }

    pub fn set_error(&mut self, title: impl Into<String>, message: impl Into<String>) {
        self.screen = Screen::Error;
        self.error_title = title.into();
        self.error_message = message.into();
    }
}
