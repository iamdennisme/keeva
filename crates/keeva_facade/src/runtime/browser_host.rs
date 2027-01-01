//! Runtime lifecycle for desktop browser Native Messaging host registration.
//!
//! macOS registers/unregisters directly alongside the local IPC listener.
//! Windows Portable (detected via `.portable` next to `Keeva.exe`) inspects
//! effective `HKCU`/`HKLM` registration read-only at startup, auto-registers
//! `HKCU` on IPC listen when unregistered or stale, avoids silently overwriting
//! a live conflicting installation, and exposes explicit register/remove actions.

#[cfg(any(target_os = "windows", test))]
use std::path::PathBuf;
#[cfg(any(target_os = "windows", test))]
use std::sync::{Arc, Mutex};

#[cfg(any(target_os = "windows", test))]
use keeva_native_host::browser_host::{
    WindowsBrowserHostError, WindowsBrowserHostState, WindowsRegistryStore,
    inspect_windows_portable_hosts, register_windows_portable_hosts,
    unregister_owned_windows_portable_hosts,
};

#[cfg_attr(not(any(target_os = "windows", test)), allow(dead_code))]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum BrowserHostRegistrationStatus {
    Registered,
    NotRegistered,
    Conflict,
    Failed,
}

#[cfg_attr(not(any(target_os = "windows", test)), allow(dead_code))]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum BrowserHostErrorKind {
    HelperMissing,
    PermissionDenied,
    Io,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct BrowserHostRegistrationSnapshot {
    pub(crate) status: BrowserHostRegistrationStatus,
    pub(crate) conflict_path: Option<String>,
    pub(crate) error: Option<BrowserHostErrorKind>,
}

#[cfg(any(target_os = "windows", test))]
impl From<&WindowsBrowserHostState> for BrowserHostRegistrationSnapshot {
    fn from(state: &WindowsBrowserHostState) -> Self {
        match state {
            WindowsBrowserHostState::Registered => Self {
                status: BrowserHostRegistrationStatus::Registered,
                conflict_path: None,
                error: None,
            },
            WindowsBrowserHostState::NotRegistered => Self {
                status: BrowserHostRegistrationStatus::NotRegistered,
                conflict_path: None,
                error: None,
            },
            WindowsBrowserHostState::Conflict { existing_dir } => Self {
                status: BrowserHostRegistrationStatus::Conflict,
                conflict_path: existing_dir.clone(),
                error: None,
            },
            WindowsBrowserHostState::Failed(err) => Self {
                status: BrowserHostRegistrationStatus::Failed,
                conflict_path: None,
                error: Some(match err {
                    WindowsBrowserHostError::HelperMissing => BrowserHostErrorKind::HelperMissing,
                    WindowsBrowserHostError::PermissionDenied => {
                        BrowserHostErrorKind::PermissionDenied
                    }
                    WindowsBrowserHostError::Io => BrowserHostErrorKind::Io,
                }),
            },
        }
    }
}

enum BrowserHostMode {
    #[cfg(target_os = "macos")]
    Macos,
    #[cfg(any(target_os = "windows", test))]
    WindowsPortable {
        dir: PathBuf,
        registry: Arc<dyn WindowsRegistryStore>,
        state: Mutex<WindowsBrowserHostState>,
    },
    #[cfg(not(target_os = "macos"))]
    Disabled,
}

pub(crate) struct BrowserHostService {
    mode: BrowserHostMode,
}

impl BrowserHostService {
    pub(crate) fn new() -> Self {
        #[cfg(target_os = "macos")]
        {
            Self {
                mode: BrowserHostMode::Macos,
            }
        }
        #[cfg(target_os = "windows")]
        {
            if let Some(dir) = std::env::current_exe()
                .ok()
                .and_then(|exe| exe.parent().map(std::path::Path::to_path_buf))
                .filter(|dir| crate::runtime::update::is_windows_portable_dir(dir))
            {
                let registry: Arc<dyn WindowsRegistryStore> =
                    Arc::new(keeva_native_host::browser_host::SystemWindowsRegistry);
                let initial = inspect_windows_portable_hosts(&dir, registry.as_ref());
                return Self {
                    mode: BrowserHostMode::WindowsPortable {
                        dir,
                        registry,
                        state: Mutex::new(initial),
                    },
                };
            }
            Self {
                mode: BrowserHostMode::Disabled,
            }
        }
        #[cfg(not(any(target_os = "macos", target_os = "windows")))]
        {
            Self {
                mode: BrowserHostMode::Disabled,
            }
        }
    }

    #[cfg(test)]
    pub(crate) fn new_windows_portable_for_test(
        dir: PathBuf,
        registry: Arc<dyn WindowsRegistryStore>,
    ) -> Self {
        let initial = inspect_windows_portable_hosts(&dir, registry.as_ref());
        Self {
            mode: BrowserHostMode::WindowsPortable {
                dir,
                registry,
                state: Mutex::new(initial),
            },
        }
    }

