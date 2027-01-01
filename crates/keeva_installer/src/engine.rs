//! Core installer orchestration and Windows host operations adapter.

use std::path::Path;

use crate::cli::InstallerArgs;
use crate::state::{DoneKind, InstallScope, Screen, UiCommand, UiResponse, UiState};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum InstallerLocale {
    #[default]
    En,
    ZhHans,
}

impl InstallerLocale {
    pub fn detect() -> Self {
        #[cfg(target_os = "windows")]
        {
            #[link(name = "kernel32")]
            unsafe extern "system" {
                fn GetUserDefaultUILanguage() -> u16;
            }
            Self::from_windows_lang_id(unsafe { GetUserDefaultUILanguage() })
        }
        #[cfg(not(target_os = "windows"))]
        {
            Self::En
        }
    }

    pub fn from_windows_lang_id(lang_id: u16) -> Self {
        const LANG_CHINESE: u16 = 0x04;
        if (lang_id & 0x03ff) == LANG_CHINESE {
            Self::ZhHans
        } else {
            Self::En
        }
    }

    pub fn cross_scope_error(self) -> &'static str {
        match self {
            Self::En => {
                "Keeva is already installed for a different scope. Uninstall it first and try again."
            }
            Self::ZhHans => "已安装其他范围的 Keeva，请先卸载后重试。",
        }
    }

    pub fn stage_preparing(self) -> &'static str {
        match self {
            Self::En => "Preparing…",
            Self::ZhHans => "准备中…",
        }
    }

    pub fn stage_closing(self) -> &'static str {
        match self {
            Self::En => "Closing running Keeva…",
            Self::ZhHans => "正在关闭正在运行的 Keeva…",
        }
    }

    pub fn stage_copying(self) -> &'static str {
        match self {
            Self::En => "Installing application files…",
            Self::ZhHans => "正在安装应用文件…",
        }
    }

    pub fn stage_configuring(self) -> &'static str {
        match self {
            Self::En => "Finishing system configuration…",
            Self::ZhHans => "正在完成系统配置…",
        }
    }

    pub fn stage_removing(self) -> &'static str {
        match self {
            Self::En => "Removing application files…",
            Self::ZhHans => "正在移除应用文件…",
        }
    }

    pub fn stage_cleaning(self) -> &'static str {
        match self {
            Self::En => "Cleaning up system shortcuts…",
            Self::ZhHans => "正在清理系统快捷入口…",
        }
    }

    pub fn permission_denied(self) -> &'static str {
        match self {
            Self::En => "Administrator permission is required to continue. Please try again.",
            Self::ZhHans => "需要管理员权限才能继续，请重试。",
        }
    }

    pub fn err_cannot_install(self) -> &'static str {
        match self {
            Self::En => "Cannot Continue Installation",
            Self::ZhHans => "无法继续安装",
        }
    }

    pub fn err_install_incomplete(self) -> &'static str {
        match self {
            Self::En => "Installation Incomplete",
            Self::ZhHans => "安装未完成",
        }
    }

    pub fn err_cannot_uninstall(self) -> &'static str {
        match self {
            Self::En => "Cannot Continue Uninstall",
            Self::ZhHans => "无法继续卸载",
        }
    }

    pub fn err_uninstall_incomplete(self) -> &'static str {
        match self {
            Self::En => "Uninstall Incomplete",
            Self::ZhHans => "卸载未完成",
        }
    }

    pub fn invalid_install_dir_error(self) -> &'static str {
        match self {
            Self::En => {
                "Choose a valid folder path such as D:\\Program Files\\Keeva. Drive roots and system folders cannot be used."
            }
            Self::ZhHans => {
                "请选择有效的安装目录（例如 D:\\Program Files\\Keeva），不能直接安装到磁盘根目录或系统目录。"
            }
        }
    }

    pub fn unsafe_uninstall_dir_error(self) -> &'static str {
        match self {
            Self::En => {
                "Cannot remove the selected installation folder because it points to a system or root directory."
            }
            Self::ZhHans => "无法删除该安装目录：路径指向磁盘根目录或系统目录。",
        }
    }
}

/// Normalizes a folder selected via the directory picker by appending `\Keeva`
/// when the final path segment is not already `Keeva` (ASCII case-insensitive).
pub fn normalize_browsed_install_dir(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let normalized = trimmed.replace('/', "\\");
    let bytes = normalized.as_bytes();
    if bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':' {
        let drive = (bytes[0] as char).to_ascii_uppercase();
        if bytes.len() == 2 {
            return format!("{drive}:\\Keeva");
        }
        if bytes[2] == b'\\' {
            let mut segments: Vec<&str> = normalized[3..]
                .split('\\')
                .filter(|seg| !seg.is_empty())
                .collect();
            let already_named = segments
                .last()
                .is_some_and(|last| last.eq_ignore_ascii_case("keeva"));
            if !already_named {
                segments.push("Keeva");
            }
            return format!("{drive}:\\{}", segments.join("\\"));
        }
    }
    normalized.trim_end_matches('\\').to_owned()
}

/// Validates and canonicalizes a Windows absolute installation path, rejecting
/// drive roots, relative/UNC paths, traversal segments, illegal characters,
/// and shared system/user folders.
pub fn validate_install_dir(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let normalized = trimmed.replace('/', "\\");
    let bytes = normalized.as_bytes();
    if bytes.len() < 4 || !bytes[0].is_ascii_alphabetic() || bytes[1] != b':' || bytes[2] != b'\\' {
        return None;
    }
    let rest = &normalized[3..];
    for ch in rest.chars() {
        if (ch as u32) < 0x20 || matches!(ch, '"' | '<' | '>' | '|' | '?' | '*' | ':') {
            return None;
        }
    }
    let without_trailing = rest.trim_end_matches('\\');
    if without_trailing.is_empty() {
        return None;
    }
    let segments: Vec<&str> = without_trailing.split('\\').collect();
    for seg in &segments {
        if seg.is_empty() || *seg == "." || *seg == ".." || seg.ends_with('.') || seg.ends_with(' ')
        {
            return None;
        }
    }
    let lower: Vec<String> = segments.iter().map(|s| s.to_ascii_lowercase()).collect();
    let refs: Vec<&str> = lower.iter().map(String::as_str).collect();
    let is_forbidden = matches!(
        refs.as_slice(),
        ["windows"]
            | ["windows", "system32"]
            | ["windows", "syswow64"]
            | ["program files"]
            | ["program files (x86)"]
            | ["programdata"]
            | ["users"]
            | ["users", _]
            | ["users", _, "desktop"]
            | ["users", _, "documents"]
            | ["users", _, "downloads"]
            | ["users", _, "appdata"]
            | ["users", _, "appdata", "local"]
            | ["users", _, "appdata", "roaming"]
            | ["users", _, "appdata", "local", "programs"]
    );
    if is_forbidden {
        return None;
    }
    let drive = (bytes[0] as char).to_ascii_uppercase();
    Some(format!("{drive}:\\{}", segments.join("\\")))
}

