//! Shared Native Messaging Helper library and IPC primitives across desktop platforms.

pub mod browser_host;
pub mod framing;
pub mod protocol;

#[cfg(target_os = "macos")]
pub mod macos;

#[cfg(target_os = "linux")]
pub mod linux;

#[cfg(target_os = "windows")]
pub mod windows;

/// C-ABI callback table supplied by the tiny macOS ObjC shim (`NSRunningApplication`/`NSWorkspace`).
#[cfg(target_os = "macos")]
#[repr(C)]
pub struct MacOsHostCallbacks {
    pub user_data: *mut std::ffi::c_void,
    pub is_app_running: Option<unsafe extern "C" fn(*mut std::ffi::c_void) -> bool>,
    pub launch_app_at_path:
        Option<unsafe extern "C" fn(*mut std::ffi::c_void, *const std::ffi::c_char) -> bool>,
}

/// C-ABI entrypoint for the macOS Native Messaging Helper shim.
///
/// # Safety
/// `callbacks` must be valid for the duration of the call when non-null.
#[cfg(target_os = "macos")]
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_native_host_run_macos(
    callbacks: *const MacOsHostCallbacks,
) -> std::ffi::c_int {
    macos::run_helper(callbacks)
}

/// C-ABI entrypoint for standalone Linux/Windows helper shims.
#[unsafe(no_mangle)]
pub extern "C" fn keeva_native_host_main() -> std::ffi::c_int {
    #[cfg(target_os = "linux")]
    {
        linux::run_helper()
    }
    #[cfg(target_os = "windows")]
    {
        windows::run_helper()
    }
    #[cfg(not(any(target_os = "linux", target_os = "windows")))]
    {
        1
    }
}
