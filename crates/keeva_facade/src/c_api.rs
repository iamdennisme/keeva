//! Desktop C-ABI bridge matching `crates/keeva_facade/include/keeva_host.h`.
//!
//! Native hosts pass a `KeevaPlatformVTable` at startup and complete async
//! operations via `keeva_host_complete_op` without blocking OS main loops.

use std::collections::HashMap;
use std::ffi::{CStr, c_char, c_void};
use std::ptr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock, mpsc};

use keeva_core::{CloseCoordinationKind, CloseScope, SystemEvent};
use keeva_platform::{
    BiometricMethod, ClipboardClearResult, CreatedFile, FileError, FileIdentity, FileRead,
    FileSelection, GlobalHotkey, ImageReadError, InputInjectionCapability, InputInjectionError,
    InputStep, InstallPackageError, InstallPackageOutcome, KeychainError, KeychainInteraction,
    KeychainPolicy, KeychainPromptKind, PackageKind, Platform, PlatformFailure, PlatformResult,
    SaveGrant, StatusItem, SystemErrorDetail, WebAuthError,
};
use serde::Serialize;
use zeroize::Zeroizing;

use crate::runtime::close_driver::CloseHostCallbacks;
use crate::runtime::{HostRuntime, labels};

pub const KEEVA_HOST_ABI_VERSION: u32 = 2;

const KEYCHAIN_INTERACTION_SILENT: u32 = 0;
const KEYCHAIN_INTERACTION_FOREGROUND: u32 = 1;
const KEYCHAIN_INTERACTION_EXTERNAL: u32 = 2;

const OP_OK: u32 = 0;
const OP_ERR_NOT_FOUND: u32 = 1;
const OP_ERR_PERMISSION_DENIED: u32 = 2;
const OP_ERR_ALREADY_EXISTS: u32 = 3;
const OP_ERR_TOO_LARGE: u32 = 4;
const OP_ERR_INVALID_REFERENCE: u32 = 5;
const OP_ERR_UNSUPPORTED: u32 = 6;
const OP_ERR_IO: u32 = 7;
const OP_ERR_OUTCOME_UNCERTAIN: u32 = 8;
const OP_ERR_CANCELLED: u32 = 10;
const OP_ERR_UNAVAILABLE: u32 = 11;
#[allow(dead_code)]
const OP_ERR_FAILED: u32 = 12;
const OP_ERR_EMPTY: u32 = 13;
const OP_ERR_NOT_FOREGROUND: u32 = 14;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct KeevaPlatformVTable {
    pub abi_version: u32,
    pub user_data: *mut c_void,

    pub pick_open_file: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char)>,
    pub pick_save_file:
        Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, *const c_char, *const c_char)>,
    pub application_support_directory: Option<unsafe extern "C" fn(*mut c_void, u64)>,
    pub create_reference: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char)>,
    pub read_file: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, u64)>,
    pub atomic_replace:
        Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, *const u8, usize)>,
    pub write_new_file:
        Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, *const u8, usize)>,

    pub keychain_put: Option<
        unsafe extern "C" fn(*mut c_void, u64, *const c_char, *const u8, usize, u32, *const c_char),
    >,
    pub keychain_get:
        Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, u32, *const c_char)>,
    pub keychain_delete: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char)>,
    pub keychain_list: Option<unsafe extern "C" fn(*mut c_void, u64)>,
    pub biometric_capability: Option<unsafe extern "C" fn(*mut c_void, u64)>,

    pub clipboard_write: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, bool)>,
    pub clipboard_clear_if_token: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char)>,
    pub clipboard_read_image: Option<unsafe extern "C" fn(*mut c_void, u64, u32, u64)>,
    pub capture_screen_image:
        Option<unsafe extern "C" fn(*mut c_void, u64, bool, u32, bool, u32, u64)>,
    pub pick_photo_image: Option<unsafe extern "C" fn(*mut c_void, u64, u32, u64)>,
    pub capture_camera_image: Option<unsafe extern "C" fn(*mut c_void, u64, u32, u64)>,

    pub open_url: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char)>,
    pub open_web_auth: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, *const c_char)>,
    pub install_package:
        Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, *const c_char)>,
    pub set_global_hotkey: Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char)>,
    pub input_injection_capability: Option<unsafe extern "C" fn(*mut c_void, u64)>,
    pub perform_input_sequence:
        Option<unsafe extern "C" fn(*mut c_void, u64, *const c_char, *const c_char)>,
    pub open_input_injection_settings: Option<unsafe extern "C" fn(*mut c_void, u64)>,

    pub release_reference: Option<unsafe extern "C" fn(*mut c_void, *const c_char)>,
    pub discard_handle: Option<unsafe extern "C" fn(*mut c_void, *const c_char)>,
    pub discard_save_grant: Option<unsafe extern "C" fn(*mut c_void, *const c_char)>,
    pub reveal_in_file_manager: Option<unsafe extern "C" fn(*mut c_void, *const c_char)>,
    pub set_status_item: Option<unsafe extern "C" fn(*mut c_void, *const c_char)>,
    pub activate_window: Option<unsafe extern "C" fn(*mut c_void)>,
    pub hide_window: Option<unsafe extern "C" fn(*mut c_void)>,
    pub request_application_termination: Option<unsafe extern "C" fn(*mut c_void)>,

    pub prompt_window_close:
        Option<unsafe extern "C" fn(*mut c_void, *const c_char, *const c_char, u32)>,
    pub complete_termination: Option<unsafe extern "C" fn(*mut c_void)>,
}

// SAFETY: Host vtable pointers and user_data remain valid for the process lifetime.
unsafe impl Send for KeevaPlatformVTable {}
unsafe impl Sync for KeevaPlatformVTable {}

pub(crate) struct OpCompletion {
    pub(crate) status: u32,
    pub(crate) payload: Zeroizing<Vec<u8>>,
    pub(crate) system_error: Option<SystemErrorDetail>,
}

#[derive(Default)]
pub(crate) struct OpTable {
    next_id: AtomicU64,
    pending: Mutex<HashMap<u64, mpsc::SyncSender<OpCompletion>>>,
}

impl OpTable {
    pub(crate) fn allocate(&self) -> (u64, mpsc::Receiver<OpCompletion>) {
        let id = self.next_id.fetch_add(1, Ordering::Relaxed) + 1;
        let (tx, rx) = mpsc::sync_channel(1);
        self.pending
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(id, tx);
        (id, rx)
    }