    pub(crate) fn view(&self) -> Option<BrowserHostRegistrationSnapshot> {
        match &self.mode {
            #[cfg(any(target_os = "windows", test))]
            BrowserHostMode::WindowsPortable { state, .. } => {
                let guard = state.lock().unwrap_or_else(|e| e.into_inner());
                Some(BrowserHostRegistrationSnapshot::from(&*guard))
            }
            #[cfg(target_os = "macos")]
            BrowserHostMode::Macos => None,
            #[cfg(not(target_os = "macos"))]
            BrowserHostMode::Disabled => None,
        }
    }

    pub(crate) fn on_ipc_listening(&self) -> bool {
        match &self.mode {
            #[cfg(target_os = "macos")]
            BrowserHostMode::Macos => {
                sync_macos_browser_host(true);
                false
            }
            #[cfg(any(target_os = "windows", test))]
            BrowserHostMode::WindowsPortable {
                dir,
                registry,
                state,
            } => {
                let inspected = inspect_windows_portable_hosts(dir, registry.as_ref());
                let next = if matches!(inspected, WindowsBrowserHostState::NotRegistered) {
                    register_windows_portable_hosts(dir, registry.as_ref())
                } else {
                    inspected
                };
                let mut guard = state.lock().unwrap_or_else(|e| e.into_inner());
                if *guard != next {
                    *guard = next;
                    true
                } else {
                    false
                }
            }
            #[cfg(not(target_os = "macos"))]
            BrowserHostMode::Disabled => false,
        }
    }

    pub(crate) fn on_ipc_stopped(&self) -> bool {
        match &self.mode {
            #[cfg(target_os = "macos")]
            BrowserHostMode::Macos => {
                sync_macos_browser_host(false);
                false
            }
            #[cfg(any(target_os = "windows", test))]
            BrowserHostMode::WindowsPortable {
                dir,
                registry,
                state,
            } => {
                let next = unregister_owned_windows_portable_hosts(dir, registry.as_ref());
                let mut guard = state.lock().unwrap_or_else(|e| e.into_inner());
                if *guard != next {
                    *guard = next;
                    true
                } else {
                    false
                }
            }
            #[cfg(not(target_os = "macos"))]
            BrowserHostMode::Disabled => false,
        }
    }

    pub(crate) fn register_manual(&self) -> bool {
        match &self.mode {
            #[cfg(any(target_os = "windows", test))]
            BrowserHostMode::WindowsPortable {
                dir,
                registry,
                state,
            } => {
                let next = register_windows_portable_hosts(dir, registry.as_ref());
                let mut guard = state.lock().unwrap_or_else(|e| e.into_inner());
                *guard = next;
                true
            }
            #[cfg(target_os = "macos")]
            BrowserHostMode::Macos => false,
            #[cfg(not(target_os = "macos"))]
            BrowserHostMode::Disabled => false,
        }
    }

    pub(crate) fn unregister_manual(&self) -> bool {
        match &self.mode {
            #[cfg(any(target_os = "windows", test))]
            BrowserHostMode::WindowsPortable {
                dir,
                registry,
                state,
            } => {
                let next = unregister_owned_windows_portable_hosts(dir, registry.as_ref());
                let mut guard = state.lock().unwrap_or_else(|e| e.into_inner());
                *guard = next;
                true
            }
            #[cfg(target_os = "macos")]
            BrowserHostMode::Macos => false,
            #[cfg(not(target_os = "macos"))]
            BrowserHostMode::Disabled => false,
        }
    }
}