/// Returns whether a directory is safe to recursively delete during uninstall.
pub fn is_safe_uninstall_dir(raw: &str) -> bool {
    validate_install_dir(raw).is_some()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InstalledRecord {
    pub version: String,
    pub install_dir: String,
    pub scope: InstallScope,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SystemError {
    PermissionDenied,
    Message(String),
}

impl SystemError {
    pub fn display_text(&self) -> String {
        self.display_text_for(InstallerLocale::detect())
    }

    pub fn display_text_for(&self, locale: InstallerLocale) -> String {
        match self {
            Self::PermissionDenied => locale.permission_denied().to_owned(),
            Self::Message(msg) => msg.clone(),
        }
    }
}

pub trait SystemOps {
    fn default_install_dir(&self, scope: InstallScope) -> String;
    fn is_elevated(&self) -> bool;
    fn installed_info(&self, scope: InstallScope) -> Option<InstalledRecord>;
    fn running_processes(&self) -> bool;
    fn close_running_processes(&self) -> Result<(), SystemError>;
    fn extract_payload(&self, install_dir: &str) -> Result<(), SystemError>;
    fn extract_payload_with_progress(
        &self,
        install_dir: &str,
        _on_progress: &mut dyn FnMut(usize, usize, &str),
    ) -> Result<(), SystemError> {
        self.extract_payload(install_dir)
    }
    fn write_uninstaller_copy(&self, install_dir: &str) -> Result<String, SystemError>;
    fn register_shortcuts(
        &self,
        scope: InstallScope,
        install_dir: &str,
        desktop_shortcut: bool,
    ) -> Result<(), SystemError>;
    fn remove_shortcuts(&self, scope: InstallScope) -> Result<(), SystemError>;
    fn write_system_registry(
        &self,
        scope: InstallScope,
        version: &str,
        install_dir: &str,
        uninstaller_path: &str,
    ) -> Result<(), SystemError>;
    fn remove_system_registry(&self, scope: InstallScope) -> Result<(), SystemError>;
    fn register_browser_host(
        &self,
        scope: InstallScope,
        install_dir: &str,
    ) -> Result<(), SystemError>;
    fn unregister_browser_host(
        &self,
        scope: InstallScope,
        install_dir: &str,
    ) -> Result<(), SystemError>;
    fn relaunch_elevated(&self, args: &[String]) -> Result<(), SystemError>;
    fn launch_app(&self, install_dir: &str) -> Result<(), SystemError>;
    fn schedule_remove_install_dir(&self, install_dir: &str) -> Result<(), SystemError>;
}

pub struct InstallerEngine<S: SystemOps> {
    pub ops: S,
    pub args: InstallerArgs,
    pub state: UiState,
    locale: InstallerLocale,
    pending_action: PendingAction,
    auto_start_elevated: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PendingAction {
    Install,
    Uninstall,
}

impl<S: SystemOps> InstallerEngine<S> {
    pub fn new(ops: S, args: InstallerArgs, version: String) -> Self {
        Self::new_with_locale(ops, args, version, InstallerLocale::detect())
    }

    pub fn new_with_locale(
        ops: S,
        args: InstallerArgs,
        version: String,
        locale: InstallerLocale,
    ) -> Self {
        let initial_scope = if args.all_users {
            InstallScope::AllUsers
        } else {
            InstallScope::CurrentUser
        };

        let (mut state, pending_action) = if args.uninstall {
            let record = ops
                .installed_info(initial_scope)
                .or_else(|| ops.installed_info(opposite_scope(initial_scope)));
            let scope = record.as_ref().map_or(initial_scope, |r| r.scope);
            let dir = args
                .uninstall_dir
                .as_ref()
                .map(|p| p.to_string_lossy().into_owned())
                .or_else(|| record.as_ref().map(|r| r.install_dir.clone()))
                .unwrap_or_else(|| ops.default_install_dir(scope));
            (
                UiState::initial_uninstall(version, scope, dir),
                PendingAction::Uninstall,
            )
        } else {
            let same_scope = ops.installed_info(initial_scope);
            let other_scope = ops.installed_info(opposite_scope(initial_scope));
            let has_other_scope = other_scope.is_some();
            let adopted = same_scope.or_else(|| (!args.all_users).then_some(other_scope).flatten());
            if let Some(existing) = adopted {
                let dir = args
                    .install_dir
                    .as_ref()
                    .map(|p| p.to_string_lossy().into_owned())
                    .unwrap_or(existing.install_dir);
                let mut state =
                    UiState::initial_upgrade(version, existing.version, existing.scope, dir);
                state.desktop_shortcut = args.desktop_shortcut;
                (state, PendingAction::Install)
            } else if has_other_scope {
                let mut state = UiState::initial_install(
                    version,
                    initial_scope,
                    ops.default_install_dir(initial_scope),
                );
                state.set_error(locale.err_cannot_install(), locale.cross_scope_error());
                (state, PendingAction::Install)
            } else {
                let dir = args
                    .install_dir
                    .as_ref()
                    .map(|p| p.to_string_lossy().into_owned())
                    .unwrap_or_else(|| ops.default_install_dir(initial_scope));
                let mut state = UiState::initial_install(version, initial_scope, dir);
                state.desktop_shortcut = args.desktop_shortcut;
                (state, PendingAction::Install)
            }
        };

        let auto_start_elevated = args.elevated_relaunch && !args.silent && ops.is_elevated();
        if auto_start_elevated && state.screen != Screen::Error {
            // Start elevated relaunch directly on the progress screen so the
            // user never sees the Install/Upgrade screen flash a second time.
            state.screen = Screen::Progress;
            state.progress = 5;
            state.stage = locale.stage_preparing().to_owned();
        }
        Self {
            ops,
            args,
            state,
            locale,
            pending_action,
            auto_start_elevated,
        }
    }

    pub fn handle_command(&mut self, command: UiCommand) -> UiResponse {
        self.handle_command_with_progress(command, |_| {})
    }

    pub fn handle_command_with_progress(
        &mut self,
        command: UiCommand,
        mut on_progress: impl FnMut(&UiState),
    ) -> UiResponse {
        match command {
            UiCommand::Ready => {
                if self.auto_start_elevated {
                    self.auto_start_elevated = false;
                    match self.pending_action {
                        PendingAction::Install => self
                            .begin_install_with_progress(self.args.close_running, &mut on_progress),
                        PendingAction::Uninstall => self.begin_uninstall_with_progress(
                            self.args.close_running,
                            &mut on_progress,
                        ),
                    }
                } else {
                    UiResponse::State {
                        state: self.state.clone(),
                    }
                }
            }
            UiCommand::Drag | UiCommand::Browse | UiCommand::Resize { .. } => UiResponse::State {
                state: self.state.clone(),
            },
            UiCommand::Close => UiResponse::CloseWindow,
            UiCommand::SetScope { scope } => {
                if self.state.screen == Screen::Install {
                    self.state.scope = scope;
                    self.state.install_dir = self.ops.default_install_dir(scope);
                    self.state.dir_error.clear();
                }
                UiResponse::State {
                    state: self.state.clone(),
                }
            }
            UiCommand::SetDir {
                path,
                append_app_dir,
            } => {
                if self.state.screen == Screen::Install {
                    let next = if append_app_dir {
                        normalize_browsed_install_dir(&path)
                    } else {
                        path.trim().to_owned()
                    };
                    self.state.install_dir = next;
                    if validate_install_dir(&self.state.install_dir).is_some() {
                        self.state.dir_error.clear();
                    } else {
                        self.state.dir_error = self.locale.invalid_install_dir_error().to_owned();
                    }
                }
                UiResponse::State {
                    state: self.state.clone(),
                }
            }
            UiCommand::SetShortcut { enabled } => {
                if self.state.screen == Screen::Install {
                    self.state.desktop_shortcut = enabled;
                }
                UiResponse::State {
                    state: self.state.clone(),
                }
            }
            UiCommand::StartInstall => {
                self.pending_action = PendingAction::Install;
                self.begin_install_with_progress(false, &mut on_progress)
            }
            UiCommand::StartUninstall => {
                self.pending_action = PendingAction::Uninstall;
                self.begin_uninstall_with_progress(false, &mut on_progress)
            }
            UiCommand::CloseAndContinue => match self.pending_action {
                PendingAction::Install => self.begin_install_with_progress(true, &mut on_progress),
                PendingAction::Uninstall => {
                    self.begin_uninstall_with_progress(true, &mut on_progress)
                }
            },
            UiCommand::LaunchAndClose => {
                let _ = self.ops.launch_app(&self.state.install_dir);
                UiResponse::CloseWindow
            }
        }
    }

    pub fn run_silent(&mut self) -> Result<(), SystemError> {
        let mut noop = |_: &UiState| {};
        if self.args.uninstall {
            if !is_safe_uninstall_dir(&self.state.install_dir) {
                return Err(SystemError::Message(
                    self.locale.unsafe_uninstall_dir_error().to_owned(),
                ));
            }
            if let Some(res) = self.maybe_relaunch_silent_elevated(true) {
                return res;
            }
            self.execute_uninstall_with_progress(true, &mut noop)?;
        } else {
            let clean = validate_install_dir(&self.state.install_dir).ok_or_else(|| {
                SystemError::Message(self.locale.invalid_install_dir_error().to_owned())
            })?;
            self.state.install_dir = clean;
            if self
                .ops
                .installed_info(opposite_scope(self.state.scope))
                .is_some()
                && self.ops.installed_info(self.state.scope).is_none()
            {
                return Err(SystemError::Message(
                    self.locale.cross_scope_error().to_owned(),
                ));
            }
            if let Some(res) = self.maybe_relaunch_silent_elevated(false) {
                return res;
            }
            self.execute_install_with_progress(true, &mut noop)?;
            if self.args.launch_after_install {
                let _ = self.ops.launch_app(&self.state.install_dir);
            }
        }
        Ok(())
    }

    fn maybe_relaunch_silent_elevated(&self, uninstall: bool) -> Option<Result<(), SystemError>> {
        if self.state.scope != InstallScope::AllUsers || self.ops.is_elevated() {
            return None;
        }
        if self.args.elevated_relaunch {
            return Some(Err(SystemError::PermissionDenied));
        }
        let mut relaunch_args = self.args.clone();
        relaunch_args.all_users = true;
        relaunch_args.silent = true;
        relaunch_args.close_running = true;
        relaunch_args.desktop_shortcut = self.state.desktop_shortcut;
        relaunch_args.uninstall = uninstall;
        let elevated = relaunch_args.to_elevated_args(&self.state.install_dir);
        Some(self.ops.relaunch_elevated(&elevated))
    }

    fn begin_install_with_progress(
        &mut self,
        force_close: bool,
        on_progress: &mut dyn FnMut(&UiState),
    ) -> UiResponse {
        match validate_install_dir(&self.state.install_dir) {
            Some(clean) => {
                self.state.install_dir = clean;
                self.state.dir_error.clear();
            }
            None => {
                let msg = self.locale.invalid_install_dir_error().to_owned();
                if self.state.screen == Screen::Install {
                    self.state.dir_error = msg;
                } else {
                    self.state.set_error(self.locale.err_cannot_install(), msg);
                }
                return UiResponse::State {
                    state: self.state.clone(),
                };
            }
        }
        if self
            .ops
            .installed_info(opposite_scope(self.state.scope))
            .is_some()
            && self.ops.installed_info(self.state.scope).is_none()
        {
            self.state.set_error(
                self.locale.err_cannot_install(),
                self.locale.cross_scope_error(),
            );
            return UiResponse::State {
                state: self.state.clone(),
            };
        }
        if !force_close && self.ops.running_processes() {
            self.state.screen = Screen::Conflict;
            return UiResponse::State {
                state: self.state.clone(),
            };
        }
        if self.state.scope == InstallScope::AllUsers && !self.ops.is_elevated() {
            let mut relaunch_args = self.args.clone();
            relaunch_args.all_users = true;
            relaunch_args.desktop_shortcut = self.state.desktop_shortcut;
            relaunch_args.close_running = force_close;
            let elevated = relaunch_args.to_elevated_args(&self.state.install_dir);
            return match self.ops.relaunch_elevated(&elevated) {
                Ok(()) => UiResponse::CloseWindow,
                Err(err) => {
                    self.state.set_error(
                        self.locale.err_cannot_install(),
                        err.display_text_for(self.locale),
                    );
                    UiResponse::State {
                        state: self.state.clone(),
                    }
                }
            };
        }
        if let Err(err) = self.execute_install_with_progress(force_close, on_progress) {
            self.state.set_error(
                self.locale.err_install_incomplete(),
                err.display_text_for(self.locale),
            );
        }
        UiResponse::State {
            state: self.state.clone(),
        }
    }

    fn begin_uninstall_with_progress(
        &mut self,
        force_close: bool,
        on_progress: &mut dyn FnMut(&UiState),
    ) -> UiResponse {
        if !force_close && self.ops.running_processes() {
            self.state.screen = Screen::Conflict;
            return UiResponse::State {
                state: self.state.clone(),
            };
        }
        if self.state.scope == InstallScope::AllUsers && !self.ops.is_elevated() {
            let mut relaunch_args = self.args.clone();
            relaunch_args.uninstall = true;
            relaunch_args.all_users = true;
            relaunch_args.close_running = force_close;
            let elevated = relaunch_args.to_elevated_args(&self.state.install_dir);
            return match self.ops.relaunch_elevated(&elevated) {
                Ok(()) => UiResponse::CloseWindow,
                Err(err) => {
                    self.state.set_error(
                        self.locale.err_cannot_uninstall(),
                        err.display_text_for(self.locale),
                    );
                    UiResponse::State {
                        state: self.state.clone(),
                    }
                }
            };
        }
        if let Err(err) = self.execute_uninstall_with_progress(force_close, on_progress) {
            self.state.set_error(
                self.locale.err_uninstall_incomplete(),
                err.display_text_for(self.locale),
            );
        }
        UiResponse::State {
            state: self.state.clone(),
        }
    }

    fn execute_install_with_progress(
        &mut self,
        close_running: bool,
        on_progress: &mut dyn FnMut(&UiState),
    ) -> Result<(), SystemError> {
        let is_upgrade = self.state.previous_version.is_some();
        self.state.done_kind = if is_upgrade {
            DoneKind::Upgrade
        } else {
            DoneKind::Install
        };
        self.state.screen = Screen::Progress;
        if close_running && self.ops.running_processes() {
            self.state.stage = self.locale.stage_closing().to_owned();
            self.state.progress = 12;
            on_progress(&self.state);
            self.ops.close_running_processes()?;
        }
        self.state.stage = self.locale.stage_copying().to_owned();
        self.state.progress = 15;
        on_progress(&self.state);
        let dir = self.state.install_dir.clone();
        let mut last_pct = self.state.progress;
        let state_ref = &mut self.state;
        self.ops
            .extract_payload_with_progress(&dir, &mut |done, total, _| {
                if total == 0 {
                    return;
                }
                let scaled = 15u8.saturating_add(((done.min(total) * 70) / total) as u8);
                if scaled > last_pct {
                    last_pct = scaled;
                    state_ref.progress = scaled;
                    on_progress(state_ref);
                }
            })?;
        let uninstaller = self.ops.write_uninstaller_copy(&dir)?;

        self.state.stage = self.locale.stage_configuring().to_owned();
        self.state.progress = 90;
        on_progress(&self.state);
        self.ops
            .register_shortcuts(self.state.scope, &dir, self.state.desktop_shortcut)?;
        self.ops.write_system_registry(
            self.state.scope,
            &self.state.version,
            &dir,
            &uninstaller,
        )?;
        self.ops.register_browser_host(self.state.scope, &dir)?;

        self.state.progress = 100;
        self.state.screen = Screen::Done;
        Ok(())
    }

    fn execute_uninstall_with_progress(
        &mut self,
        close_running: bool,
        on_progress: &mut dyn FnMut(&UiState),
    ) -> Result<(), SystemError> {
        self.state.done_kind = DoneKind::Uninstall;
        self.state.screen = Screen::Progress;
        if close_running && self.ops.running_processes() {
            self.state.stage = self.locale.stage_closing().to_owned();
            self.state.progress = 15;
            on_progress(&self.state);
            self.ops.close_running_processes()?;
        }
        let dir = self.state.install_dir.clone();
        if !is_safe_uninstall_dir(&dir) {
            return Err(SystemError::Message(
                self.locale.unsafe_uninstall_dir_error().to_owned(),
            ));
        }
        self.state.stage = self.locale.stage_cleaning().to_owned();
        self.state.progress = 45;
        on_progress(&self.state);
        self.ops.unregister_browser_host(self.state.scope, &dir)?;
        self.ops.remove_system_registry(self.state.scope)?;
        self.ops.remove_shortcuts(self.state.scope)?;

        self.state.stage = self.locale.stage_removing().to_owned();
        self.state.progress = 85;
        on_progress(&self.state);
        self.ops.schedule_remove_install_dir(&dir)?;

        self.state.progress = 100;
        self.state.screen = Screen::Done;
        Ok(())
    }
}

pub fn opposite_scope(scope: InstallScope) -> InstallScope {
    match scope {
        InstallScope::CurrentUser => InstallScope::AllUsers,
        InstallScope::AllUsers => InstallScope::CurrentUser,
    }
}

pub fn register_windows_browser_host(
    install_dir: &Path,
    all_users: bool,
) -> Result<(), SystemError> {
    use keeva_native_host::browser_host::{BrowserHostRegistrar, HostRegistrationTarget};
    #[cfg(target_os = "windows")]
    {
        use keeva_native_host::browser_host::{
            BrowserHostRegistry, ChromeRegistrar, EdgeRegistrar, FirefoxRegistrar,
        };
        let helper = install_dir.join("KeevaNativeMessagingHost.exe");
        let target = HostRegistrationTarget::default_for_helper(helper);
        let registrars: Vec<Box<dyn BrowserHostRegistrar>> = vec![
            Box::new(ChromeRegistrar::for_windows_install(
                install_dir.to_path_buf(),
                all_users,
            )),
            Box::new(EdgeRegistrar::for_windows_install(
                install_dir.to_path_buf(),
                all_users,
            )),
            Box::new(FirefoxRegistrar::for_windows_install(
                install_dir.to_path_buf(),
                all_users,
            )),
        ];
        BrowserHostRegistry::new(registrars)
            .register_all(&target)
            .map_err(|e| SystemError::Message(format!("browser host registration failed: {e:?}")))
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = (
            install_dir,
            all_users,
            std::any::type_name::<dyn BrowserHostRegistrar>(),
        );
        let _ = HostRegistrationTarget::default_for_helper(
            install_dir.join("KeevaNativeMessagingHost.exe"),
        );
        Ok(())
    }
}

pub fn unregister_windows_browser_host(
    install_dir: &Path,
    all_users: bool,
) -> Result<(), SystemError> {
    #[cfg(target_os = "windows")]
    {
        use keeva_native_host::browser_host::{
            BrowserHostRegistrar, BrowserHostRegistry, ChromeRegistrar, DEFAULT_HOST_ID,
            EdgeRegistrar, FirefoxRegistrar,
        };
        let registrars: Vec<Box<dyn BrowserHostRegistrar>> = vec![
            Box::new(ChromeRegistrar::for_windows_install(
                install_dir.to_path_buf(),
                all_users,
            )),
            Box::new(EdgeRegistrar::for_windows_install(
                install_dir.to_path_buf(),
                all_users,
            )),
            Box::new(FirefoxRegistrar::for_windows_install(
                install_dir.to_path_buf(),
                all_users,
            )),
        ];
        BrowserHostRegistry::new(registrars)
            .unregister_all(DEFAULT_HOST_ID)
            .map_err(|e| SystemError::Message(format!("unregister failed: {e:?}")))
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = (install_dir, all_users);
        Ok(())
    }
}

#[cfg(target_os = "windows")]
pub mod win32 {
    use std::ffi::c_void;
    use std::fs;
    use std::os::windows::process::CommandExt;
    use std::path::{Path, PathBuf};
    use std::process::Command;
    use std::ptr;

    use super::{
        InstalledRecord, SystemError, SystemOps, build_windows_command_line_args,
        register_windows_browser_host, unregister_windows_browser_host,
    };
    use crate::payload::extract_embedded_payload;
    use crate::state::InstallScope;

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    fn silent_command(program: &str) -> Command {
        let mut cmd = Command::new(program);
        cmd.creation_flags(CREATE_NO_WINDOW);
        cmd
    }

    type HKey = *mut c_void;
    type Handle = *mut c_void;
    type LStatus = i32;
    type Dword = u32;
    type Bool = i32;

    const HKEY_CURRENT_USER: HKey = 0x8000_0001usize as HKey;
    const HKEY_LOCAL_MACHINE: HKey = 0x8000_0002usize as HKey;
    const KEY_READ: Dword = 0x0002_0019;
    const KEY_WRITE: Dword = 0x0002_0006;
    const KEY_WOW64_64KEY: Dword = 0x0100;
    const REG_SZ: Dword = 1;
    const ERROR_SUCCESS: LStatus = 0;
    const ERROR_FILE_NOT_FOUND: LStatus = 2;
    const TOKEN_ASSIGN_PRIMARY: Dword = 0x0001;
    const TOKEN_DUPLICATE: Dword = 0x0002;
    const TOKEN_QUERY: Dword = 0x0008;
    const TOKEN_ADJUST_DEFAULT: Dword = 0x0080;
    const TOKEN_ELEVATION_CLASS: Dword = 20;
    const PROCESS_QUERY_LIMITED_INFORMATION: Dword = 0x1000;
    const SECURITY_IMPERSONATION: Dword = 2;
    const TOKEN_PRIMARY: Dword = 1;
    const SW_SHOWNORMAL: i32 = 1;
    const STARTF_USESHOWWINDOW: Dword = 0x0000_0001;
    const UNINSTALL_SUBKEY: &str =
        "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\tech.taicheng.keeva";
    const URI_SUBKEY: &str = "Software\\Classes\\keeva";
    const UNINSTALL_EXE_NAME: &str = "KeevaUninstall.exe";

    #[repr(C)]
    struct StartupInfoW {
        cb: Dword,
        lp_reserved: *mut u16,
        lp_desktop: *mut u16,
        lp_title: *mut u16,
        dw_x: Dword,
        dw_y: Dword,
        dw_x_size: Dword,
        dw_y_size: Dword,
        dw_x_count_chars: Dword,
        dw_y_count_chars: Dword,
        dw_fill_attribute: Dword,
        dw_flags: Dword,
        w_show_window: u16,
        cb_reserved2: u16,
        lp_reserved2: *mut u8,
        h_std_input: Handle,
        h_std_output: Handle,
        h_std_error: Handle,
    }

    #[repr(C)]
    struct ProcessInformation {
        h_process: Handle,
        h_thread: Handle,
        dw_process_id: Dword,
        dw_thread_id: Dword,
    }

    struct OwnedHandle(Handle);

    impl Drop for OwnedHandle {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe {
                    CloseHandle(self.0);
                }
            }
        }
    }

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> Handle;
        fn OpenProcess(access: Dword, inherit: Bool, pid: Dword) -> Handle;
        fn CloseHandle(h: Handle) -> Bool;
    }

    #[link(name = "user32")]
    unsafe extern "system" {
        fn GetShellWindow() -> Handle;
        fn GetWindowThreadProcessId(hwnd: Handle, pid: *mut Dword) -> Dword;
    }

    #[link(name = "advapi32")]
    unsafe extern "system" {
        fn OpenProcessToken(proc_h: Handle, access: Dword, token: *mut Handle) -> Bool;
        fn DuplicateTokenEx(
            existing_token: Handle,
            desired_access: Dword,
            token_attributes: *const c_void,
            impersonation_level: Dword,
            token_type: Dword,
            new_token: *mut Handle,
        ) -> Bool;
        fn CreateProcessWithTokenW(
            token: Handle,
            logon_flags: Dword,
            app_name: *const u16,
            command_line: *mut u16,
            creation_flags: Dword,
            environment: *const c_void,
            current_dir: *const u16,
            startup_info: *const StartupInfoW,
            process_info: *mut ProcessInformation,
        ) -> Bool;
        fn GetTokenInformation(
            token: Handle,
            class: Dword,
            info: *mut c_void,
            len: Dword,
            ret_len: *mut Dword,
        ) -> Bool;
        fn RegOpenKeyExW(
            key: HKey,
            subkey: *const u16,
            options: Dword,
            sam: Dword,
            result: *mut HKey,
        ) -> LStatus;
        fn RegCreateKeyExW(
            key: HKey,
            subkey: *const u16,
            reserved: Dword,
            class: *mut u16,
            options: Dword,
            sam: Dword,
            security: *const c_void,
            result: *mut HKey,
            disposition: *mut Dword,
        ) -> LStatus;
        fn RegQueryValueExW(
            key: HKey,
            name: *const u16,
            reserved: *mut Dword,
            val_type: *mut Dword,
            data: *mut u8,
            len: *mut Dword,
        ) -> LStatus;
        fn RegSetValueExW(
            key: HKey,
            name: *const u16,
            reserved: Dword,
            val_type: Dword,
            data: *const u8,
            len: Dword,
        ) -> LStatus;
        fn RegDeleteTreeW(key: HKey, subkey: *const u16) -> LStatus;
        fn RegCloseKey(key: HKey) -> LStatus;
    }

    #[link(name = "shell32")]
    unsafe extern "system" {
        fn ShellExecuteW(
            hwnd: Handle,
            op: *const u16,
            file: *const u16,
            params: *const u16,
            dir: *const u16,
            show: i32,
        ) -> isize;
    }

    fn wide_null(text: &str) -> Vec<u16> {
        text.encode_utf16().chain(std::iter::once(0)).collect()
    }

    fn root_for(scope: InstallScope) -> HKey {
        match scope {
            InstallScope::AllUsers => HKEY_LOCAL_MACHINE,
            InstallScope::CurrentUser => HKEY_CURRENT_USER,
        }
    }

    fn reg_read_string(root: HKey, subkey: &str, name: &str) -> Option<String> {
        let subkey_w = wide_null(subkey);
        let name_w = wide_null(name);
        let mut hkey: HKey = ptr::null_mut();
        if unsafe {
            RegOpenKeyExW(
                root,
                subkey_w.as_ptr(),
                0,
                KEY_READ | KEY_WOW64_64KEY,
                &mut hkey,
            )
        } != ERROR_SUCCESS
        {
            return None;
        }
        let mut byte_len: Dword = 0;
        let mut val_type: Dword = 0;
        let first = unsafe {
            RegQueryValueExW(
                hkey,
                name_w.as_ptr(),
                ptr::null_mut(),
                &mut val_type,
                ptr::null_mut(),
                &mut byte_len,
            )
        };
        if first != ERROR_SUCCESS || val_type != REG_SZ || byte_len == 0 {
            unsafe { RegCloseKey(hkey) };
            return None;
        }
        let mut buf = vec![0u8; byte_len as usize];
        let second = unsafe {
            RegQueryValueExW(
                hkey,
                name_w.as_ptr(),
                ptr::null_mut(),
                &mut val_type,
                buf.as_mut_ptr(),
                &mut byte_len,
            )
        };
        unsafe { RegCloseKey(hkey) };
        if second != ERROR_SUCCESS {
            return None;
        }
        let units: Vec<u16> = buf
            .as_chunks::<2>()
            .0
            .iter()
            .map(|c| u16::from_le_bytes(*c))
            .take_while(|&u| u != 0)
            .collect();
        String::from_utf16(&units).ok()
    }

    fn reg_write_string(
        root: HKey,
        subkey: &str,
        name: Option<&str>,
        value: &str,
    ) -> Result<(), SystemError> {
        let subkey_w = wide_null(subkey);
        let name_w = name.map(wide_null);
        let val_w = wide_null(value);
        let mut hkey: HKey = ptr::null_mut();
        let status = unsafe {
            RegCreateKeyExW(
                root,
                subkey_w.as_ptr(),
                0,
                ptr::null_mut(),
                0,
                KEY_WRITE | KEY_WOW64_64KEY,
                ptr::null(),
                &mut hkey,
                ptr::null_mut(),
            )
        };
        if status != ERROR_SUCCESS {
            return Err(SystemError::PermissionDenied);
        }
        let byte_len = (val_w.len() * std::mem::size_of::<u16>()) as Dword;
        let res = unsafe {
            RegSetValueExW(
                hkey,
                name_w.as_ref().map_or(ptr::null(), Vec::as_ptr),
                0,
                REG_SZ,
                val_w.as_ptr().cast::<u8>(),
                byte_len,
            )
        };
        unsafe { RegCloseKey(hkey) };
        if res == ERROR_SUCCESS {
            Ok(())
        } else {
            Err(SystemError::Message("registry write failed".to_owned()))
        }
    }

    fn reg_delete_tree(root: HKey, subkey: &str) -> Result<(), SystemError> {
        let subkey_w = wide_null(subkey);
        let status = unsafe { RegDeleteTreeW(root, subkey_w.as_ptr()) };
        if status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND {
            Ok(())
        } else {
            Err(SystemError::Message("registry delete failed".to_owned()))
        }
    }

    pub struct Win32SystemOps {
        pub self_exe: PathBuf,
        pub exe_bytes: Vec<u8>,
    }

    impl Win32SystemOps {
        pub fn from_current_exe() -> Result<Self, SystemError> {
            let self_exe =
                std::env::current_exe().map_err(|e| SystemError::Message(e.to_string()))?;
            let exe_bytes = fs::read(&self_exe).map_err(|e| SystemError::Message(e.to_string()))?;
            Ok(Self {
                self_exe,
                exe_bytes,
            })
        }

        fn shortcut_paths(scope: InstallScope) -> (PathBuf, PathBuf) {
            match scope {
                InstallScope::AllUsers => {
                    let program_data = std::env::var("ProgramData")
                        .unwrap_or_else(|_| r"C:\ProgramData".to_owned());
                    let public =
                        std::env::var("PUBLIC").unwrap_or_else(|_| r"C:\Users\Public".to_owned());
                    (
                        PathBuf::from(program_data)
                            .join(r"Microsoft\Windows\Start Menu\Programs\Keeva.lnk"),
                        PathBuf::from(public).join(r"Desktop\Keeva.lnk"),
                    )
                }
                InstallScope::CurrentUser => {
                    let app_data = std::env::var("APPDATA").unwrap_or_default();
                    let profile = std::env::var("USERPROFILE").unwrap_or_default();
                    (
                        PathBuf::from(app_data)
                            .join(r"Microsoft\Windows\Start Menu\Programs\Keeva.lnk"),
                        PathBuf::from(profile).join(r"Desktop\Keeva.lnk"),
                    )
                }
            }
        }
    }

    impl SystemOps for Win32SystemOps {
        fn default_install_dir(&self, scope: InstallScope) -> String {
            match scope {
                InstallScope::AllUsers => {
                    let pf = std::env::var("ProgramFiles")
                        .unwrap_or_else(|_| r"C:\Program Files".to_owned());
                    PathBuf::from(pf)
                        .join("Keeva")
                        .to_string_lossy()
                        .into_owned()
                }
                InstallScope::CurrentUser => {
                    let local = std::env::var("LOCALAPPDATA").unwrap_or_default();
                    PathBuf::from(local)
                        .join("Programs")
                        .join("Keeva")
                        .to_string_lossy()
                        .into_owned()
                }
            }
        }

        fn is_elevated(&self) -> bool {
            let mut token: Handle = ptr::null_mut();
            if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) } == 0 {
                return false;
            }
            let mut elevated: Dword = 0;
            let mut ret_len: Dword = 0;
            let ok = unsafe {
                GetTokenInformation(
                    token,
                    TOKEN_ELEVATION_CLASS,
                    (&mut elevated as *mut Dword).cast::<c_void>(),
                    std::mem::size_of::<Dword>() as Dword,
                    &mut ret_len,
                )
            };
            unsafe { CloseHandle(token) };
            ok != 0 && elevated != 0
        }

        fn installed_info(&self, scope: InstallScope) -> Option<InstalledRecord> {
            let root = root_for(scope);
            let version = reg_read_string(root, UNINSTALL_SUBKEY, "DisplayVersion")?;
            let install_dir = reg_read_string(root, UNINSTALL_SUBKEY, "InstallLocation")?;
            Some(InstalledRecord {
                version,
                install_dir,
                scope,
            })
        }

        fn running_processes(&self) -> bool {
            let output = silent_command("tasklist")
                .args(["/NH", "/FO", "CSV"])
                .output();
            let Ok(out) = output else { return false };
            let text = String::from_utf8_lossy(&out.stdout).to_ascii_lowercase();
            text.contains("\"keeva.exe\"") || text.contains("\"keevanativemessaginghost.exe\"")
        }

        fn close_running_processes(&self) -> Result<(), SystemError> {
            for image in ["Keeva.exe", "KeevaNativeMessagingHost.exe"] {
                let _ = silent_command("taskkill")
                    .args(["/IM", image, "/F", "/T"])
                    .output();
            }
            Ok(())
        }

        fn extract_payload(&self, install_dir: &str) -> Result<(), SystemError> {
            self.extract_payload_with_progress(install_dir, &mut |_, _, _| {})
        }

        fn extract_payload_with_progress(
            &self,
            install_dir: &str,
            on_progress: &mut dyn FnMut(usize, usize, &str),
        ) -> Result<(), SystemError> {
            extract_embedded_payload(&self.exe_bytes, Path::new(install_dir), on_progress)
                .map(|_| ())
                .map_err(|e| SystemError::Message(e.to_string()))
        }

        fn write_uninstaller_copy(&self, install_dir: &str) -> Result<String, SystemError> {
            let target = Path::new(install_dir).join(UNINSTALL_EXE_NAME);
            if target != self.self_exe {
                fs::copy(&self.self_exe, &target)
                    .map_err(|e| SystemError::Message(e.to_string()))?;
            }
            Ok(target.to_string_lossy().into_owned())
        }

        fn register_shortcuts(
            &self,
            scope: InstallScope,
            install_dir: &str,
            desktop_shortcut: bool,
        ) -> Result<(), SystemError> {
            let (start_lnk, desktop_lnk) = Self::shortcut_paths(scope);
            let target_exe = Path::new(install_dir).join("Keeva.exe");
            create_shortcut(&start_lnk, &target_exe, install_dir)?;
            if desktop_shortcut {
                create_shortcut(&desktop_lnk, &target_exe, install_dir)?;
            }
            Ok(())
        }

        fn remove_shortcuts(&self, scope: InstallScope) -> Result<(), SystemError> {
            let (start_lnk, desktop_lnk) = Self::shortcut_paths(scope);
            let _ = fs::remove_file(start_lnk);
            let _ = fs::remove_file(desktop_lnk);
            Ok(())
        }

        fn write_system_registry(
            &self,
            scope: InstallScope,
            version: &str,
            install_dir: &str,
            uninstaller_path: &str,
        ) -> Result<(), SystemError> {
            let root = root_for(scope);
            let exe = Path::new(install_dir).join("Keeva.exe");
            let exe_s = exe.to_string_lossy();
            reg_write_string(root, UNINSTALL_SUBKEY, Some("DisplayName"), "Keeva")?;
            reg_write_string(root, UNINSTALL_SUBKEY, Some("DisplayVersion"), version)?;
            reg_write_string(root, UNINSTALL_SUBKEY, Some("InstallLocation"), install_dir)?;
            reg_write_string(root, UNINSTALL_SUBKEY, Some("DisplayIcon"), &exe_s)?;
            reg_write_string(root, UNINSTALL_SUBKEY, Some("Publisher"), "Keeva")?;
            reg_write_string(
                root,
                UNINSTALL_SUBKEY,
                Some("UninstallString"),
                &format!("\"{uninstaller_path}\" --uninstall --uninstall-dir \"{install_dir}\""),
            )?;
            reg_write_string(root, URI_SUBKEY, None, "URL:Keeva")?;
            reg_write_string(root, URI_SUBKEY, Some("URL Protocol"), "")?;
            reg_write_string(
                root,
                &format!("{URI_SUBKEY}\\shell\\open\\command"),
                None,
                &format!("\"{exe_s}\" \"%1\""),
            )?;
            Ok(())
        }

        fn remove_system_registry(&self, scope: InstallScope) -> Result<(), SystemError> {
            let root = root_for(scope);
            reg_delete_tree(root, UNINSTALL_SUBKEY)?;
            reg_delete_tree(root, URI_SUBKEY)?;
            Ok(())
        }

        fn register_browser_host(
            &self,
            scope: InstallScope,
            install_dir: &str,
        ) -> Result<(), SystemError> {
            register_windows_browser_host(Path::new(install_dir), scope == InstallScope::AllUsers)
        }

        fn unregister_browser_host(
            &self,
            scope: InstallScope,
            install_dir: &str,
        ) -> Result<(), SystemError> {
            unregister_windows_browser_host(Path::new(install_dir), scope == InstallScope::AllUsers)
        }

        fn relaunch_elevated(&self, args: &[String]) -> Result<(), SystemError> {
            let op = wide_null("runas");
            let file = wide_null(&self.self_exe.to_string_lossy());
            let joined = build_windows_command_line_args(args);
            let params = wide_null(&joined);
            let result = unsafe {
                ShellExecuteW(
                    ptr::null_mut(),
                    op.as_ptr(),
                    file.as_ptr(),
                    params.as_ptr(),
                    ptr::null(),
                    SW_SHOWNORMAL,
                )
            };
            if result > 32 {
                Ok(())
            } else {
                Err(SystemError::PermissionDenied)
            }
        }

        fn launch_app(&self, install_dir: &str) -> Result<(), SystemError> {
            let dir = Path::new(install_dir);
            let exe = dir.join("Keeva.exe");
            if self.is_elevated() && launch_via_shell_token(&exe, dir).is_ok() {
                return Ok(());
            }
            Command::new(exe)
                .current_dir(dir)
                .spawn()
                .map(|_| ())
                .map_err(|e| SystemError::Message(e.to_string()))
        }

        fn schedule_remove_install_dir(&self, install_dir: &str) -> Result<(), SystemError> {
            let Some(clean) = super::validate_install_dir(install_dir) else {
                return Err(SystemError::Message(
                    super::InstallerLocale::detect()
                        .unsafe_uninstall_dir_error()
                        .to_owned(),
                ));
            };
            let path = Path::new(&clean);
            if !path.exists() {
                return Ok(());
            }
            let has_keeva_marker =
                path.join("Keeva.exe").exists() || path.join("KeevaUninstall.exe").exists();
            if !has_keeva_marker {
                return Err(SystemError::Message(
                    super::InstallerLocale::detect()
                        .unsafe_uninstall_dir_error()
                        .to_owned(),
                ));
            }
            let dir = clean.replace('"', "");
            let _ = silent_command("cmd.exe")
                .args([
                    "/D",
                    "/C",
                    &format!("ping 127.0.0.1 -n 2 > nul & rmdir /S /Q \"{dir}\""),
                ])
                .spawn();
            Ok(())
        }
    }

    fn launch_via_shell_token(exe: &Path, work_dir: &Path) -> Result<(), ()> {
        let shell_hwnd = unsafe { GetShellWindow() };
        if shell_hwnd.is_null() {
            return Err(());
        }
        let mut shell_pid: Dword = 0;
        unsafe { GetWindowThreadProcessId(shell_hwnd, &mut shell_pid) };
        if shell_pid == 0 {
            return Err(());
        }
        let shell_proc =
            OwnedHandle(unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, shell_pid) });
        if shell_proc.0.is_null() {
            return Err(());
        }
        let mut shell_token_raw: Handle = ptr::null_mut();
        if unsafe { OpenProcessToken(shell_proc.0, TOKEN_DUPLICATE, &mut shell_token_raw) } == 0 {
            return Err(());
        }
        let shell_token = OwnedHandle(shell_token_raw);
        let mut primary_token_raw: Handle = ptr::null_mut();
        let desired_access =
            TOKEN_ASSIGN_PRIMARY | TOKEN_DUPLICATE | TOKEN_QUERY | TOKEN_ADJUST_DEFAULT;
        if unsafe {
            DuplicateTokenEx(
                shell_token.0,
                desired_access,
                ptr::null(),
                SECURITY_IMPERSONATION,
                TOKEN_PRIMARY,
                &mut primary_token_raw,
            )
        } == 0
        {
            return Err(());
        }
        let primary_token = OwnedHandle(primary_token_raw);

        let app_w = wide_null(&exe.to_string_lossy());
        let mut cmd_w = wide_null(&format!("\"{}\"", exe.to_string_lossy()));
        let dir_w = wide_null(&work_dir.to_string_lossy());
        let si = StartupInfoW {
            cb: std::mem::size_of::<StartupInfoW>() as Dword,
            lp_reserved: ptr::null_mut(),
            lp_desktop: ptr::null_mut(),
            lp_title: ptr::null_mut(),
            dw_x: 0,
            dw_y: 0,
            dw_x_size: 0,
            dw_y_size: 0,
            dw_x_count_chars: 0,
            dw_y_count_chars: 0,
            dw_fill_attribute: 0,
            dw_flags: STARTF_USESHOWWINDOW,
            w_show_window: SW_SHOWNORMAL as u16,
            cb_reserved2: 0,
            lp_reserved2: ptr::null_mut(),
            h_std_input: ptr::null_mut(),
            h_std_output: ptr::null_mut(),
            h_std_error: ptr::null_mut(),
        };
        let mut pi = ProcessInformation {
            h_process: ptr::null_mut(),
            h_thread: ptr::null_mut(),
            dw_process_id: 0,
            dw_thread_id: 0,
        };
        let ok = unsafe {
            CreateProcessWithTokenW(
                primary_token.0,
                0,
                app_w.as_ptr(),
                cmd_w.as_mut_ptr(),
                0,
                ptr::null(),
                dir_w.as_ptr(),
                &si,
                &mut pi,
            )
        };
        if ok == 0 {
            return Err(());
        }
        let _proc_guard = OwnedHandle(pi.h_process);
        let _thread_guard = OwnedHandle(pi.h_thread);
        Ok(())
    }

    fn create_shortcut(
        lnk_path: &Path,
        target_exe: &Path,
        work_dir: &str,
    ) -> Result<(), SystemError> {
        if let Some(parent) = lnk_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let esc = |s: &str| s.replace('\'', "''");
        let script = format!(
            "$ws = New-Object -ComObject WScript.Shell; \
             $s = $ws.CreateShortcut('{}'); \
             $s.TargetPath = '{}'; \
             $s.WorkingDirectory = '{}'; \
             $s.Save()",
            esc(&lnk_path.to_string_lossy()),
            esc(&target_exe.to_string_lossy()),
            esc(work_dir)
        );
        let status = silent_command("powershell")
            .args(["-NoProfile", "-NonInteractive", "-Command", &script])
            .status()
            .map_err(|e| SystemError::Message(e.to_string()))?;
        if status.success() {
            Ok(())
        } else {
            Err(SystemError::Message("failed to create shortcut".to_owned()))
        }
    }
}