    pub(crate) fn complete(&self, op_id: u64, completion: OpCompletion) {
        if let Some(tx) = self
            .pending
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&op_id)
        {
            let _ = tx.send(completion);
        }
    }

    pub(crate) fn cancel_all(&self) {
        let drained: Vec<_> = self
            .pending
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .drain()
            .map(|(_, tx)| tx)
            .collect();
        for tx in drained {
            let _ = tx.send(OpCompletion {
                status: OP_ERR_CANCELLED,
                payload: Zeroizing::new(Vec::new()),
                system_error: None,
            });
        }
    }
}

pub(crate) struct CPlatformAdapter {
    vtable: KeevaPlatformVTable,
    ops: Arc<OpTable>,
}

impl CPlatformAdapter {
    pub(crate) fn new(vtable: KeevaPlatformVTable, ops: Arc<OpTable>) -> Self {
        Self { vtable, ops }
    }

    fn wait_op(&self, rx: mpsc::Receiver<OpCompletion>) -> OpCompletion {
        rx.recv().unwrap_or(OpCompletion {
            status: OP_ERR_CANCELLED,
            payload: Zeroizing::new(Vec::new()),
            system_error: None,
        })
    }

    fn map_file_err(status: u32, sys: Option<SystemErrorDetail>) -> PlatformFailure<FileError> {
        let error = match status {
            OP_ERR_NOT_FOUND => FileError::NotFound,
            OP_ERR_PERMISSION_DENIED => FileError::PermissionDenied,
            OP_ERR_ALREADY_EXISTS => FileError::AlreadyExists,
            OP_ERR_TOO_LARGE => FileError::TooLarge,
            OP_ERR_INVALID_REFERENCE => FileError::InvalidReference,
            OP_ERR_UNSUPPORTED => FileError::Unsupported,
            OP_ERR_IO => FileError::Io,
            OP_ERR_OUTCOME_UNCERTAIN => FileError::OutcomeUncertain,
            _ => FileError::Unexpected,
        };
        PlatformFailure::with_system_error(error, sys)
    }

    fn map_keychain_err(
        status: u32,
        sys: Option<SystemErrorDetail>,
    ) -> PlatformFailure<KeychainError> {
        let error = match status {
            OP_ERR_CANCELLED => KeychainError::Cancelled,
            OP_ERR_NOT_FOREGROUND => KeychainError::NotForeground,
            OP_ERR_NOT_FOUND => KeychainError::NotFound,
            OP_ERR_UNAVAILABLE | OP_ERR_UNSUPPORTED => KeychainError::Unavailable,
            _ => KeychainError::Failed,
        };
        PlatformFailure::with_system_error(error, sys)
    }

    fn map_image_err(
        status: u32,
        sys: Option<SystemErrorDetail>,
    ) -> PlatformFailure<ImageReadError> {
        let error = match status {
            OP_ERR_EMPTY => ImageReadError::Empty,
            OP_ERR_TOO_LARGE => ImageReadError::TooLarge,
            OP_ERR_PERMISSION_DENIED => ImageReadError::PermissionDenied,
            OP_ERR_CANCELLED => ImageReadError::Cancelled,
            OP_ERR_UNAVAILABLE => ImageReadError::Unavailable,
            OP_ERR_UNSUPPORTED => ImageReadError::Unsupported,
            _ => ImageReadError::Failed,
        };
        PlatformFailure::with_system_error(error, sys)
    }

    fn map_web_auth_err(
        status: u32,
        sys: Option<SystemErrorDetail>,
    ) -> PlatformFailure<WebAuthError> {
        let error = match status {
            OP_ERR_CANCELLED => WebAuthError::Cancelled,
            OP_ERR_UNSUPPORTED => WebAuthError::Unsupported,
            _ => WebAuthError::Failed,
        };
        PlatformFailure::with_system_error(error, sys)
    }

    fn map_install_package_err(
        status: u32,
        sys: Option<SystemErrorDetail>,
    ) -> PlatformFailure<InstallPackageError> {
        let error = match status {
            OP_ERR_NOT_FOUND => InstallPackageError::NotFound,
            OP_ERR_PERMISSION_DENIED => InstallPackageError::PermissionDenied,
            OP_ERR_INVALID_REFERENCE => InstallPackageError::VerificationFailed,
            OP_ERR_UNSUPPORTED => InstallPackageError::Unsupported,
            _ => InstallPackageError::Failed,
        };
        PlatformFailure::with_system_error(error, sys)
    }

    fn map_input_injection_err(
        status: u32,
        system_error: Option<SystemErrorDetail>,
    ) -> PlatformFailure<InputInjectionError> {
        let error = match status {
            OP_ERR_PERMISSION_DENIED => InputInjectionError::PermissionDenied,
            OP_ERR_NOT_FOREGROUND => InputInjectionError::FocusChanged,
            OP_ERR_ALREADY_EXISTS => InputInjectionError::HotkeyConflict,
            OP_ERR_CANCELLED => InputInjectionError::Cancelled,
            OP_ERR_UNSUPPORTED => InputInjectionError::Unsupported,
            _ => InputInjectionError::Failed,
        };
        PlatformFailure::with_system_error(error, system_error)
    }

    fn current_locale() -> String {
        HostRuntime::global()
            .map(|rt| rt.locale())
            .unwrap_or_else(|| "en-US".to_owned())
    }
}

struct ZeroizingCString(Zeroizing<Vec<u8>>);

impl ZeroizingCString {
    fn new(text: &str) -> Option<Self> {
        if text.bytes().any(|b| b == 0) {
            return None;
        }
        let mut buf = Vec::with_capacity(text.len() + 1);
        buf.extend_from_slice(text.as_bytes());
        buf.push(0);
        Some(Self(Zeroizing::new(buf)))
    }

    fn as_ptr(&self) -> *const c_char {
        self.0.as_ptr().cast::<c_char>()
    }
}

fn try_cstr(text: &str) -> Option<ZeroizingCString> {
    ZeroizingCString::new(text)
}

#[derive(serde::Deserialize)]
struct ReadFileMeta {
    identity: Option<FileIdentity>,
    writable: Option<bool>,
}

