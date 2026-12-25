//! Core installer orchestration and Windows host operations adapter.

use std::path::Path;

use crate::cli::InstallerArgs;
use crate::state::{DoneKind, InstallScope, Screen, UiCommand, UiResponse, UiState};

pub const CROSS_SCOPE_ERROR: &str = "已安装其他范围的 Keeva，请先卸载后重试。";
pub const STAGE_CLOSING: &str = "正在关闭正在运行的 Keeva…";
pub const STAGE_COPYING: &str = "正在安装应用文件…";
pub const STAGE_CONFIGURING: &str = "正在完成系统配置…";
pub const STAGE_REMOVING: &str = "正在移除应用文件…";
pub const STAGE_CLEANING: &str = "正在清理系统快捷入口…";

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
        match self {
            Self::PermissionDenied => "需要管理员权限才能继续，请重试。".to_owned(),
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
    pending_action: PendingAction,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PendingAction {
    Install,
    Uninstall,
}

impl<S: SystemOps> InstallerEngine<S> {
    pub fn new(ops: S, args: InstallerArgs, version: String) -> Self {
        let initial_scope = if args.all_users {
            InstallScope::AllUsers
        } else {
            InstallScope::CurrentUser
        };

        let (state, pending_action) = if args.uninstall {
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
            if let Some(existing) = same_scope {
                let dir = args
                    .install_dir
                    .as_ref()
                    .map(|p| p.to_string_lossy().into_owned())
                    .unwrap_or(existing.install_dir);
                let mut state =
                    UiState::initial_upgrade(version, existing.version, existing.scope, dir);
                state.desktop_shortcut = args.desktop_shortcut;
                (state, PendingAction::Install)
            } else if other_scope.is_some() {
                let mut state = UiState::initial_install(
                    version,
                    initial_scope,
                    ops.default_install_dir(initial_scope),
                );
                state.set_error("无法继续安装", CROSS_SCOPE_ERROR);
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

        Self {
            ops,
            args,
            state,
            pending_action,
        }
    }

    pub fn handle_command(&mut self, command: UiCommand) -> UiResponse {
        match command {
            UiCommand::Ready | UiCommand::Drag | UiCommand::Browse | UiCommand::Resize { .. } => {
                UiResponse::State {
                    state: self.state.clone(),
                }
            }
            UiCommand::Close => UiResponse::CloseWindow,
            UiCommand::SetScope { scope } => {
                if self.state.screen == Screen::Install {
                    self.state.scope = scope;
                    self.state.install_dir = self.ops.default_install_dir(scope);
                }
                UiResponse::State {
                    state: self.state.clone(),
                }
            }
            UiCommand::SetDir { path } => {
                if self.state.screen == Screen::Install && !path.trim().is_empty() {
                    self.state.install_dir = path.trim().to_owned();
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
                self.begin_install(false)
            }
            UiCommand::StartUninstall => {
                self.pending_action = PendingAction::Uninstall;
                self.begin_uninstall(false)
            }
            UiCommand::CloseAndContinue => match self.pending_action {
                PendingAction::Install => self.begin_install(true),
                PendingAction::Uninstall => self.begin_uninstall(true),
            },
            UiCommand::LaunchAndClose => {
                let _ = self.ops.launch_app(&self.state.install_dir);
                UiResponse::CloseWindow
            }
        }
    }

    pub fn run_silent(&mut self) -> Result<(), SystemError> {
        if self.args.uninstall {
            self.execute_uninstall(true)?;
        } else {
            if self
                .ops
                .installed_info(opposite_scope(self.state.scope))
                .is_some()
                && self.ops.installed_info(self.state.scope).is_none()
            {
                return Err(SystemError::Message(CROSS_SCOPE_ERROR.to_owned()));
            }
            self.execute_install(true)?;
            if self.args.launch_after_install {
                let _ = self.ops.launch_app(&self.state.install_dir);
            }
        }
        Ok(())
    }

    fn begin_install(&mut self, force_close: bool) -> UiResponse {
        if self
            .ops
            .installed_info(opposite_scope(self.state.scope))
            .is_some()
            && self.ops.installed_info(self.state.scope).is_none()
        {
            self.state.set_error("无法继续安装", CROSS_SCOPE_ERROR);
            return UiResponse::State {
                state: self.state.clone(),
            };
        }
        if self.state.scope == InstallScope::AllUsers && !self.ops.is_elevated() {
            let mut relaunch_args = self.args.clone();
            relaunch_args.all_users = true;
            relaunch_args.desktop_shortcut = self.state.desktop_shortcut;
            let elevated = relaunch_args.to_elevated_args(&self.state.install_dir);
            return match self.ops.relaunch_elevated(&elevated) {
                Ok(()) => UiResponse::CloseWindow,
                Err(err) => {
                    self.state.set_error("无法继续安装", err.display_text());
                    UiResponse::State {
                        state: self.state.clone(),
                    }
                }
            };
        }
        if !force_close && self.ops.running_processes() {
            self.state.screen = Screen::Conflict;
            return UiResponse::State {
                state: self.state.clone(),
            };
        }
        if let Err(err) = self.execute_install(force_close) {
            self.state.set_error("安装未完成", err.display_text());
        }
        UiResponse::State {
            state: self.state.clone(),
        }
    }

    fn begin_uninstall(&mut self, force_close: bool) -> UiResponse {
        if self.state.scope == InstallScope::AllUsers && !self.ops.is_elevated() {
            let mut relaunch_args = self.args.clone();
            relaunch_args.uninstall = true;
            relaunch_args.all_users = true;
            let elevated = relaunch_args.to_elevated_args(&self.state.install_dir);
            return match self.ops.relaunch_elevated(&elevated) {
                Ok(()) => UiResponse::CloseWindow,
                Err(err) => {
                    self.state.set_error("无法继续卸载", err.display_text());
                    UiResponse::State {
                        state: self.state.clone(),
                    }
                }
            };
        }
        if !force_close && self.ops.running_processes() {
            self.state.screen = Screen::Conflict;
            return UiResponse::State {
                state: self.state.clone(),
            };
        }
        if let Err(err) = self.execute_uninstall(force_close) {
            self.state.set_error("卸载未完成", err.display_text());
        }
        UiResponse::State {
            state: self.state.clone(),
        }
    }

    fn execute_install(&mut self, close_running: bool) -> Result<(), SystemError> {
        let is_upgrade = self.state.previous_version.is_some();
        self.state.done_kind = if is_upgrade {
            DoneKind::Upgrade
        } else {
            DoneKind::Install
        };
        self.state.screen = Screen::Progress;
        if close_running && self.ops.running_processes() {
            self.state.stage = STAGE_CLOSING.to_owned();
            self.state.progress = 12;
            self.ops.close_running_processes()?;
        }
        self.state.stage = STAGE_COPYING.to_owned();
        self.state.progress = 55;
        let dir = self.state.install_dir.clone();
        self.ops.extract_payload(&dir)?;
        let uninstaller = self.ops.write_uninstaller_copy(&dir)?;

        self.state.stage = STAGE_CONFIGURING.to_owned();
        self.state.progress = 90;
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

    fn execute_uninstall(&mut self, close_running: bool) -> Result<(), SystemError> {
        self.state.done_kind = DoneKind::Uninstall;
        self.state.screen = Screen::Progress;
        if close_running && self.ops.running_processes() {
            self.state.stage = STAGE_CLOSING.to_owned();
            self.state.progress = 15;
            self.ops.close_running_processes()?;
        }
        let dir = self.state.install_dir.clone();
        self.state.stage = STAGE_CLEANING.to_owned();
        self.state.progress = 45;
        self.ops.unregister_browser_host(self.state.scope, &dir)?;
        self.ops.remove_system_registry(self.state.scope)?;
        self.ops.remove_shortcuts(self.state.scope)?;

        self.state.stage = STAGE_REMOVING.to_owned();
        self.state.progress = 85;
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
        use keeva_native_host::browser_host::ChromeRegistrar;
        let helper = install_dir.join("KeevaNativeMessagingHost.exe");
        let target = HostRegistrationTarget::default_for_helper(helper);
        let registrar = ChromeRegistrar::for_windows_install(install_dir.to_path_buf(), all_users);
        registrar
            .register(&target)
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

#[cfg(target_os = "windows")]
pub mod win32 {
    use std::ffi::c_void;
    use std::fs;
    use std::path::{Path, PathBuf};
    use std::process::Command;
    use std::ptr;

    use keeva_native_host::browser_host::{BrowserHostRegistrar, ChromeRegistrar, DEFAULT_HOST_ID};

    use super::{InstalledRecord, SystemError, SystemOps, register_windows_browser_host};
    use crate::payload::extract_embedded_payload;
    use crate::state::InstallScope;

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
    const TOKEN_QUERY: Dword = 0x0008;
    const TOKEN_ELEVATION_CLASS: Dword = 20;
    const SW_SHOWNORMAL: i32 = 1;
    const UNINSTALL_SUBKEY: &str =
        "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\tech.taicheng.keeva";
    const URI_SUBKEY: &str = "Software\\Classes\\keeva";
    const UNINSTALL_EXE_NAME: &str = "KeevaUninstall.exe";

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> Handle;
        fn CloseHandle(h: Handle) -> Bool;
    }

    #[link(name = "advapi32")]
    unsafe extern "system" {
        fn OpenProcessToken(proc_h: Handle, access: Dword, token: *mut Handle) -> Bool;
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
            .chunks_exact(2)
            .map(|c| u16::from_le_bytes([c[0], c[1]]))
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
            let output = Command::new("tasklist")
                .args(["/NH", "/FO", "CSV"])
                .output();
            let Ok(out) = output else { return false };
            let text = String::from_utf8_lossy(&out.stdout).to_ascii_lowercase();
            text.contains("\"keeva.exe\"") || text.contains("\"keevanativemessaginghost.exe\"")
        }

        fn close_running_processes(&self) -> Result<(), SystemError> {
            for image in ["Keeva.exe", "KeevaNativeMessagingHost.exe"] {
                let _ = Command::new("taskkill")
                    .args(["/IM", image, "/F", "/T"])
                    .output();
            }
            Ok(())
        }

        fn extract_payload(&self, install_dir: &str) -> Result<(), SystemError> {
            extract_embedded_payload(&self.exe_bytes, Path::new(install_dir), |_, _, _| {})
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
            let registrar = ChromeRegistrar::for_windows_install(
                PathBuf::from(install_dir),
                scope == InstallScope::AllUsers,
            );
            registrar
                .unregister(DEFAULT_HOST_ID)
                .map_err(|e| SystemError::Message(format!("unregister failed: {e:?}")))
        }

        fn relaunch_elevated(&self, args: &[String]) -> Result<(), SystemError> {
            let op = wide_null("runas");
            let file = wide_null(&self.self_exe.to_string_lossy());
            let joined = args
                .iter()
                .map(|a| {
                    if a.contains(' ') {
                        format!("\"{a}\"")
                    } else {
                        a.clone()
                    }
                })
                .collect::<Vec<_>>()
                .join(" ");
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
            let exe = Path::new(install_dir).join("Keeva.exe");
            Command::new(exe)
                .spawn()
                .map(|_| ())
                .map_err(|e| SystemError::Message(e.to_string()))
        }

        fn schedule_remove_install_dir(&self, install_dir: &str) -> Result<(), SystemError> {
            let dir = install_dir.replace('"', "");
            let _ = Command::new("cmd.exe")
                .args([
                    "/C",
                    &format!("ping 127.0.0.1 -n 2 > nul & rmdir /S /Q \"{dir}\""),
                ])
                .spawn();
            Ok(())
        }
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
        let status = Command::new("powershell")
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
            self.0
                .borrow_mut()
                .events
                .push(format!("elevate:{}", args.join(" ")));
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
            all_install: Some(InstalledRecord {
                version: "1.1.1".to_owned(),
                install_dir: r"C:\Program Files\Keeva".to_owned(),
                scope: InstallScope::AllUsers,
            }),
            ..MockState::default()
        };
        let mock = MockOps(Rc::new(RefCell::new(state)));
        let engine = InstallerEngine::new(mock, InstallerArgs::default(), "1.1.2".to_owned());
        assert_eq!(engine.state.screen, Screen::Error);
        assert_eq!(engine.state.error_message, CROSS_SCOPE_ERROR);
    }
}