pub fn quote_windows_command_line_arg(arg: &str) -> String {
    if !arg.is_empty() && !arg.bytes().any(|b| matches!(b, b' ' | b'\t' | b'"')) {
        return arg.to_owned();
    }
    let mut out = String::with_capacity(arg.len() + 2);
    out.push('"');
    let mut backslashes = 0usize;
    for ch in arg.chars() {
        if ch == '\\' {
            backslashes += 1;
        } else if ch == '"' {
            out.extend(std::iter::repeat_n('\\', backslashes * 2 + 1));
            out.push('"');
            backslashes = 0;
        } else {
            out.extend(std::iter::repeat_n('\\', backslashes));
            backslashes = 0;
            out.push(ch);
        }
    }
    out.extend(std::iter::repeat_n('\\', backslashes * 2));
    out.push('"');
    out
}

pub fn build_windows_command_line_args(args: &[String]) -> String {
    args.iter()
        .map(|arg| quote_windows_command_line_arg(arg))
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;
    use std::rc::Rc;

    #[derive(Default)]
    struct MockState {
        elevated: bool,
        running: bool,
        user_install: Option<InstalledRecord>,
        all_install: Option<InstalledRecord>,
        relaunch_error: Option<SystemError>,
        elevate_calls: Vec<Vec<String>>,
        events: Vec<String>,
    }

    #[derive(Clone)]
    struct MockOps(Rc<RefCell<MockState>>);

    impl SystemOps for MockOps {
        fn default_install_dir(&self, scope: InstallScope) -> String {
            match scope {
                InstallScope::CurrentUser => {
                    r"C:\Users\demo\AppData\Local\Programs\Keeva".to_owned()
                }
                InstallScope::AllUsers => r"C:\Program Files\Keeva".to_owned(),
            }
        }
        fn is_elevated(&self) -> bool {
            self.0.borrow().elevated
        }
        fn installed_info(&self, scope: InstallScope) -> Option<InstalledRecord> {
            match scope {
                InstallScope::CurrentUser => self.0.borrow().user_install.clone(),
                InstallScope::AllUsers => self.0.borrow().all_install.clone(),
            }
        }
        fn running_processes(&self) -> bool {
            self.0.borrow().running
        }
        fn close_running_processes(&self) -> Result<(), SystemError> {
            self.0.borrow_mut().running = false;
            self.0.borrow_mut().events.push("close_running".to_owned());
            Ok(())
        }
        fn extract_payload(&self, dir: &str) -> Result<(), SystemError> {
            self.0.borrow_mut().events.push(format!("extract:{dir}"));
            Ok(())
        }
        fn write_uninstaller_copy(&self, dir: &str) -> Result<String, SystemError> {
            Ok(format!(r"{dir}\KeevaUninstall.exe"))
        }
        fn register_shortcuts(
            &self,
            _: InstallScope,
            _: &str,
            desktop: bool,
        ) -> Result<(), SystemError> {
            self.0
                .borrow_mut()
                .events
                .push(format!("shortcuts:{desktop}"));
            Ok(())
        }
        fn remove_shortcuts(&self, _: InstallScope) -> Result<(), SystemError> {
            self.0
                .borrow_mut()
                .events
                .push("remove_shortcuts".to_owned());
            Ok(())
        }
        fn write_system_registry(
            &self,
            _: InstallScope,
            v: &str,
            _: &str,
            _: &str,
        ) -> Result<(), SystemError> {
            self.0.borrow_mut().events.push(format!("reg:{v}"));
            Ok(())
        }
        fn remove_system_registry(&self, _: InstallScope) -> Result<(), SystemError> {
            self.0.borrow_mut().events.push("unreg_sys".to_owned());
            Ok(())
        }
        fn register_browser_host(&self, _: InstallScope, _: &str) -> Result<(), SystemError> {
            self.0.borrow_mut().events.push("reg_browser".to_owned());
            Ok(())
        }
        fn unregister_browser_host(&self, _: InstallScope, _: &str) -> Result<(), SystemError> {
            self.0.borrow_mut().events.push("unreg_browser".to_owned());
            Ok(())
        }
        fn relaunch_elevated(&self, args: &[String]) -> Result<(), SystemError> {
            let mut st = self.0.borrow_mut();
            st.elevate_calls.push(args.to_vec());
            st.events.push(format!("elevate:{}", args.join(" ")));
            if let Some(err) = st.relaunch_error.clone() {
                return Err(err);
            }
            Ok(())
        }
        fn launch_app(&self, dir: &str) -> Result<(), SystemError> {
            self.0.borrow_mut().events.push(format!("launch:{dir}"));
            Ok(())
        }
        fn schedule_remove_install_dir(&self, dir: &str) -> Result<(), SystemError> {
            self.0.borrow_mut().events.push(format!("rmdir:{dir}"));
            Ok(())
        }
    }

    #[test]
    fn fresh_install_conflict_upgrade_and_uninstall_flows() {
        let mock = MockOps(Rc::new(RefCell::new(MockState::default())));
        let mut engine =
            InstallerEngine::new(mock.clone(), InstallerArgs::default(), "1.1.2".to_owned());
        assert_eq!(engine.state.screen, Screen::Install);
        assert_eq!(engine.state.scope, InstallScope::CurrentUser);

        mock.0.borrow_mut().running = true;
        let resp = engine.handle_command(UiCommand::StartInstall);
        assert!(matches!(resp, UiResponse::State { state } if state.screen == Screen::Conflict));

        let resp = engine.handle_command(UiCommand::CloseAndContinue);
        assert!(matches!(
            resp,
            UiResponse::State { state } if state.screen == Screen::Done && state.done_kind == DoneKind::Install
        ));
        assert!(mock.0.borrow().events.contains(&"close_running".to_owned()));
        assert!(mock.0.borrow().events.contains(&"reg_browser".to_owned()));

        // Upgrade preserves previous directory & version.
        mock.0.borrow_mut().user_install = Some(InstalledRecord {
            version: "1.1.1".to_owned(),
            install_dir: r"D:\Apps\Keeva".to_owned(),
            scope: InstallScope::CurrentUser,
        });
        let mut up =
            InstallerEngine::new(mock.clone(), InstallerArgs::default(), "1.1.2".to_owned());
        assert_eq!(up.state.screen, Screen::Upgrade);
        assert_eq!(up.state.previous_version.as_deref(), Some("1.1.1"));
        assert_eq!(up.state.install_dir, r"D:\Apps\Keeva");
        let resp = up.handle_command(UiCommand::StartInstall);
        assert!(matches!(
            resp,
            UiResponse::State { state } if state.screen == Screen::Done && state.done_kind == DoneKind::Upgrade
        ));

        // Uninstall cleanly removes browser host, registry, shortcuts, and dir.
        let mut un = InstallerEngine::new(
            mock.clone(),
            InstallerArgs {
                uninstall: true,
                ..InstallerArgs::default()
            },
            "1.1.2".to_owned(),
        );
        assert_eq!(un.state.screen, Screen::Uninstall);
        let resp = un.handle_command(UiCommand::StartUninstall);
        assert!(matches!(
            resp,
            UiResponse::State { state } if state.screen == Screen::Done && state.done_kind == DoneKind::Uninstall
        ));
        assert!(mock.0.borrow().events.contains(&"unreg_browser".to_owned()));
        assert!(mock.0.borrow().events.contains(&"unreg_sys".to_owned()));
    }

    #[test]
    fn all_users_install_requests_elevation_when_not_elevated() {
        let mock = MockOps(Rc::new(RefCell::new(MockState::default())));
        let mut engine =
            InstallerEngine::new(mock.clone(), InstallerArgs::default(), "1.1.2".to_owned());
        engine.handle_command(UiCommand::SetScope {
            scope: InstallScope::AllUsers,
        });
        let resp = engine.handle_command(UiCommand::StartInstall);
        assert_eq!(resp, UiResponse::CloseWindow);
        assert!(
            mock.0
                .borrow()
                .events
                .iter()
                .any(|e| e.starts_with("elevate:") && e.contains("--all-users"))
        );
    }

    #[test]
    fn cross_scope_install_reports_error() {
        let state = MockState {
            user_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Users\demo\AppData\Local\Programs\Keeva".to_owned(),
                scope: InstallScope::CurrentUser,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            all_users: true,
            ..InstallerArgs::default()
        };
        let engine = InstallerEngine::new_with_locale(
            mock.clone(),
            args.clone(),
            "1.1.2".to_owned(),
            InstallerLocale::En,
        );
        assert_eq!(engine.state.screen, Screen::Error);
        assert_eq!(
            engine.state.error_title,
            InstallerLocale::En.err_cannot_install()
        );
        assert_eq!(
            engine.state.error_message,
            InstallerLocale::En.cross_scope_error()
        );

        let zh_engine = InstallerEngine::new_with_locale(
            mock,
            args,
            "1.1.2".to_owned(),
            InstallerLocale::ZhHans,
        );
        assert_eq!(zh_engine.state.screen, Screen::Error);
        assert_eq!(
            zh_engine.state.error_title,
            InstallerLocale::ZhHans.err_cannot_install()
        );
        assert_eq!(
            zh_engine.state.error_message,
            InstallerLocale::ZhHans.cross_scope_error()
        );
    }

    #[test]
    fn installer_locale_selects_strings_for_en_and_zh() {
        assert_eq!(
            InstallerLocale::from_windows_lang_id(0x0409),
            InstallerLocale::En
        );
        assert_eq!(
            InstallerLocale::from_windows_lang_id(0x0804),
            InstallerLocale::ZhHans
        );
        assert_eq!(
            InstallerLocale::from_windows_lang_id(0x0404),
            InstallerLocale::ZhHans
        );

        for (locale, expected_perm, expected_copy) in [
            (
                InstallerLocale::En,
                "Administrator permission is required to continue. Please try again.",
                "Installing application files…",
            ),
            (
                InstallerLocale::ZhHans,
                "需要管理员权限才能继续，请重试。",
                "正在安装应用文件…",
            ),
        ] {
            assert_eq!(
                SystemError::PermissionDenied.display_text_for(locale),
                expected_perm
            );
            assert_eq!(locale.stage_copying(), expected_copy);

            let mock = MockOps(Rc::new(RefCell::new(MockState {
                relaunch_error: Some(SystemError::PermissionDenied),
                ..MockState::default()
            })));
            let mut engine = InstallerEngine::new_with_locale(
                mock.clone(),
                InstallerArgs::default(),
                "1.1.2".to_owned(),
                locale,
            );
            engine.handle_command(UiCommand::SetScope {
                scope: InstallScope::AllUsers,
            });
            let resp = engine.handle_command(UiCommand::StartInstall);
            assert!(matches!(
                resp,
                UiResponse::State { state }
                    if state.screen == Screen::Error
                        && state.error_title == locale.err_cannot_install()
                        && state.error_message == expected_perm
            ));

            let mut uninstall_engine = InstallerEngine::new_with_locale(
                mock,
                InstallerArgs {
                    uninstall: true,
                    all_users: true,
                    ..InstallerArgs::default()
                },
                "1.1.2".to_owned(),
                locale,
            );
            let resp = uninstall_engine.handle_command(UiCommand::StartUninstall);
            assert!(matches!(
                resp,
                UiResponse::State { state }
                    if state.screen == Screen::Error
                        && state.error_title == locale.err_cannot_uninstall()
                        && state.error_message == expected_perm
            ));
        }

        let mock = MockOps(Rc::new(RefCell::new(MockState {
            running: true,
            ..MockState::default()
        })));
        let mut en = InstallerEngine::new_with_locale(
            mock.clone(),
            InstallerArgs::default(),
            "1.1.2".to_owned(),
            InstallerLocale::En,
        );
        let mut stages = Vec::new();
        let _ = en.handle_command_with_progress(UiCommand::CloseAndContinue, |st| {
            stages.push(st.stage.clone());
        });
        assert!(stages.contains(&InstallerLocale::En.stage_closing().to_owned()));
        assert!(stages.contains(&InstallerLocale::En.stage_copying().to_owned()));
        assert!(stages.contains(&InstallerLocale::En.stage_configuring().to_owned()));

        mock.0.borrow_mut().running = true;
        let mut zh = InstallerEngine::new_with_locale(
            mock,
            InstallerArgs {
                uninstall: true,
                ..InstallerArgs::default()
            },
            "1.1.2".to_owned(),
            InstallerLocale::ZhHans,
        );
        let mut zh_stages = Vec::new();
        let _ = zh.handle_command_with_progress(UiCommand::CloseAndContinue, |st| {
            zh_stages.push(st.stage.clone());
        });
        assert!(zh_stages.contains(&InstallerLocale::ZhHans.stage_closing().to_owned()));
        assert!(zh_stages.contains(&InstallerLocale::ZhHans.stage_cleaning().to_owned()));
        assert!(zh_stages.contains(&InstallerLocale::ZhHans.stage_removing().to_owned()));
    }

    #[test]
    fn default_launch_adopts_existing_all_users_install_and_allows_reinstall() {
        let state = MockState {
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let mut engine =
            InstallerEngine::new(mock.clone(), InstallerArgs::default(), "1.1.1".to_owned());
        assert_eq!(engine.state.screen, Screen::Upgrade);
        assert_eq!(engine.state.scope, InstallScope::AllUsers);
        assert_eq!(engine.state.previous_version.as_deref(), Some("1.1.1"));
        assert_eq!(engine.state.install_dir, r"C:\Program Files\Keeva");

        let resp = engine.handle_command(UiCommand::StartInstall);
        assert_eq!(resp, UiResponse::CloseWindow);
        assert!(mock.0.borrow().events.iter().any(|e| {
            e.starts_with("elevate:")
                && e.contains("--all-users")
                && e.contains(r"C:\Program Files\Keeva")
        }));

        mock.0.borrow_mut().elevated = true;
        let mut updates = Vec::new();
        let resp = engine.handle_command_with_progress(UiCommand::StartInstall, |st| {
            updates.push((st.screen, st.progress));
        });
        assert!(matches!(
            resp,
            UiResponse::State { state } if state.screen == Screen::Done && state.done_kind == DoneKind::Upgrade
        ));
        assert!(
            updates
                .iter()
                .any(|(s, p)| *s == Screen::Progress && *p < 100)
        );
        assert!(updates.windows(2).all(|w| w[0].1 <= w[1].1));
    }

    #[test]
    fn elevated_relaunch_auto_starts_install_on_ready_once() {
        let state = MockState {
            elevated: true,
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            all_users: true,
            elevated_relaunch: true,
            install_dir: Some(r"C:\Program Files\Keeva".into()),
            ..InstallerArgs::default()
        };
        let mut engine = InstallerEngine::new(mock.clone(), args, "1.1.1".to_owned());
        let mut updates = Vec::new();
        let resp = engine.handle_command_with_progress(UiCommand::Ready, |st| {
            updates.push((st.screen, st.progress));
        });
        assert!(matches!(
            resp,
            UiResponse::State { state } if state.screen == Screen::Done && state.done_kind == DoneKind::Upgrade
        ));
        assert!(
            updates
                .iter()
                .any(|(s, p)| *s == Screen::Progress && *p < 100)
        );
        let extract_count = mock
            .0
            .borrow()
            .events
            .iter()
            .filter(|e| e.starts_with("extract:"))
            .count();
        assert_eq!(extract_count, 1);

        // Second Ready must not re-run installation.
        let _ = engine.handle_command(UiCommand::Ready);
        let extract_count = mock
            .0
            .borrow()
            .events
            .iter()
            .filter(|e| e.starts_with("extract:"))
            .count();
        assert_eq!(extract_count, 1);
    }

    #[test]
    fn running_process_shows_conflict_before_elevation_and_propagates_close_flag() {
        let state = MockState {
            running: true,
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let mut engine =
            InstallerEngine::new(mock.clone(), InstallerArgs::default(), "1.1.1".to_owned());

        let resp = engine.handle_command(UiCommand::StartInstall);
        assert!(matches!(resp, UiResponse::State { state } if state.screen == Screen::Conflict));
        assert!(mock.0.borrow().events.is_empty());

        let resp = engine.handle_command(UiCommand::CloseAndContinue);
        assert_eq!(resp, UiResponse::CloseWindow);
        assert!(mock.0.borrow().events.iter().any(|e| {
            e.starts_with("elevate:") && e.contains("--all-users") && e.contains("--close-running")
        }));
    }

    #[test]
    fn silent_all_users_upgrade_relaunches_elevated_without_local_extract_or_launch() {
        let state = MockState {
            elevated: false,
            running: true,
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            silent: true,
            close_running: false,
            launch_after_install: true,
            ..InstallerArgs::default()
        };
        let mut engine = InstallerEngine::new(mock.clone(), args, "1.1.2".to_owned());

        let res = engine.run_silent();
        assert_eq!(res, Ok(()));
        let st = mock.0.borrow();
        assert_eq!(
            st.elevate_calls,
            vec![vec![
                "--elevated-relaunch",
                "--all-users",
                "--dir",
                r"C:\Program Files\Keeva",
                "--launch",
                "--silent",
                "--close-running",
            ]]
        );
        assert!(!st.events.iter().any(|e| e.starts_with("extract:")));
        assert!(!st.events.iter().any(|e| e.starts_with("launch:")));
        assert!(!st.events.contains(&"close_running".to_owned()));
    }

    #[test]
    fn silent_all_users_upgrade_propagates_uac_cancelled() {
        let state = MockState {
            elevated: false,
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            relaunch_error: Some(SystemError::PermissionDenied),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            silent: true,
            launch_after_install: true,
            ..InstallerArgs::default()
        };
        let mut engine = InstallerEngine::new(mock.clone(), args, "1.1.2".to_owned());

        let res = engine.run_silent();
        assert_eq!(res, Err(SystemError::PermissionDenied));
        let st = mock.0.borrow();
        assert_eq!(st.elevate_calls.len(), 1);
        assert!(!st.events.iter().any(|e| e.starts_with("extract:")));
        assert!(!st.events.iter().any(|e| e.starts_with("launch:")));
    }

    #[test]
    fn silent_all_users_upgrade_with_elevated_relaunch_flag_prevents_loop() {
        let state = MockState {
            elevated: false,
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            all_users: true,
            silent: true,
            close_running: true,
            launch_after_install: true,
            elevated_relaunch: true,
            ..InstallerArgs::default()
        };
        let mut engine = InstallerEngine::new(mock.clone(), args, "1.1.2".to_owned());

        let res = engine.run_silent();
        assert_eq!(res, Err(SystemError::PermissionDenied));
        let st = mock.0.borrow();
        assert!(st.elevate_calls.is_empty());
        assert!(!st.events.iter().any(|e| e.starts_with("extract:")));
        assert!(!st.events.iter().any(|e| e.starts_with("launch:")));
    }

    #[test]
    fn silent_all_users_elevated_upgrade_installs_and_launches() {
        let state = MockState {
            elevated: true,
            running: true,
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            all_users: true,
            silent: true,
            close_running: true,
            launch_after_install: true,
            elevated_relaunch: true,
            ..InstallerArgs::default()
        };
        let mut engine = InstallerEngine::new(mock.clone(), args, "1.1.2".to_owned());

        let res = engine.run_silent();
        assert_eq!(res, Ok(()));
        let st = mock.0.borrow();
        assert!(st.elevate_calls.is_empty());
        assert!(st.events.contains(&"close_running".to_owned()));
        assert!(
            st.events
                .contains(&r"extract:C:\Program Files\Keeva".to_owned())
        );
        assert!(
            st.events
                .contains(&r"launch:C:\Program Files\Keeva".to_owned())
        );
    }

    #[test]
    fn silent_current_user_upgrade_installs_and_launches_without_elevation() {
        let state = MockState {
            elevated: false,
            running: true,
            user_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Users\demo\AppData\Local\Programs\Keeva".to_owned(),
                scope: InstallScope::CurrentUser,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            silent: true,
            close_running: true,
            launch_after_install: true,
            ..InstallerArgs::default()
        };
        let mut engine = InstallerEngine::new(mock.clone(), args, "1.1.2".to_owned());

        let res = engine.run_silent();
        assert_eq!(res, Ok(()));
        let st = mock.0.borrow();
        assert!(st.elevate_calls.is_empty());
        assert!(st.events.contains(&"close_running".to_owned()));
        assert!(
            st.events
                .contains(&r"extract:C:\Users\demo\AppData\Local\Programs\Keeva".to_owned())
        );
        assert!(
            st.events
                .contains(&r"launch:C:\Users\demo\AppData\Local\Programs\Keeva".to_owned())
        );
    }

    #[test]
    fn silent_all_users_uninstall_relaunches_elevated_with_uninstall_flags() {
        let state = MockState {
            elevated: false,
            running: true,
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let args = InstallerArgs {
            uninstall: true,
            silent: true,
            ..InstallerArgs::default()
        };
        let mut engine = InstallerEngine::new(mock.clone(), args, "1.1.2".to_owned());

        let res = engine.run_silent();
        assert_eq!(res, Ok(()));
        let st = mock.0.borrow();
        assert_eq!(
            st.elevate_calls,
            vec![vec![
                "--elevated-relaunch",
                "--uninstall",
                "--uninstall-dir",
                r"C:\Program Files\Keeva",
                "--silent",
                "--close-running",
            ]]
        );
        assert!(!st.events.contains(&"unreg_browser".to_owned()));
        assert!(!st.events.contains(&"unreg_sys".to_owned()));
        assert!(!st.events.iter().any(|e| e.starts_with("rmdir:")));
    }

    #[test]
    fn quote_windows_command_line_arg_handles_backslashes_tabs_and_quotes() {
        assert_eq!(quote_windows_command_line_arg("--silent"), "--silent");
        assert_eq!(
            quote_windows_command_line_arg(r"C:\Program Files\Keeva\"),
            r#""C:\Program Files\Keeva\\""#
        );
        assert_eq!(
            quote_windows_command_line_arg("C:\\Users\\demo\\Tab\tDir"),
            "\"C:\\Users\\demo\\Tab\tDir\""
        );
        assert_eq!(
            quote_windows_command_line_arg("C:\\Keeva\" --bogus"),
            "\"C:\\Keeva\\\" --bogus\""
        );
        let args = vec![
            "--elevated-relaunch".to_owned(),
            "--all-users".to_owned(),
            "--dir".to_owned(),
            r"C:\Program Files\Keeva\".to_owned(),
            "--silent".to_owned(),
        ];
        assert_eq!(
            build_windows_command_line_args(&args),
            r#"--elevated-relaunch --all-users --dir "C:\Program Files\Keeva\\" --silent"#
        );
    }

    #[test]
    fn normalize_browsed_install_dir_appends_keeva_only_when_missing() {
        assert_eq!(normalize_browsed_install_dir(""), "");
        assert_eq!(normalize_browsed_install_dir(r"D:\"), r"D:\Keeva");
        assert_eq!(
            normalize_browsed_install_dir(r"D:\Program Files"),
            r"D:\Program Files\Keeva"
        );
        assert_eq!(
            normalize_browsed_install_dir(r"D:\Program Files\"),
            r"D:\Program Files\Keeva"
        );
        assert_eq!(normalize_browsed_install_dir("d:/Apps/"), r"D:\Apps\Keeva");
        assert_eq!(
            normalize_browsed_install_dir(r"D:\Program Files\Keeva"),
            r"D:\Program Files\Keeva"
        );
        assert_eq!(
            normalize_browsed_install_dir(r"D:\Apps\keeva\"),
            r"D:\Apps\keeva"
        );
        assert_eq!(
            normalize_browsed_install_dir(r"\\server\share\dir"),
            r"\\server\share\dir"
        );
    }

    #[test]
    fn validate_install_dir_rejects_roots_system_dirs_and_malformed_paths() {
        assert_eq!(
            validate_install_dir(r"d:/Program Files/Keeva/"),
            Some(r"D:\Program Files\Keeva".to_owned())
        );
        assert_eq!(
            validate_install_dir(r"C:\Users\demo\AppData\Local\Programs\Keeva"),
            Some(r"C:\Users\demo\AppData\Local\Programs\Keeva".to_owned())
        );
        assert_eq!(
            validate_install_dir(r"  D:\Apps\Keeva  "),
            Some(r"D:\Apps\Keeva".to_owned())
        );
        assert_eq!(
            validate_install_dir(r"D:\Keeva"),
            Some(r"D:\Keeva".to_owned())
        );
        for bad in [
            "",
            "   ",
            r"C:\",
            r"D:\",
            r"D:/",
            r"C:\Windows",
            r"C:\Windows\System32",
            r"C:\Windows\SysWOW64",
            r"D:\Program Files",
            r"C:\Program Files (x86)\",
            r"C:\ProgramData",
            r"C:\Users",
            r"C:\Users\demo",
            r"C:\Users\demo\Desktop",
            r"C:\Users\demo\Documents",
            r"C:\Users\demo\Downloads",
            r"C:\Users\demo\AppData",
            r"C:\Users\demo\AppData\Local",
            r"C:\Users\demo\AppData\Roaming",
            r"C:\Users\demo\AppData\Local\Programs",
            r"relative\Keeva",
            r"C:Keeva",
            r"\\server\share\Keeva",
            r"D:\Apps\..\Keeva",
            r"D:\Apps\.\Keeva",
            r"D:\Apps\\Keeva",
            r"D:\Apps\Keeva.",
            r"D:\Apps\Bad \Keeva",
            r#"D:\Apps\"Keeva"#,
            r"D:\Apps\Keeva*",
            r"D:\Apps\Keeva:bad",
        ] {
            assert_eq!(validate_install_dir(bad), None, "expected reject for {bad}");
            assert!(
                !is_safe_uninstall_dir(bad),
                "expected unsafe uninstall for {bad}"
            );
        }
    }

    #[test]
    fn set_dir_appends_on_browse_and_blocks_invalid_install_inline() {
        let mock = MockOps(Rc::new(RefCell::new(MockState::default())));
        let mut engine = InstallerEngine::new_with_locale(
            mock.clone(),
            InstallerArgs::default(),
            "1.2.3".to_owned(),
            InstallerLocale::En,
        );

        let resp = engine.handle_command(UiCommand::SetDir {
            path: r"D:\Program Files".to_owned(),
            append_app_dir: true,
        });
        assert!(matches!(
            resp,
            UiResponse::State { state }
                if state.install_dir == r"D:\Program Files\Keeva" && state.dir_error.is_empty()
        ));

        // Manual edit preserves exact text (no forced append mid-typing).
        let resp = engine.handle_command(UiCommand::SetDir {
            path: r"D:\Apps\MyKeeva".to_owned(),
            append_app_dir: false,
        });
        assert!(matches!(
            resp,
            UiResponse::State { state }
                if state.install_dir == r"D:\Apps\MyKeeva" && state.dir_error.is_empty()
        ));

        // Invalid manual edit records dir_error and blocks install without leaving Install screen.
        let resp = engine.handle_command(UiCommand::SetDir {
            path: r"D:\Program Files".to_owned(),
            append_app_dir: false,
        });
        assert!(matches!(
            resp,
            UiResponse::State { state }
                if state.install_dir == r"D:\Program Files" && !state.dir_error.is_empty()
        ));
        let resp = engine.handle_command(UiCommand::StartInstall);
        assert!(matches!(
            resp,
            UiResponse::State { state }
                if state.screen == Screen::Install && !state.dir_error.is_empty()
        ));
        assert!(mock.0.borrow().events.is_empty());

        // Switching scope clears dir_error and restores default path.
        let resp = engine.handle_command(UiCommand::SetScope {
            scope: InstallScope::AllUsers,
        });
        assert!(matches!(
            resp,
            UiResponse::State { state }
                if state.install_dir == r"C:\Program Files\Keeva" && state.dir_error.is_empty()
        ));
    }

    #[test]
    fn unsafe_uninstall_dir_refuses_to_remove_directory() {
        for unsafe_dir in [r"D:\", r"D:\Program Files", r"C:\Windows"] {
            let mock = MockOps(Rc::new(RefCell::new(MockState::default())));
            let args = InstallerArgs {
                uninstall: true,
                uninstall_dir: Some(unsafe_dir.into()),
                ..InstallerArgs::default()
            };
            let mut engine = InstallerEngine::new_with_locale(
                mock.clone(),
                args,
                "1.2.3".to_owned(),
                InstallerLocale::En,
            );
            let resp = engine.handle_command(UiCommand::StartUninstall);
            assert!(matches!(
                resp,
                UiResponse::State { state }
                    if state.screen == Screen::Error
                        && state.error_message
                            == InstallerLocale::En.unsafe_uninstall_dir_error()
            ));
            assert!(
                !mock
                    .0
                    .borrow()
                    .events
                    .iter()
                    .any(|e| e.starts_with("rmdir:")),
                "unexpected rmdir for {unsafe_dir}"
            );

            let mut silent = InstallerEngine::new_with_locale(
                mock.clone(),
                InstallerArgs {
                    uninstall: true,
                    silent: true,
                    uninstall_dir: Some(unsafe_dir.into()),
                    ..InstallerArgs::default()
                },
                "1.2.3".to_owned(),
                InstallerLocale::En,
            );
            assert!(silent.run_silent().is_err());
            assert!(
                !mock
                    .0
                    .borrow()
                    .events
                    .iter()
                    .any(|e| e.starts_with("rmdir:")),
                "unexpected silent rmdir for {unsafe_dir}"
            );
        }
    }
}