#[derive(Serialize)]
struct StatusActionWire<'a> {
    id: &'a str,
    title: &'a str,
    enabled: bool,
    reference: &'a str,
    #[serde(rename = "separatorBefore")]
    separator_before: bool,
}

#[derive(Serialize)]
struct StatusItemWire<'a> {
    header: &'a str,
    #[serde(rename = "primaryReference")]
    primary_reference: &'a str,
    actions: Vec<StatusActionWire<'a>>,
}

impl Platform for CPlatformAdapter {
    fn pick_open_file(
        &self,
        extensions: &[String],
    ) -> PlatformResult<Option<FileSelection>, FileError> {
        let Some(f) = self.vtable.pick_open_file else {
            return Err(PlatformFailure::new(FileError::Unsupported));
        };
        let exts_json = serde_json::to_string(extensions).unwrap_or_else(|_| "[]".into());
        let Some(exts) = try_cstr(&exts_json) else {
            return Err(PlatformFailure::new(FileError::InvalidReference));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, exts.as_ptr()) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_file_err(comp.status, comp.system_error));
        }
        if comp.payload.is_empty() {
            return Ok(None);
        }
        serde_json::from_slice(&comp.payload)
            .map(Some)
            .map_err(|_| PlatformFailure::new(FileError::Unexpected))
    }

    fn pick_save_file(
        &self,
        suggested_name: &str,
        extensions: &[String],
        initial_directory: Option<&str>,
    ) -> PlatformResult<Option<SaveGrant>, FileError> {
        let Some(f) = self.vtable.pick_save_file else {
            return Err(PlatformFailure::new(FileError::Unsupported));
        };
        let exts_json = serde_json::to_string(extensions).unwrap_or_else(|_| "[]".into());
        let (Some(name), Some(exts)) = (try_cstr(suggested_name), try_cstr(&exts_json)) else {
            return Err(PlatformFailure::new(FileError::InvalidReference));
        };
        let initial_dir_cstr = match initial_directory {
            Some(dir) if !dir.trim().is_empty() => Some(
                try_cstr(dir).ok_or_else(|| PlatformFailure::new(FileError::InvalidReference))?,
            ),
            _ => None,
        };
        let initial_dir_ptr = initial_dir_cstr
            .as_ref()
            .map_or(std::ptr::null(), |s| s.as_ptr());
        let (op_id, rx) = self.ops.allocate();
        unsafe {
            f(
                self.vtable.user_data,
                op_id,
                name.as_ptr(),
                exts.as_ptr(),
                initial_dir_ptr,
            )
        };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_file_err(comp.status, comp.system_error));
        }
        if comp.payload.is_empty() {
            return Ok(None);
        }
        #[derive(serde::Deserialize)]
        struct SaveGrantWire {
            token: String,
            display_name: Option<String>,
            directory: Option<String>,
            destination_identity: Option<FileIdentity>,
        }
        serde_json::from_slice::<SaveGrantWire>(&comp.payload)
            .map(|w| {
                Some(SaveGrant {
                    token: w.token,
                    display_name: w.display_name,
                    directory: w.directory,
                    destination_identity: w.destination_identity,
                })
            })
            .map_err(|_| PlatformFailure::new(FileError::Unexpected))
    }

    fn application_support_directory(&self) -> PlatformResult<String, FileError> {
        let Some(f) = self.vtable.application_support_directory else {
            return Err(PlatformFailure::new(FileError::Unsupported));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_file_err(comp.status, comp.system_error));
        }
        String::from_utf8(comp.payload.to_vec())
            .map_err(|_| PlatformFailure::new(FileError::Unexpected))
    }

    fn create_reference(&self, handle: &str) -> PlatformResult<FileSelection, FileError> {
        let Some(f) = self.vtable.create_reference else {
            return Err(PlatformFailure::new(FileError::Unsupported));
        };
        let Some(h) = try_cstr(handle) else {
            return Err(PlatformFailure::new(FileError::InvalidReference));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, h.as_ptr()) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_file_err(comp.status, comp.system_error));
        }
        serde_json::from_slice(&comp.payload)
            .map_err(|_| PlatformFailure::new(FileError::Unexpected))
    }

    fn release_reference(&self, reference: &str) {
        if let (Some(f), Some(r)) = (self.vtable.release_reference, try_cstr(reference)) {
            unsafe { f(self.vtable.user_data, r.as_ptr()) };
        }
    }

    fn discard_handle(&self, handle: &str) {
        if let (Some(f), Some(h)) = (self.vtable.discard_handle, try_cstr(handle)) {
            unsafe { f(self.vtable.user_data, h.as_ptr()) };
        }
    }

    fn read_file(&self, reference: &str, max_bytes: u64) -> PlatformResult<FileRead, FileError> {
        let Some(f) = self.vtable.read_file else {
            return Err(PlatformFailure::new(FileError::Unsupported));
        };
        let Some(r) = try_cstr(reference) else {
            return Err(PlatformFailure::new(FileError::InvalidReference));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, r.as_ptr(), max_bytes) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_file_err(comp.status, comp.system_error));
        }
        if comp.payload.len() < 4 {
            return Err(PlatformFailure::new(FileError::Unexpected));
        }
        let meta_len = u32::from_le_bytes([
            comp.payload[0],
            comp.payload[1],
            comp.payload[2],
            comp.payload[3],
        ]) as usize;
        let Some(end) = 4usize.checked_add(meta_len) else {
            return Err(PlatformFailure::new(FileError::Unexpected));
        };
        if comp.payload.len() < end {
            return Err(PlatformFailure::new(FileError::Unexpected));
        }
        let meta: ReadFileMeta = serde_json::from_slice(&comp.payload[4..end])
            .map_err(|_| PlatformFailure::new(FileError::Unexpected))?;
        Ok(FileRead {
            bytes: Zeroizing::new(comp.payload[end..].to_vec()),
            identity: meta.identity,
            writable: meta.writable,
        })
    }

    fn atomic_replace(
        &self,
        reference: &str,
        bytes: &[u8],
    ) -> PlatformResult<Option<FileIdentity>, FileError> {
        let Some(f) = self.vtable.atomic_replace else {
            return Err(PlatformFailure::new(FileError::Unsupported));
        };
        let Some(r) = try_cstr(reference) else {
            return Err(PlatformFailure::new(FileError::InvalidReference));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe {
            f(
                self.vtable.user_data,
                op_id,
                r.as_ptr(),
                bytes.as_ptr(),
                bytes.len(),
            )
        };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_file_err(comp.status, comp.system_error));
        }
        if comp.payload.is_empty() {
            return Ok(None);
        }
        serde_json::from_slice(&comp.payload)
            .map(Some)
            .map_err(|_| PlatformFailure::new(FileError::Unexpected))
    }

    fn write_new_file(&self, grant: &str, bytes: &[u8]) -> PlatformResult<CreatedFile, FileError> {
        let Some(f) = self.vtable.write_new_file else {
            return Err(PlatformFailure::new(FileError::Unsupported));
        };
        let Some(g) = try_cstr(grant) else {
            return Err(PlatformFailure::new(FileError::InvalidReference));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe {
            f(
                self.vtable.user_data,
                op_id,
                g.as_ptr(),
                bytes.as_ptr(),
                bytes.len(),
            )
        };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_file_err(comp.status, comp.system_error));
        }
        #[derive(serde::Deserialize)]
        struct CreatedFileWire {
            reference: String,
            display_name: Option<String>,
            directory: Option<String>,
            identity: Option<FileIdentity>,
        }
        serde_json::from_slice::<CreatedFileWire>(&comp.payload)
            .map(|w| CreatedFile {
                reference: w.reference,
                display_name: w.display_name,
                directory: w.directory,
                identity: w.identity,
            })
            .map_err(|_| PlatformFailure::new(FileError::Unexpected))
    }

    fn discard_save_grant(&self, grant: &str) {
        if let (Some(f), Some(g)) = (self.vtable.discard_save_grant, try_cstr(grant)) {
            unsafe { f(self.vtable.user_data, g.as_ptr()) };
        }
    }

    fn keychain_put(
        &self,
        account: &str,
        bytes: &[u8],
        policy: KeychainPolicy,
        prompt: Option<KeychainPromptKind>,
    ) -> PlatformResult<(), KeychainError> {
        let Some(f) = self.vtable.keychain_put else {
            return Err(PlatformFailure::new(KeychainError::Unavailable));
        };
        let policy_code = match policy {
            KeychainPolicy::BiometricProtected => 0,
            KeychainPolicy::DeviceUnlocked => 1,
        };
        let prompt_str = prompt
            .map(|p| labels::biometric_prompt_text(p, &Self::current_locale()))
            .unwrap_or("");
        let (Some(acc), Some(prompt_c)) = (try_cstr(account), try_cstr(prompt_str)) else {
            return Err(PlatformFailure::new(KeychainError::Failed));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe {
            f(
                self.vtable.user_data,
                op_id,
                acc.as_ptr(),
                bytes.as_ptr(),
                bytes.len(),
                policy_code,
                prompt_c.as_ptr(),
            )
        };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_keychain_err(comp.status, comp.system_error));
        }
        Ok(())
    }

    fn keychain_get(
        &self,
        account: &str,
        interaction: KeychainInteraction,
        prompt: Option<KeychainPromptKind>,
    ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
        let Some(f) = self.vtable.keychain_get else {
            return Err(PlatformFailure::new(KeychainError::Unavailable));
        };
        let prompt_str = prompt
            .map(|p| labels::biometric_prompt_text(p, &Self::current_locale()))
            .unwrap_or("");
        let (Some(acc), Some(prompt_c)) = (try_cstr(account), try_cstr(prompt_str)) else {
            return Err(PlatformFailure::new(KeychainError::Failed));
        };
        let interaction_mode = match interaction {
            KeychainInteraction::Silent => KEYCHAIN_INTERACTION_SILENT,
            KeychainInteraction::ForegroundInteractive => KEYCHAIN_INTERACTION_FOREGROUND,
            KeychainInteraction::ExternalInteractive => KEYCHAIN_INTERACTION_EXTERNAL,
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe {
            f(
                self.vtable.user_data,
                op_id,
                acc.as_ptr(),
                interaction_mode,
                prompt_c.as_ptr(),
            )
        };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_keychain_err(comp.status, comp.system_error));
        }
        Ok(comp.payload)
    }

    fn keychain_delete(&self, account: &str) -> PlatformResult<(), KeychainError> {
        let Some(f) = self.vtable.keychain_delete else {
            return Err(PlatformFailure::new(KeychainError::Unavailable));
        };
        let Some(acc) = try_cstr(account) else {
            return Err(PlatformFailure::new(KeychainError::Failed));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, acc.as_ptr()) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_keychain_err(comp.status, comp.system_error));
        }
        Ok(())
    }

    fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
        let Some(f) = self.vtable.keychain_list else {
            return Err(PlatformFailure::new(KeychainError::Unavailable));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_keychain_err(comp.status, comp.system_error));
        }
        serde_json::from_slice(&comp.payload)
            .map_err(|_| PlatformFailure::new(KeychainError::Failed))
    }

    fn biometric_capability(&self) -> Option<BiometricMethod> {
        let f = self.vtable.biometric_capability?;
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return None;
        }
        crate::runtime::parse_biometric_capability(std::str::from_utf8(&comp.payload).ok()?)
    }

    fn clipboard_write(&self, text: &str, concealed: bool) -> Option<String> {
        let f = self.vtable.clipboard_write?;
        let t = try_cstr(text)?;
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, t.as_ptr(), concealed) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK || comp.payload.is_empty() {
            return None;
        }
        String::from_utf8(comp.payload.to_vec()).ok()
    }

    fn clipboard_clear_if_token(
        &self,
        clipboard_token: &str,
    ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
        let Some(f) = self.vtable.clipboard_clear_if_token else {
            return (ClipboardClearResult::Failed, None);
        };
        let Some(tok) = try_cstr(clipboard_token) else {
            return (ClipboardClearResult::Failed, None);
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, tok.as_ptr()) };
        let comp = self.wait_op(rx);
        match std::str::from_utf8(&comp.payload).ok() {
            Some("cleared") => (ClipboardClearResult::Cleared, None),
            Some("ownerChanged") => (ClipboardClearResult::OwnerChanged, None),
            _ => (ClipboardClearResult::Failed, comp.system_error),
        }
    }

    fn clipboard_read_image(
        &self,
        max_edge_px: u32,
        max_bytes: u64,
    ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
        let Some(f) = self.vtable.clipboard_read_image else {
            return Err(PlatformFailure::new(ImageReadError::Unsupported));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, max_edge_px, max_bytes) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_image_err(comp.status, comp.system_error));
        }
        Ok(comp.payload)
    }

    fn capture_screen_image(
        &self,
        display_id: Option<u32>,
        exclude_self: bool,
        max_edge_px: u32,
        max_bytes: u64,
    ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
        let Some(f) = self.vtable.capture_screen_image else {
            return Err(PlatformFailure::new(ImageReadError::Unsupported));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe {
            f(
                self.vtable.user_data,
                op_id,
                display_id.is_some(),
                display_id.unwrap_or(0),
                exclude_self,
                max_edge_px,
                max_bytes,
            )
        };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_image_err(comp.status, comp.system_error));
        }
        Ok(comp.payload)
    }

    fn pick_photo_image(
        &self,
        max_edge_px: u32,
        max_bytes: u64,
    ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
        let Some(f) = self.vtable.pick_photo_image else {
            return Err(PlatformFailure::new(ImageReadError::Unsupported));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, max_edge_px, max_bytes) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_image_err(comp.status, comp.system_error));
        }
        Ok(comp.payload)
    }

    fn capture_camera_image(
        &self,
        max_edge_px: u32,
        max_bytes: u64,
    ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
        let Some(f) = self.vtable.capture_camera_image else {
            return Err(PlatformFailure::new(ImageReadError::Unsupported));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, max_edge_px, max_bytes) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_image_err(comp.status, comp.system_error));
        }
        Ok(comp.payload)
    }

    fn set_status_item(&self, item: Option<&StatusItem>) {
        let Some(f) = self.vtable.set_status_item else {
            return;
        };
        if let Some(item) = item {
            let wire = StatusItemWire {
                header: &item.header,
                primary_reference: &item.primary_reference,
                actions: item
                    .actions
                    .iter()
                    .map(|a| StatusActionWire {
                        id: &a.id,
                        title: &a.title,
                        enabled: a.enabled,
                        reference: &a.reference,
                        separator_before: a.separator_before,
                    })
                    .collect(),
            };
            let json_text = serde_json::to_string(&wire).unwrap_or_else(|_| "null".into());
            if let Some(json) = try_cstr(&json_text) {
                unsafe { f(self.vtable.user_data, json.as_ptr()) };
            }
        } else {
            unsafe { f(self.vtable.user_data, ptr::null()) };
        }
    }

    fn activate_window(&self) {
        if let Some(f) = self.vtable.activate_window {
            unsafe { f(self.vtable.user_data) };
        }
    }

    fn hide_window(&self) {
        if let Some(f) = self.vtable.hide_window {
            unsafe { f(self.vtable.user_data) };
        }
    }

    fn request_application_termination(&self) {
        if let Some(f) = self.vtable.request_application_termination {
            unsafe { f(self.vtable.user_data) };
        }
    }

    fn open_url(&self, url: &str) -> bool {
        if !keeva_core::is_safe_external_url(url) {
            return false;
        }
        let Some(f) = self.vtable.open_url else {
            return false;
        };
        let Some(u) = try_cstr(url) else {
            return false;
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, u.as_ptr()) };
        let comp = self.wait_op(rx);
        comp.status == OP_OK && comp.payload.first() == Some(&1)
    }

    fn open_web_auth(
        &self,
        auth_url: &str,
        callback_scheme: &str,
    ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
        let Some(f) = self.vtable.open_web_auth else {
            return Err(PlatformFailure::new(WebAuthError::Unsupported));
        };
        let (Some(u), Some(s)) = (try_cstr(auth_url), try_cstr(callback_scheme)) else {
            return Err(PlatformFailure::new(WebAuthError::Failed));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, u.as_ptr(), s.as_ptr()) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_web_auth_err(comp.status, comp.system_error));
        }
        let text = std::str::from_utf8(&comp.payload)
            .map_err(|_| PlatformFailure::new(WebAuthError::Failed))?
            .to_owned();
        Ok(Zeroizing::new(text))
    }

    fn install_package(
        &self,
        package_path: &str,
        kind: PackageKind,
    ) -> PlatformResult<InstallPackageOutcome, InstallPackageError> {
        let Some(f) = self.vtable.install_package else {
            return Err(PlatformFailure::new(InstallPackageError::Unsupported));
        };
        let (Some(path), Some(kind_c)) = (try_cstr(package_path), try_cstr(kind.wire_name()))
        else {
            return Err(PlatformFailure::new(InstallPackageError::Failed));
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, path.as_ptr(), kind_c.as_ptr()) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return Err(Self::map_install_package_err(
                comp.status,
                comp.system_error,
            ));
        }
        crate::runtime::update::parse_install_package_outcome(&comp.payload)
            .map_err(|err| PlatformFailure::with_system_error(err, comp.system_error))
    }

    fn set_global_hotkey(
        &self,
        hotkey: Option<&GlobalHotkey>,
    ) -> PlatformResult<(), InputInjectionError> {
        let Some(f) = self.vtable.set_global_hotkey else {
            return Err(PlatformFailure::new(InputInjectionError::Unsupported));
        };
        let encoded = match hotkey {
            Some(hk) => {
                let json = serde_json::json!({
                    "modifiers": hk.modifiers,
                    "key": hk.key.wire_name(),
                });
                Some(
                    try_cstr(&json.to_string())
                        .ok_or_else(|| PlatformFailure::new(InputInjectionError::Failed))?,
                )
            }
            None => None,
        };
        let ptr = encoded.as_ref().map_or(ptr::null(), |s| s.as_ptr());
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id, ptr) };
        let comp = self.wait_op(rx);
        if comp.status == OP_OK {
            Ok(())
        } else {
            Err(Self::map_input_injection_err(
                comp.status,
                comp.system_error,
            ))
        }
    }

    fn input_injection_capability(&self) -> InputInjectionCapability {
        let Some(f) = self.vtable.input_injection_capability else {
            return InputInjectionCapability::Unsupported;
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id) };
        let comp = self.wait_op(rx);
        if comp.status != OP_OK {
            return InputInjectionCapability::Unsupported;
        }
        std::str::from_utf8(&comp.payload)
            .ok()
            .and_then(|s| InputInjectionCapability::from_wire_name(s.trim()))
            .unwrap_or(InputInjectionCapability::Unsupported)
    }

    fn perform_input_sequence(
        &self,
        window_handle: &str,
        steps: &[InputStep],
    ) -> PlatformResult<(), InputInjectionError> {
        let Some(f) = self.vtable.perform_input_sequence else {
            return Err(PlatformFailure::new(InputInjectionError::Unsupported));
        };
        let Some(handle_c) = try_cstr(window_handle) else {
            return Err(PlatformFailure::new(InputInjectionError::Failed));
        };
        let wire_steps: Vec<serde_json::Value> = steps
            .iter()
            .map(|step| match step {
                InputStep::Text(t) => serde_json::json!({ "text": t.as_str() }),
                InputStep::Key(k) => serde_json::json!({ "key": k.wire_name() }),
                InputStep::ModifiedKey { modifiers, key } => {
                    serde_json::json!({ "key": key.wire_name(), "modifiers": *modifiers })
                }
                InputStep::ModifiedChar { modifiers, ch } => {
                    let mut buf = [0u8; 4];
                    let s = ch.encode_utf8(&mut buf);
                    serde_json::json!({ "char": s, "modifiers": *modifiers })
                }
                InputStep::DelayMs(ms) => serde_json::json!({ "delayMs": *ms }),
            })
            .collect();
        let json_buf = Zeroizing::new(
            serde_json::to_string(&wire_steps)
                .map_err(|_| PlatformFailure::new(InputInjectionError::Failed))?,
        );
        let steps_c = ZeroizingCString::new(json_buf.as_str())
            .ok_or_else(|| PlatformFailure::new(InputInjectionError::Failed))?;
        drop(json_buf);
        let (op_id, rx) = self.ops.allocate();
        unsafe {
            f(
                self.vtable.user_data,
                op_id,
                handle_c.as_ptr(),
                steps_c.as_ptr(),
            )
        };
        drop(steps_c);
        let comp = self.wait_op(rx);
        if comp.status == OP_OK {
            Ok(())
        } else {
            Err(Self::map_input_injection_err(
                comp.status,
                comp.system_error,
            ))
        }
    }

    fn open_input_injection_settings(&self) -> bool {
        let Some(f) = self.vtable.open_input_injection_settings else {
            return false;
        };
        let (op_id, rx) = self.ops.allocate();
        unsafe { f(self.vtable.user_data, op_id) };
        let comp = self.wait_op(rx);
        comp.status == OP_OK && comp.payload.first().copied() == Some(1)
    }

    fn reveal_in_file_manager(&self, reference: &str) {
        if let (Some(f), Some(r)) = (self.vtable.reveal_in_file_manager, try_cstr(reference)) {
            unsafe { f(self.vtable.user_data, r.as_ptr()) };
        }
    }
}

