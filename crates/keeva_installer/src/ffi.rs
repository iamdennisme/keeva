//! Minimal C-ABI surface consumed by the Win32 Direct2D installer shell.

use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::ptr;

pub type ProgressCallback = Option<extern "C" fn(*mut c_void, *const c_char)>;

#[cfg(target_os = "windows")]
use crate::cli::InstallerArgs;
#[cfg(target_os = "windows")]
use crate::engine::{InstallerEngine, win32::Win32SystemOps};
#[cfg(target_os = "windows")]
use crate::payload::read_embedded_manifest;
#[cfg(target_os = "windows")]
use crate::state::{UiCommand, UiResponse};

pub struct InstallerHandle {
    #[cfg(target_os = "windows")]
    engine: InstallerEngine<Win32SystemOps>,
    #[cfg(not(target_os = "windows"))]
    _stub: (),
}

fn into_c_string(text: String) -> *mut c_char {
    CString::new(text).map_or(ptr::null_mut(), CString::into_raw)
}

/// # Safety
/// When `argc > 1` and `argv` is non-null, `argv` must point to at least `argc`
/// valid pointers to NUL-terminated C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_installer_create(
    argc: c_int,
    argv: *const *const c_char,
) -> *mut InstallerHandle {
    #[cfg(target_os = "windows")]
    {
        let mut raw_args = Vec::new();
        if argc > 1 && !argv.is_null() {
            for i in 1..(argc as isize) {
                let ptr = unsafe { *argv.offset(i) };
                if !ptr.is_null()
                    && let Ok(s) = unsafe { CStr::from_ptr(ptr) }.to_str()
                {
                    raw_args.push(s.to_owned());
                }
            }
        }
        let Ok(args) = InstallerArgs::parse(raw_args) else {
            return ptr::null_mut();
        };
        let Ok(ops) = Win32SystemOps::from_current_exe() else {
            return ptr::null_mut();
        };
        let version = match read_embedded_manifest(&ops.exe_bytes) {
            Ok(manifest) => manifest.version,
            _ => return ptr::null_mut(),
        };
        let engine = InstallerEngine::new(ops, args, version);
        Box::into_raw(Box::new(InstallerHandle { engine }))
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = (argc, argv);
        Box::into_raw(Box::new(InstallerHandle { _stub: () }))
    }
}

/// # Safety
/// `handle` must be a valid pointer returned by `keeva_installer_create`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_installer_initial_state_json(
    handle: *const InstallerHandle,
) -> *mut c_char {
    #[cfg(target_os = "windows")]
    {
        let Some(h) = (unsafe { handle.as_ref() }) else {
            return ptr::null_mut();
        };
        let payload = serde_json::to_string(&UiResponse::State {
            state: h.engine.state.clone(),
        })
        .unwrap_or_default();
        into_c_string(payload)
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = handle;
        into_c_string("{}".to_owned())
    }
}

/// # Safety
/// `handle` must be a valid pointer from `keeva_installer_create` and `json_utf8` a valid NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_installer_handle_message(
    handle: *mut InstallerHandle,
    json_utf8: *const c_char,
) -> *mut c_char {
    unsafe {
        keeva_installer_handle_message_with_progress(handle, json_utf8, None, ptr::null_mut())
    }
}

/// # Safety
/// `handle` must be a valid pointer from `keeva_installer_create` and `json_utf8` a valid NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_installer_handle_message_with_progress(
    handle: *mut InstallerHandle,
    json_utf8: *const c_char,
    on_progress: ProgressCallback,
    user_data: *mut c_void,
) -> *mut c_char {
    let _ = (handle, json_utf8, on_progress, user_data);
    #[cfg(target_os = "windows")]
    {
        let (Some(h), false) = (unsafe { handle.as_mut() }, json_utf8.is_null()) else {
            return ptr::null_mut();
        };
        let Ok(raw) = unsafe { CStr::from_ptr(json_utf8) }.to_str() else {
            return ptr::null_mut();
        };
        let Ok(cmd) = serde_json::from_str::<UiCommand>(raw) else {
            return into_c_string(serde_json::to_string(&UiResponse::Noop).unwrap_or_default());
        };
        let response = h.engine.handle_command_with_progress(cmd, |state| {
            if let Some(cb) = on_progress
                && let Ok(json) = serde_json::to_string(&UiResponse::State {
                    state: state.clone(),
                })
                && let Ok(c_json) = CString::new(json)
            {
                cb(user_data, c_json.as_ptr());
            }
        });
        let text = serde_json::to_string(&response).unwrap_or_default();
        into_c_string(text)
    }
    #[cfg(not(target_os = "windows"))]
    {
        into_c_string(r#"{"type":"noop"}"#.to_owned())
    }
}

/// # Safety
/// `handle` must be a valid pointer returned by `keeva_installer_create`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_installer_run_silent(handle: *mut InstallerHandle) -> c_int {
    let _ = handle;
    #[cfg(target_os = "windows")]
    {
        let Some(h) = (unsafe { handle.as_mut() }) else {
            return 1;
        };
        if h.engine.run_silent().is_ok() { 0 } else { 1 }
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = CStr::from_bytes_with_nul;
        0
    }
}

/// # Safety
/// `ptr` must have been returned by this library or be null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_installer_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            drop(CString::from_raw(ptr));
        }
    }
}

/// # Safety
/// `handle` must have been returned by `keeva_installer_create` or be null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_installer_destroy(handle: *mut InstallerHandle) {
    if !handle.is_null() {
        unsafe {
            drop(Box::from_raw(handle));
        }
    }
}