#[cfg(target_os = "macos")]
fn sync_macos_browser_host(register: bool) {
    use keeva_native_host::browser_host::{
        BrowserHostRegistry, DEFAULT_HOST_ID, HostRegistrationTarget, resolve_current_macos_helper,
    };

    let Some(helper) = resolve_current_macos_helper() else {
        return;
    };
    let registry = BrowserHostRegistry::default_desktop();
    if register {
        let target = HostRegistrationTarget::default_for_helper(helper);
        let _ = registry.register_all(&target);
    } else {
        let _ = registry.unregister_all(DEFAULT_HOST_ID);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_native_host::browser_host::{
        CHROME_WINDOWS_REGISTRY_SUBKEY, DEFAULT_FIREFOX_EXTENSION_ID, EDGE_WINDOWS_REGISTRY_SUBKEY,
        FIREFOX_WINDOWS_REGISTRY_SUBKEY, HostRegistrationTarget, write_firefox_manifest_atomic,
        write_manifest_atomic,
    };
    use keeva_native_host::protocol::HELPER_BINARY_NAME_WIN;
    use keeva_platform::FileError;
    use std::collections::HashMap;
    use std::fs;
    use std::path::Path;

    #[derive(Default)]
    struct MemoryRegistry {
        values: Mutex<HashMap<(bool, String), String>>,
        writes: Mutex<usize>,
    }

    impl MemoryRegistry {
        fn set(&self, all_users: bool, subkey: &str, value: &str) {
            self.values
                .lock()
                .unwrap()
                .insert((all_users, subkey.to_owned()), value.to_owned());
        }

        fn get(&self, all_users: bool, subkey: &str) -> Option<String> {
            self.values
                .lock()
                .unwrap()
                .get(&(all_users, subkey.to_owned()))
                .cloned()
        }

        fn write_count(&self) -> usize {
            *self.writes.lock().unwrap()
        }
    }

    impl WindowsRegistryStore for MemoryRegistry {
        fn read_default_string(
            &self,
            all_users: bool,
            subkey: &str,
        ) -> Result<Option<String>, FileError> {
            Ok(self.get(all_users, subkey))
        }

        fn write_default_string(
            &self,
            all_users: bool,
            subkey: &str,
            value: &str,
        ) -> Result<(), FileError> {
            *self.writes.lock().unwrap() += 1;
            self.set(all_users, subkey, value);
            Ok(())
        }

        fn delete_key(&self, all_users: bool, subkey: &str) -> Result<(), FileError> {
            self.values
                .lock()
                .unwrap()
                .remove(&(all_users, subkey.to_owned()));
            Ok(())
        }
    }

    fn write_helper(dir: &Path) -> PathBuf {
        let helper = dir.join(HELPER_BINARY_NAME_WIN);
        fs::write(&helper, b"synthetic-helper").unwrap();
        helper
    }

    #[test]
    fn startup_does_not_write_and_listen_auto_registers_when_unregistered() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path().to_path_buf();
        write_helper(&dir);
        let reg = Arc::new(MemoryRegistry::default());

        let svc = BrowserHostService::new_windows_portable_for_test(dir.clone(), reg.clone());
        assert_eq!(reg.write_count(), 0);
        assert_eq!(
            svc.view().unwrap().status,
            BrowserHostRegistrationStatus::NotRegistered
        );

        assert!(svc.on_ipc_listening());
        assert_eq!(
            svc.view().unwrap().status,
            BrowserHostRegistrationStatus::Registered
        );
        assert_eq!(reg.write_count(), 3);
        assert!(dir.join("tech.taicheng.keeva.json").is_file());
        assert!(dir.join("tech.taicheng.keeva.firefox.json").is_file());

        assert!(svc.on_ipc_stopped());
        assert_eq!(
            svc.view().unwrap().status,
            BrowserHostRegistrationStatus::NotRegistered
        );
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_none());
        assert!(reg.get(false, EDGE_WINDOWS_REGISTRY_SUBKEY).is_none());
        assert!(reg.get(false, FIREFOX_WINDOWS_REGISTRY_SUBKEY).is_none());
    }

    #[test]
    fn listen_skips_conflict_and_manual_register_and_unregister_preserve_hklm() {
        let install_tmp = tempfile::tempdir().unwrap();
        let install_dir = install_tmp.path();
        let install_helper = write_helper(install_dir);
        let target = HostRegistrationTarget::default_for_helper(install_helper);
        let install_chrome = install_dir.join("tech.taicheng.keeva.json");
        let install_ff = install_dir.join("tech.taicheng.keeva.firefox.json");
        write_manifest_atomic(&install_chrome, install_dir, &target).unwrap();
        write_firefox_manifest_atomic(
            &install_ff,
            install_dir,
            &target,
            DEFAULT_FIREFOX_EXTENSION_ID,
        )
        .unwrap();

        let reg = Arc::new(MemoryRegistry::default());
        reg.set(
            true,
            CHROME_WINDOWS_REGISTRY_SUBKEY,
            install_chrome.to_str().unwrap(),
        );
        reg.set(
            true,
            EDGE_WINDOWS_REGISTRY_SUBKEY,
            install_chrome.to_str().unwrap(),
        );
        reg.set(
            true,
            FIREFOX_WINDOWS_REGISTRY_SUBKEY,
            install_ff.to_str().unwrap(),
        );

        let portable_tmp = tempfile::tempdir().unwrap();
        let portable_dir = portable_tmp.path().to_path_buf();
        write_helper(&portable_dir);

        let svc = BrowserHostService::new_windows_portable_for_test(portable_dir, reg.clone());
        let initial = svc.view().unwrap();
        assert_eq!(initial.status, BrowserHostRegistrationStatus::Conflict);
        assert!(initial.conflict_path.is_some());
        assert_eq!(reg.write_count(), 0);

        // Auto-listen must NOT overwrite live HKLM conflict.
        assert!(!svc.on_ipc_listening());
        assert_eq!(reg.write_count(), 0);
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_none());

        // Manual register overrides HKCU for this portable folder.
        assert!(svc.register_manual());
        assert_eq!(
            svc.view().unwrap().status,
            BrowserHostRegistrationStatus::Registered
        );
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_some());

        // Manual unregister removes only owned HKCU keys and exposes HKLM conflict again.
        assert!(svc.unregister_manual());
        assert_eq!(
            svc.view().unwrap().status,
            BrowserHostRegistrationStatus::Conflict
        );
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_none());
        assert!(reg.get(true, CHROME_WINDOWS_REGISTRY_SUBKEY).is_some());
    }
}