impl CloseHostCallbacks for CPlatformAdapter {
    fn prompt_window_close(&self, request_id: &str, window_id: &str, scope: CloseScope) {
        if let (Some(f), Some(r), Some(w)) = (
            self.vtable.prompt_window_close,
            try_cstr(request_id),
            try_cstr(window_id),
        ) {
            let code = match scope {
                CloseScope::Window => 0,
                CloseScope::Process => 1,
            };
            unsafe { f(self.vtable.user_data, r.as_ptr(), w.as_ptr(), code) };
        }
    }

    fn complete_termination(&self) {
        if let Some(f) = self.vtable.complete_termination {
            unsafe { f(self.vtable.user_data) };
        }
    }
}

static GLOBAL_OPS: OnceLock<Arc<OpTable>> = OnceLock::new();

fn global_ops() -> Arc<OpTable> {
    Arc::clone(GLOBAL_OPS.get_or_init(|| Arc::new(OpTable::default())))
}

unsafe fn read_cstr_strict(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .ok()
        .map(str::to_owned)
}

unsafe fn read_cstr(ptr: *const c_char) -> String {
    unsafe { read_cstr_strict(ptr) }.unwrap_or_default()
}

/// # Safety
///
/// `vtable`, when non-null, must point to a valid `KeevaPlatformVTable` whose
/// function pointers and `user_data` remain valid for the process lifetime.
/// `support_dir` and `locale`, when non-null, must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_init(
    vtable: *const KeevaPlatformVTable,
    support_dir: *const c_char,
    locale: *const c_char,
) -> bool {
    if vtable.is_null() {
        return false;
    }
    let table = unsafe { *vtable };
    if table.abi_version != KEEVA_HOST_ABI_VERSION {
        return false;
    }
    let Some(support) = (unsafe { read_cstr_strict(support_dir) }) else {
        return false;
    };
    if support.is_empty() {
        return false;
    }
    let loc = unsafe { read_cstr(locale) };
    let ops = global_ops();
    let adapter = Arc::new(CPlatformAdapter::new(table, ops));
    let _ = HostRuntime::init(adapter.clone(), adapter, support, loc);
    true
}

#[unsafe(no_mangle)]
pub extern "C" fn keeva_host_shutdown() {
    global_ops().cancel_all();
    if let Some(rt) = HostRuntime::global() {
        rt.shutdown();
    }
}

/// # Safety
///
/// `locale`, when non-null, must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_set_locale(locale: *const c_char) {
    let loc = unsafe { read_cstr(locale) };
    if let Some(rt) = HostRuntime::global() {
        rt.set_locale(loc);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn keeva_host_report_system_event(event_code: u32) {
    let event = match event_code {
        0 => SystemEvent::ScreenLocked,
        1 => SystemEvent::WillSleep,
        2 => SystemEvent::DidWake,
        3 => SystemEvent::AppActivated,
        4 => SystemEvent::AppDeactivated,
        5 => SystemEvent::BiometricEnvironmentChanged,
        _ => return,
    };
    if let Some(rt) = HostRuntime::global() {
        rt.report_system_event(event);
    }
}

/// # Safety
///
/// `reference`, when non-null, must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_execute_status_action(reference: *const c_char) {
    let r = unsafe { read_cstr(reference) };
    if let Some(rt) = HostRuntime::global() {
        rt.execute_status_action(&r);
    }
}

/// # Safety
///
/// `handle`, when non-null, must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_file_dropped(handle: *const c_char) {
    let h = unsafe { read_cstr(handle) };
    if let Some(rt) = HostRuntime::global() {
        rt.file_dropped(h);
    }
}

/// # Safety
///
/// `window_id`, when non-null, must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_detach_ui(window_id: *const c_char) {
    let w = unsafe { read_cstr(window_id) };
    if !w.is_empty()
        && let Some(rt) = HostRuntime::global()
    {
        rt.detach_ui(&w);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn keeva_host_begin_close_coordination(kind: u32) {
    let kind = match kind {
        0 => CloseCoordinationKind::Window,
        1 => CloseCoordinationKind::Termination,
        _ => return,
    };
    if let Some(rt) = HostRuntime::global() {
        rt.begin_close_coordination(kind);
    }
}

/// # Safety
///
/// `request_id`, when non-null, must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_report_window_close_result(
    request_id: *const c_char,
    approved: bool,
) {
    let req = unsafe { read_cstr(request_id) };
    if let Some(rt) = HostRuntime::global() {
        rt.report_window_close_result(&req, approved);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn keeva_host_wake_now() {
    if let Some(rt) = HostRuntime::global() {
        rt.wake_now();
    }
}

/// # Safety
///
/// `target_json` must be either null or a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_trigger_global_hotkey(target_json: *const c_char) {
    let raw = unsafe { read_cstr(target_json) };
    if let Some(rt) = HostRuntime::global() {
        rt.trigger_autotype_from_host(&raw);
    }
}

/// # Safety
///
/// All non-null output pointers must be valid for writes of one value.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_load_window_bounds(
    x: *mut i32,
    y: *mut i32,
    width: *mut i32,
    height: *mut i32,
    maximized: *mut bool,
) -> bool {
    if x.is_null() || y.is_null() || width.is_null() || height.is_null() || maximized.is_null() {
        return false;
    }
    let Some(rt) = HostRuntime::global() else {
        return false;
    };
    let Some(bounds) = rt.load_window_bounds() else {
        return false;
    };
    unsafe {
        *x = bounds.x;
        *y = bounds.y;
        *width = bounds.width;
        *height = bounds.height;
        *maximized = bounds.maximized;
    }
    true
}

#[unsafe(no_mangle)]
pub extern "C" fn keeva_host_save_window_bounds(
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    maximized: bool,
) {
    if let Some(rt) = HostRuntime::global() {
        rt.save_window_bounds(crate::runtime::window_bounds::WindowBounds {
            x,
            y,
            width,
            height,
            maximized,
        });
    }
}

/// # Safety
///
/// When `payload_len > 0`, `payload` must be valid for reads of `payload_len` bytes.
/// `sys_domain`, when non-null, must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn keeva_host_complete_op(
    op_id: u64,
    status: u32,
    payload: *const u8,
    payload_len: usize,
    sys_domain: *const c_char,
    sys_code: i32,
) {
    let bytes = if payload.is_null() || payload_len == 0 {
        Zeroizing::new(Vec::new())
    } else {
        let slice = unsafe { std::slice::from_raw_parts(payload, payload_len) };
        Zeroizing::new(slice.to_vec())
    };
    let system_error = if sys_domain.is_null() {
        None
    } else {
        let dom = unsafe { read_cstr(sys_domain) };
        SystemErrorDetail::from_whitelisted(&dom, sys_code)
    };
    global_ops().complete(
        op_id,
        OpCompletion {
            status,
            payload: bytes,
            system_error,
        },
    );
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::thread;

    #[test]
    fn c_platform_adapter_completes_async_ops_propagates_errors_and_cancels_on_shutdown() {
        let ops = Arc::new(OpTable::default());
        let ops_c = Arc::clone(&ops);
        let ops_ptr = Box::into_raw(Box::new(ops_c)).cast::<c_void>();

        unsafe extern "C" fn mock_read(
            user_data: *mut c_void,
            op_id: u64,
            _ref_ptr: *const c_char,
            _max_bytes: u64,
        ) {
            let ops = unsafe { &*user_data.cast::<Arc<OpTable>>() }.clone();
            thread::spawn(move || {
                let meta = br#"{"identity":{"scope":"s","value":"v"},"writable":true}"#;
                let mut payload = Vec::new();
                payload.extend_from_slice(&(meta.len() as u32).to_le_bytes());
                payload.extend_from_slice(meta);
                payload.extend_from_slice(b"hello");
                ops.complete(
                    op_id,
                    OpCompletion {
                        status: OP_OK,
                        payload: Zeroizing::new(payload),
                        system_error: None,
                    },
                );
            });
        }

        unsafe extern "C" fn mock_keychain_get(
            user_data: *mut c_void,
            op_id: u64,
            _acc: *const c_char,
            _interaction_mode: u32,
            _prompt: *const c_char,
        ) {
            let ops = unsafe { &*user_data.cast::<Arc<OpTable>>() }.clone();
            ops.complete(
                op_id,
                OpCompletion {
                    status: OP_ERR_NOT_FOUND,
                    payload: Zeroizing::new(Vec::new()),
                    system_error: SystemErrorDetail::from_whitelisted("OsStatus", -25300),
                },
            );
        }

        let vtable = KeevaPlatformVTable {
            abi_version: KEEVA_HOST_ABI_VERSION,
            user_data: ops_ptr,
            pick_open_file: None,
            pick_save_file: None,
            application_support_directory: None,
            create_reference: None,
            read_file: Some(mock_read),
            atomic_replace: None,
            write_new_file: None,
            keychain_put: None,
            keychain_get: Some(mock_keychain_get),
            keychain_delete: None,
            keychain_list: None,
            biometric_capability: None,
            clipboard_write: None,
            clipboard_clear_if_token: None,
            clipboard_read_image: None,
            capture_screen_image: None,
            pick_photo_image: None,
            capture_camera_image: None,
            open_url: None,
            open_web_auth: None,
            install_package: None,
            set_global_hotkey: None,
            input_injection_capability: None,
            perform_input_sequence: None,
            open_input_injection_settings: None,
            release_reference: None,
            discard_handle: None,
            discard_save_grant: None,
            reveal_in_file_manager: None,
            set_status_item: None,
            activate_window: None,
            hide_window: None,
            request_application_termination: None,
            prompt_window_close: None,
            complete_termination: None,
        };
        let adapter = CPlatformAdapter::new(vtable, Arc::clone(&ops));
        let read = adapter.read_file("ref-1", 1024).unwrap();
        assert_eq!(read.bytes.as_slice(), b"hello");
        assert_eq!(read.writable, Some(true));

        let err = adapter
            .keychain_get("acc", KeychainInteraction::Silent, None)
            .unwrap_err();
        assert_eq!(err.error, KeychainError::NotFound);
        assert_eq!(
            err.system_error,
            SystemErrorDetail::from_whitelisted("os_status", -25300)
        );

        let (pending_id, rx) = ops.allocate();
        ops.cancel_all();
        let cancelled = rx.recv().unwrap();
        assert_eq!(cancelled.status, OP_ERR_CANCELLED);
        let _ = pending_id;

        // Embedded NUL bytes are rejected instead of truncated.
        assert!(try_cstr("ok").is_some());
        assert!(try_cstr("bad\0tail").is_none());
        assert_eq!(
            adapter.read_file("ref\0evil", 1024).unwrap_err().error,
            FileError::InvalidReference
        );
        assert_eq!(
            adapter
                .keychain_get("acc\0evil", KeychainInteraction::Silent, None)
                .unwrap_err()
                .error,
            KeychainError::Failed
        );
        assert!(!adapter.open_url("javascript:alert(1)"));
        assert!(!adapter.open_url("file:///etc/passwd"));
        assert!(!adapter.open_url("data:text/html,hi"));

        unsafe { drop(Box::from_raw(ops_ptr.cast::<Arc<OpTable>>())) };
    }

    #[test]
    fn c_abi_rejects_invalid_inputs_without_leaking_pending_ops() {
        let ops = Arc::new(OpTable::default());
        let ops_c = Arc::clone(&ops);
        let ops_ptr = Box::into_raw(Box::new(ops_c)).cast::<c_void>();

        unsafe extern "C" fn panic_pick_save(
            _user_data: *mut c_void,
            _op_id: u64,
            _name: *const c_char,
            _exts: *const c_char,
            _initial_dir: *const c_char,
        ) {
            panic!("callback must not run when suggested_name contains NUL");
        }

        unsafe extern "C" fn overflow_read(
            user_data: *mut c_void,
            op_id: u64,
            _ref_ptr: *const c_char,
            _max_bytes: u64,
        ) {
            let ops = unsafe { &*user_data.cast::<Arc<OpTable>>() }.clone();
            let mut payload = Vec::new();
            payload.extend_from_slice(&u32::MAX.to_le_bytes());
            ops.complete(
                op_id,
                OpCompletion {
                    status: OP_OK,
                    payload: Zeroizing::new(payload),
                    system_error: None,
                },
            );
        }

        unsafe extern "C" fn mock_web_auth(
            user_data: *mut c_void,
            op_id: u64,
            _auth_url: *const c_char,
            _scheme: *const c_char,
        ) {
            let ops = unsafe { &*user_data.cast::<Arc<OpTable>>() }.clone();
            ops.complete(
                op_id,
                OpCompletion {
                    status: OP_OK,
                    payload: Zeroizing::new(b"keeva://callback?code=synthetic".to_vec()),
                    system_error: None,
                },
            );
        }

        let vtable = KeevaPlatformVTable {
            abi_version: KEEVA_HOST_ABI_VERSION,
            user_data: ops_ptr,
            pick_open_file: None,
            pick_save_file: Some(panic_pick_save),
            application_support_directory: None,
            create_reference: None,
            read_file: Some(overflow_read),
            atomic_replace: None,
            write_new_file: None,
            keychain_put: None,
            keychain_get: None,
            keychain_delete: None,
            keychain_list: None,
            biometric_capability: None,
            clipboard_write: None,
            clipboard_clear_if_token: None,
            clipboard_read_image: None,
            capture_screen_image: None,
            pick_photo_image: None,
            capture_camera_image: None,
            open_url: None,
            open_web_auth: Some(mock_web_auth),
            install_package: None,
            set_global_hotkey: None,
            input_injection_capability: None,
            perform_input_sequence: None,
            open_input_injection_settings: None,
            release_reference: None,
            discard_handle: None,
            discard_save_grant: None,
            reveal_in_file_manager: None,
            set_status_item: None,
            activate_window: None,
            hide_window: None,
            request_application_termination: None,
            prompt_window_close: None,
            complete_termination: None,
        };
        let adapter = CPlatformAdapter::new(vtable, Arc::clone(&ops));

        // Embedded NUL in suggested_name must fail before allocating an OpTable entry.
        assert_eq!(
            adapter
                .pick_save_file("bad\0name", &[], None)
                .unwrap_err()
                .error,
            FileError::InvalidReference
        );
        assert!(ops.pending.lock().unwrap().is_empty());

        // Overflowing meta_len must return Unexpected instead of panicking or wrapping.
        assert_eq!(
            adapter.read_file("ref-overflow", 1024).unwrap_err().error,
            FileError::Unexpected
        );
        assert!(ops.pending.lock().unwrap().is_empty());

        // open_web_auth returns valid UTF-8 callback URL wrapped in Zeroizing.
        assert_eq!(
            adapter
                .open_web_auth("https://example.invalid/auth", "keeva")
                .unwrap()
                .as_str(),
            "keeva://callback?code=synthetic"
        );

        // keeva_host_init rejects null vtable, mismatched ABI, null/empty/invalid-UTF-8 support_dir.
        assert!(!unsafe { keeva_host_init(ptr::null(), c"/tmp".as_ptr(), c"en".as_ptr()) });
        let mut bad_abi = vtable;
        bad_abi.abi_version = KEEVA_HOST_ABI_VERSION + 1;
        assert!(!unsafe { keeva_host_init(&bad_abi, c"/tmp".as_ptr(), c"en".as_ptr()) });
        assert!(!unsafe { keeva_host_init(&vtable, ptr::null(), c"en".as_ptr()) });
        assert!(!unsafe { keeva_host_init(&vtable, c"".as_ptr(), c"en".as_ptr()) });
        let invalid_utf8: [u8; 2] = [0xFF, 0x00];
        assert!(!unsafe {
            keeva_host_init(
                &vtable,
                invalid_utf8.as_ptr().cast::<c_char>(),
                c"en".as_ptr(),
            )
        });

        unsafe { drop(Box::from_raw(ops_ptr.cast::<Arc<OpTable>>())) };
    }
}
