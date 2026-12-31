//! Windows Named Pipe helpers, SID/Authenticode peer verification, and Native Messaging helper.

use std::ffi::{c_int, c_void};
use std::io;
use std::mem;
use std::os::windows::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::ptr;
use std::time::{Duration, Instant};

use keeva_platform::FileError;
use sha2::{Digest, Sha256};

use crate::framing::{encode_frame, read_frame, write_frame};
use crate::protocol::{
    BridgeOutcome, DEFAULT_ENDPOINT, HostStatusReason, LAUNCH_POLL_INTERVAL_MS,
    LAUNCH_WAIT_COLD_MS, LAUNCH_WAIT_RUNNING_MS, SEND_TIMEOUT_MS, encode_host_status_frame,
    run_bridge, validate_endpoint,
};

type Handle = *mut c_void;
type Bool = i32;
type Dword = u32;
type Long = i32;

const INVALID_HANDLE_VALUE: Handle = (-1isize) as Handle;
const FALSE: Bool = 0;
const TRUE: Bool = 1;
const GENERIC_READ: Dword = 0x8000_0000;
const GENERIC_WRITE: Dword = 0x4000_0000;
const OPEN_EXISTING: Dword = 3;
const ERROR_PIPE_BUSY: Dword = 231;
const ERROR_IO_PENDING: Dword = 997;
const ERROR_INSUFFICIENT_BUFFER: Dword = 122;
const FILE_FLAG_OVERLAPPED: Dword = 0x4000_0000;
const WAIT_OBJECT_0: Dword = 0;
const TOKEN_QUERY: Dword = 0x0008;
const TOKEN_USER_CLASS: Dword = 1;
const PROCESS_QUERY_LIMITED_INFORMATION: Dword = 0x1000;
const CERT_QUERY_OBJECT_FILE: Dword = 1;
const CERT_QUERY_CONTENT_FLAG_PKCS7_SIGNED_EMBED: Dword = 1024;
const CERT_QUERY_FORMAT_FLAG_BINARY: Dword = 2;
const CMSG_SIGNER_INFO_PARAM: Dword = 6;
const CERT_FIND_SUBJECT_CERT: Dword = 0x000B_0000;
const X509_ASN_ENCODING: Dword = 1;
const PKCS_7_ASN_ENCODING: Dword = 0x0001_0000;
const CERT_SHA1_HASH_PROP_ID: Dword = 3;
const WTD_UI_NONE: Dword = 2;
const WTD_REVOKE_NONE: Dword = 0;
const WTD_CHOICE_FILE: Dword = 1;
const WTD_STATEACTION_VERIFY: Dword = 1;
const WTD_STATEACTION_CLOSE: Dword = 2;
const APP_BINARY_NAME: &str = "Keeva.exe";

#[repr(C)]
struct Overlapped {
    internal: usize,
    internal_high: usize,
    offset: Dword,
    offset_high: Dword,
    h_event: Handle,
}

#[repr(C)]
struct SidAndAttributes {
    sid: *mut c_void,
    attributes: Dword,
}

#[repr(C)]
struct TokenUser {
    user: SidAndAttributes,
}

#[repr(C)]
struct Guid {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [u8; 8],
}

#[repr(C)]
struct WintrustFileInfo {
    cb_struct: Dword,
    pcwsz_file_path: *const u16,
    h_file: Handle,
    pg_known_subject: *mut Guid,
}

#[repr(C)]
struct WintrustData {
    cb_struct: Dword,
    p_policy_callback_data: *mut c_void,
    p_sip_client_data: *mut c_void,
    dw_ui_choice: Dword,
    fdw_revocation_checks: Dword,
    dw_union_choice: Dword,
    p_file: *mut WintrustFileInfo,
    dw_state_action: Dword,
    h_wvt_state_data: Handle,
    pwsz_url_reference: *mut u16,
    dw_prov_flags: Dword,
    dw_ui_context: Dword,
    p_signature_settings: *mut c_void,
}

const WINTRUST_ACTION_GENERIC_VERIFY_V2: Guid = Guid {
    data1: 0x00AA_C56B,
    data2: 0xCD44,
    data3: 0x11D0,
    data4: [0x8C, 0xC2, 0x00, 0xC0, 0x4F, 0xC2, 0x95, 0xEE],
};

#[link(name = "kernel32")]
unsafe extern "system" {
    fn CloseHandle(h: Handle) -> Bool;
    fn LocalFree(mem: *mut c_void) -> *mut c_void;
    fn GetCurrentProcess() -> Handle;
    fn CreateEventW(sa: *mut c_void, manual: Bool, initial: Bool, name: *const u16) -> Handle;
    fn CreateFileW(
        name: *const u16,
        access: Dword,
        share: Dword,
        sa: *mut c_void,
        disp: Dword,
        flags: Dword,
        tmpl: Handle,
    ) -> Handle;
    fn WaitNamedPipeW(name: *const u16, timeout_ms: Dword) -> Bool;
    fn GetLastError() -> Dword;
    fn ReadFile(h: Handle, buf: *mut u8, len: Dword, read: *mut Dword, ov: *mut Overlapped)
    -> Bool;
    fn WriteFile(
        h: Handle,
        buf: *const u8,
        len: Dword,
        written: *mut Dword,
        ov: *mut Overlapped,
    ) -> Bool;
    fn GetOverlappedResult(
        h: Handle,
        ov: *mut Overlapped,
        transferred: *mut Dword,
        wait: Bool,
    ) -> Bool;
    fn WaitForSingleObject(h: Handle, ms: Dword) -> Dword;
    fn CancelIoEx(h: Handle, ov: *mut Overlapped) -> Bool;
    fn OpenProcess(access: Dword, inherit: Bool, pid: Dword) -> Handle;
    fn GetNamedPipeServerProcessId(pipe: Handle, pid: *mut Dword) -> Bool;
    fn QueryFullProcessImageNameW(
        proc_h: Handle,
        flags: Dword,
        buf: *mut u16,
        size: *mut Dword,
    ) -> Bool;
}

#[link(name = "advapi32")]
unsafe extern "system" {
    fn ConvertSidToStringSidW(sid: *mut c_void, out: *mut *mut u16) -> Bool;
    fn OpenProcessToken(proc_h: Handle, access: Dword, token: *mut Handle) -> Bool;
    fn GetTokenInformation(
        token: Handle,
        class: Dword,
        info: *mut c_void,
        len: Dword,
        ret_len: *mut Dword,
    ) -> Bool;
    fn IsValidSid(sid: *mut c_void) -> Bool;
    fn GetLengthSid(sid: *mut c_void) -> Dword;
    fn EqualSid(sid1: *mut c_void, sid2: *mut c_void) -> Bool;
}

#[link(name = "crypt32")]
unsafe extern "system" {
    fn CryptQueryObject(
        obj_type: Dword,
        obj: *const c_void,
        content_flags: Dword,
        format_flags: Dword,
        flags: Dword,
        enc: *mut Dword,
        ctype: *mut Dword,
        ftype: *mut Dword,
        store: *mut *mut c_void,
        msg: *mut *mut c_void,
        ctx: *mut *const c_void,
    ) -> Bool;
    fn CryptMsgGetParam(
        msg: *mut c_void,
        param: Dword,
        idx: Dword,
        data: *mut c_void,
        size: *mut Dword,
    ) -> Bool;
    fn CryptMsgClose(msg: *mut c_void) -> Bool;
    fn CertCloseStore(store: *mut c_void, flags: Dword) -> Bool;
    fn CertFreeCertificateContext(ctx: *const c_void) -> Bool;
    fn CertGetCertificateContextProperty(
        ctx: *const c_void,
        prop: Dword,
        data: *mut c_void,
        size: *mut Dword,
    ) -> Bool;
    fn CertFindCertificateInStore(
        store: *mut c_void,
        enc: Dword,
        flags: Dword,
        find_type: Dword,
        find_para: *const c_void,
        prev: *const c_void,
    ) -> *const c_void;
}

#[link(name = "wintrust")]
unsafe extern "system" {
    fn WinVerifyTrust(hwnd: Handle, action: *mut Guid, data: *mut WintrustData) -> Long;
}

#[link(name = "user32")]
unsafe extern "system" {
    fn AllowSetForegroundWindow(process_id: Dword) -> Bool;
}

pub fn wide_null(s: &str) -> Vec<u16> {
    std::ffi::OsStr::new(s)
        .encode_wide()
        .chain(Some(0))
        .collect()
}

pub fn process_user_sid(proc_h: Handle) -> Result<Vec<u8>, FileError> {
    let mut tok: Handle = ptr::null_mut();
    if unsafe { OpenProcessToken(proc_h, TOKEN_QUERY, &mut tok) } == FALSE || tok.is_null() {
        return Err(FileError::PermissionDenied);
    }
    let mut needed: Dword = 0;
    unsafe { GetTokenInformation(tok, TOKEN_USER_CLASS, ptr::null_mut(), 0, &mut needed) };
    if needed == 0 {
        unsafe { CloseHandle(tok) };
        return Err(FileError::PermissionDenied);
    }
    let mut info = vec![0u8; needed as usize];
    let ok = unsafe {
        GetTokenInformation(
            tok,
            TOKEN_USER_CLASS,
            info.as_mut_ptr().cast::<c_void>(),
            needed,
            &mut needed,
        )
    };
    unsafe { CloseHandle(tok) };
    if ok == FALSE || info.len() < mem::size_of::<TokenUser>() {
        return Err(FileError::PermissionDenied);
    }
    let user = unsafe { ptr::read_unaligned(info.as_ptr().cast::<TokenUser>()) };
    if user.user.sid.is_null() || unsafe { IsValidSid(user.user.sid) } == FALSE {
        return Err(FileError::PermissionDenied);
    }
    let sid_len = unsafe { GetLengthSid(user.user.sid) } as usize;
    let mut out = vec![0u8; sid_len];
    unsafe { ptr::copy_nonoverlapping(user.user.sid.cast::<u8>(), out.as_mut_ptr(), sid_len) };
    Ok(out)
}

pub fn current_user_sid_string() -> Result<String, FileError> {
    let mut sid = process_user_sid(unsafe { GetCurrentProcess() })?;
    let mut wide_ptr: *mut u16 = ptr::null_mut();
    if unsafe { ConvertSidToStringSidW(sid.as_mut_ptr().cast::<c_void>(), &mut wide_ptr) } == FALSE
        || wide_ptr.is_null()
    {
        return Err(FileError::PermissionDenied);
    }
    let mut len = 0usize;
    while unsafe { *wide_ptr.add(len) } != 0 {
        len += 1;
    }
    let slice = unsafe { std::slice::from_raw_parts(wide_ptr, len) };
    let text = String::from_utf16_lossy(slice);
    unsafe { LocalFree(wide_ptr.cast::<c_void>()) };
    Ok(text)
}

pub fn resolve_pipe_name(endpoint: &str) -> Result<String, FileError> {
    validate_endpoint(endpoint)?;
    let sid = current_user_sid_string()?;
    let mut hasher = Sha256::new();
    hasher.update(sid.as_bytes());
    hasher.update(b":");
    hasher.update(endpoint.as_bytes());
    let digest = hasher.finalize();
    let mut hex = String::with_capacity(32);
    for b in &digest[..16] {
        use std::fmt::Write;
        let _ = write!(&mut hex, "{b:02x}");
    }
    Ok(format!(r"\\.\pipe\Keeva.{hex}"))
}

pub fn query_process_path(proc_h: Handle) -> Option<PathBuf> {
    let mut buf = vec![0u16; 260];
    loop {
        let mut size = buf.len() as Dword;
        if unsafe { QueryFullProcessImageNameW(proc_h, 0, buf.as_mut_ptr(), &mut size) } != FALSE {
            buf.truncate(size as usize);
            return Some(PathBuf::from(String::from_utf16_lossy(&buf)));
        }
        if unsafe { GetLastError() } != ERROR_INSUFFICIENT_BUFFER || buf.len() >= 32_768 {
            return None;
        }
        buf.resize(buf.len() * 2, 0);
    }
}

pub fn verify_authenticode(path: &Path) -> bool {
    let path_w = wide_null(&path.to_string_lossy());
    let mut fi = WintrustFileInfo {
        cb_struct: mem::size_of::<WintrustFileInfo>() as Dword,
        pcwsz_file_path: path_w.as_ptr(),
        h_file: ptr::null_mut(),
        pg_known_subject: ptr::null_mut(),
    };
    let mut data = WintrustData {
        cb_struct: mem::size_of::<WintrustData>() as Dword,
        p_policy_callback_data: ptr::null_mut(),
        p_sip_client_data: ptr::null_mut(),
        dw_ui_choice: WTD_UI_NONE,
        fdw_revocation_checks: WTD_REVOKE_NONE,
        dw_union_choice: WTD_CHOICE_FILE,
        p_file: &mut fi,
        dw_state_action: WTD_STATEACTION_VERIFY,
        h_wvt_state_data: ptr::null_mut(),
        pwsz_url_reference: ptr::null_mut(),
        dw_prov_flags: 0,
        dw_ui_context: 0,
        p_signature_settings: ptr::null_mut(),
    };
    let mut action = WINTRUST_ACTION_GENERIC_VERIFY_V2;
    let status = unsafe { WinVerifyTrust(ptr::null_mut(), &mut action, &mut data) };
    data.dw_state_action = WTD_STATEACTION_CLOSE;
    unsafe { WinVerifyTrust(ptr::null_mut(), &mut action, &mut data) };
    status == 0
}

pub fn embedded_leaf_sha1(path: &Path) -> Option<[u8; 20]> {
    #[repr(C)]
    struct Blob {
        cb_data: Dword,
        pb_data: *mut u8,
    }
    #[repr(C)]
    struct CryptAlgorithmIdentifier {
        psz_obj_id: *const u8,
        parameters: Blob,
    }
    #[repr(C)]
    struct SignerPrefix {
        dw_version: Dword,
        issuer: Blob,
        serial_number: Blob,
    }
    #[repr(C)]
    struct CertInfoLookup {
        dw_version: Dword,
        serial_number: Blob,
        sig_alg: CryptAlgorithmIdentifier,
        issuer: Blob,
        _pad: [u8; 256],
    }
    #[cfg(target_pointer_width = "64")]
    const _: () = {
        assert!(mem::size_of::<CryptAlgorithmIdentifier>() == 24);
        assert!(mem::offset_of!(CertInfoLookup, serial_number) == 8);
        assert!(mem::offset_of!(CertInfoLookup, sig_alg) == 24);
        assert!(mem::offset_of!(CertInfoLookup, issuer) == 48);
    };
    #[cfg(target_pointer_width = "32")]
    const _: () = {
        assert!(mem::size_of::<CryptAlgorithmIdentifier>() == 12);
        assert!(mem::offset_of!(CertInfoLookup, serial_number) == 4);
        assert!(mem::offset_of!(CertInfoLookup, sig_alg) == 12);
        assert!(mem::offset_of!(CertInfoLookup, issuer) == 24);
    };

    let path_w = wide_null(&path.to_string_lossy());
    let (mut enc, mut ctype, mut ftype) = (0, 0, 0);
    let mut store: *mut c_void = ptr::null_mut();
    let mut msg: *mut c_void = ptr::null_mut();
    if unsafe {
        CryptQueryObject(
            CERT_QUERY_OBJECT_FILE,
            path_w.as_ptr().cast::<c_void>(),
            CERT_QUERY_CONTENT_FLAG_PKCS7_SIGNED_EMBED,
            CERT_QUERY_FORMAT_FLAG_BINARY,
            0,
            &mut enc,
            &mut ctype,
            &mut ftype,
            &mut store,
            &mut msg,
            ptr::null_mut(),
        )
    } == FALSE
        || store.is_null()
        || msg.is_null()
    {
        if !store.is_null() {
            unsafe { CertCloseStore(store, 0) };
        }
        if !msg.is_null() {
            unsafe { CryptMsgClose(msg) };
        }
        return None;
    }

    let result = (|| {
        let mut sz: Dword = 0;
        if unsafe { CryptMsgGetParam(msg, CMSG_SIGNER_INFO_PARAM, 0, ptr::null_mut(), &mut sz) }
            == FALSE
            || sz < mem::size_of::<SignerPrefix>() as Dword
        {
            return None;
        }
        let mut buf = vec![0u8; sz as usize];
        if unsafe {
            CryptMsgGetParam(
                msg,
                CMSG_SIGNER_INFO_PARAM,
                0,
                buf.as_mut_ptr().cast::<c_void>(),
                &mut sz,
            )
        } == FALSE
        {
            return None;
        }
        let signer = unsafe { ptr::read_unaligned(buf.as_ptr().cast::<SignerPrefix>()) };
        let mut lookup: CertInfoLookup = unsafe { mem::zeroed() };
        lookup.issuer = Blob {
            cb_data: signer.issuer.cb_data,
            pb_data: signer.issuer.pb_data,
        };
        lookup.serial_number = Blob {
            cb_data: signer.serial_number.cb_data,
            pb_data: signer.serial_number.pb_data,
        };
        let cert = unsafe {
            CertFindCertificateInStore(
                store,
                X509_ASN_ENCODING | PKCS_7_ASN_ENCODING,
                0,
                CERT_FIND_SUBJECT_CERT,
                (&lookup as *const CertInfoLookup).cast::<c_void>(),
                ptr::null(),
            )
        };
        if cert.is_null() {
            return None;
        }
        let mut sha1 = [0u8; 20];
        let mut sha1_sz = sha1.len() as Dword;
        let ok = unsafe {
            CertGetCertificateContextProperty(
                cert,
                CERT_SHA1_HASH_PROP_ID,
                sha1.as_mut_ptr().cast::<c_void>(),
                &mut sha1_sz,
            )
        } != FALSE
            && sha1_sz == 20;
        unsafe { CertFreeCertificateContext(cert) };
        ok.then_some(sha1)
    })();

    unsafe {
        CryptMsgClose(msg);
        CertCloseStore(store, 0);
    }
    result
}

/// Verifies peer PID matches current user SID, expected sibling binary, and Authenticode cert.
pub fn verify_peer_pid(pid: Dword, expected_sibling_name: &str) -> Result<(), FileError> {
    if pid == 0 {
        return Err(FileError::PermissionDenied);
    }
    let proc_h = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid) };
    if proc_h.is_null() {
        return Err(FileError::PermissionDenied);
    }
    let res = (|| {
        let mut self_sid = process_user_sid(unsafe { GetCurrentProcess() })?;
        let mut peer_sid = process_user_sid(proc_h)?;
        if unsafe {
            EqualSid(
                self_sid.as_mut_ptr().cast::<c_void>(),
                peer_sid.as_mut_ptr().cast::<c_void>(),
            )
        } == FALSE
        {
            return Err(FileError::PermissionDenied);
        }
        let self_exe = std::env::current_exe().map_err(|_| FileError::PermissionDenied)?;
        let peer_exe = query_process_path(proc_h).ok_or(FileError::PermissionDenied)?;
        let expected = self_exe
            .parent()
            .ok_or(FileError::PermissionDenied)?
            .join(expected_sibling_name);
        if !peer_exe
            .to_string_lossy()
            .eq_ignore_ascii_case(&expected.to_string_lossy())
        {
            return Err(FileError::PermissionDenied);
        }
        if let Some(self_sha1) = embedded_leaf_sha1(&self_exe) {
            let peer_sha1 = embedded_leaf_sha1(&peer_exe).ok_or(FileError::PermissionDenied)?;
            if self_sha1 != peer_sha1 || !verify_authenticode(&peer_exe) {
                return Err(FileError::PermissionDenied);
            }
        }
        Ok(())
    })();
    unsafe { CloseHandle(proc_h) };
    res
}

fn verified_server_pid(pipe: Handle) -> Option<Dword> {
    let mut pid: Dword = 0;
    if unsafe { GetNamedPipeServerProcessId(pipe, &mut pid) } == FALSE || pid == 0 {
        return None;
    }
    verify_peer_pid(pid, APP_BINARY_NAME).ok()?;
    Some(pid)
}

fn verify_server_peer(pipe: Handle) -> bool {
    verified_server_pid(pipe).is_some()
}

fn connect_pipe(pipe_path: &str) -> Option<Handle> {
    let w = wide_null(pipe_path);
    for attempt in 0..2 {
        let pipe = unsafe {
            CreateFileW(
                w.as_ptr(),
                GENERIC_READ | GENERIC_WRITE,
                0,
                ptr::null_mut(),
                OPEN_EXISTING,
                FILE_FLAG_OVERLAPPED,
                ptr::null_mut(),
            )
        };
        if pipe != INVALID_HANDLE_VALUE && !pipe.is_null() {
            if verify_server_peer(pipe) {
                return Some(pipe);
            }
            unsafe { CloseHandle(pipe) };
            return None;
        }
        if unsafe { GetLastError() } != ERROR_PIPE_BUSY || attempt > 0 {
            return None;
        }
        if unsafe { WaitNamedPipeW(w.as_ptr(), SEND_TIMEOUT_MS as Dword) } == FALSE {
            return None;
        }
    }
    None
}

fn write_frame_pipe_deadline(pipe: Handle, payload: &[u8]) -> Result<(), FileError> {
    let frame = encode_frame(payload)?;
    let deadline = Instant::now() + Duration::from_millis(SEND_TIMEOUT_MS);
    let ev = unsafe { CreateEventW(ptr::null_mut(), 1, 0, ptr::null()) };
    if ev.is_null() {
        return Err(FileError::Io);
    }
    let mut offset = 0usize;
    let res = loop {
        if offset >= frame.len() {
            break Ok(());
        }
        let now = Instant::now();
        if now >= deadline {
            break Err(FileError::Io);
        }
        let remain_ms = deadline
            .duration_since(now)
            .as_millis()
            .clamp(1, Dword::MAX as u128) as Dword;
        let mut ov: Overlapped = unsafe { mem::zeroed() };
        ov.h_event = ev;
        let mut written: Dword = 0;
        let ok = unsafe {
            WriteFile(
                pipe,
                frame[offset..].as_ptr(),
                (frame.len() - offset) as Dword,
                &mut written,
                &mut ov,
            )
        };
        let transferred = if ok != FALSE {
            written
        } else if unsafe { GetLastError() } == ERROR_IO_PENDING {
            if unsafe { WaitForSingleObject(ev, remain_ms) } != WAIT_OBJECT_0 {
                unsafe {
                    CancelIoEx(pipe, &mut ov);
                    let mut done: Dword = 0;
                    GetOverlappedResult(pipe, &mut ov, &mut done, TRUE);
                }
                break Err(FileError::Io);
            }
            let mut done: Dword = 0;
            if unsafe { GetOverlappedResult(pipe, &mut ov, &mut done, FALSE) } == FALSE {
                break Err(FileError::Io);
            }
            done
        } else {
            break Err(FileError::Io);
        };
        if transferred == 0 {
            break Err(FileError::Io);
        }
        offset += transferred as usize;
    };
    unsafe { CloseHandle(ev) };
    res
}

fn read_exact_pipe(pipe: Handle, buf: &mut [u8]) -> Result<bool, FileError> {
    let ev = unsafe { CreateEventW(ptr::null_mut(), 1, 0, ptr::null()) };
    if ev.is_null() {
        return Err(FileError::Io);
    }
    let mut offset = 0usize;
    let res = loop {
        if offset >= buf.len() {
            break Ok(true);
        }
        let mut ov: Overlapped = unsafe { mem::zeroed() };
        ov.h_event = ev;
        let mut read: Dword = 0;
        let ok = unsafe {
            ReadFile(
                pipe,
                buf[offset..].as_mut_ptr(),
                (buf.len() - offset) as Dword,
                &mut read,
                &mut ov,
            )
        };
        let transferred = if ok != FALSE {
            read
        } else if unsafe { GetLastError() } == ERROR_IO_PENDING {
            let _ = unsafe { WaitForSingleObject(ev, Dword::MAX) };
            let mut done: Dword = 0;
            if unsafe { GetOverlappedResult(pipe, &mut ov, &mut done, FALSE) } == FALSE {
                break if offset == 0 {
                    Ok(false)
                } else {
                    Err(FileError::Io)
                };
            }
            done
        } else {
            break if offset == 0 {
                Ok(false)
            } else {
                Err(FileError::Io)
            };
        };
        if transferred == 0 {
            break if offset == 0 {
                Ok(false)
            } else {
                Err(FileError::Io)
            };
        }
        offset += transferred as usize;
    };
    unsafe { CloseHandle(ev) };
    res
}

fn read_frame_pipe(pipe: Handle) -> Result<Option<zeroize::Zeroizing<Vec<u8>>>, FileError> {
    let mut header = [0u8; 4];
    if !read_exact_pipe(pipe, &mut header)? {
        return Ok(None);
    }
    let count = u32::from_le_bytes(header) as usize;
    if count > crate::protocol::MAX_FRAME_SIZE {
        return Err(FileError::TooLarge);
    }
    let mut payload = zeroize::Zeroizing::new(vec![0u8; count]);
    if count > 0 && !read_exact_pipe(pipe, &mut payload)? {
        return Err(FileError::Io);
    }
    Ok(Some(payload))
}

fn launch_sibling_app() -> bool {
    let Ok(self_exe) = std::env::current_exe() else {
        return false;
    };
    let Some(app) = self_exe.parent().map(|p| p.join(APP_BINARY_NAME)) else {
        return false;
    };
    if let Some(self_sha1) = embedded_leaf_sha1(&self_exe) {
        let Some(app_sha1) = embedded_leaf_sha1(&app) else {
            return false;
        };
        if self_sha1 != app_sha1 || !verify_authenticode(&app) {
            return false;
        }
    }
    std::process::Command::new(app).spawn().is_ok()
}

fn relay_pipe(pipe: Handle) -> Result<(), FileError> {
    let pipe_val = pipe as usize;
    let reader = std::thread::spawn(move || {
        let h = pipe_val as Handle;
        let mut stdout = io::stdout().lock();
        loop {
            match read_frame_pipe(h) {
                Ok(Some(frame)) => {
                    if write_frame(&mut stdout, &frame).is_err() {
                        std::process::exit(1);
                    }
                }
                Ok(None) => std::process::exit(0),
                Err(_) => std::process::exit(1),
            }
        }
    });
    let mut stdin = io::stdin().lock();
    let res = loop {
        match read_frame(&mut stdin) {
            Ok(Some(frame)) => {
                if write_frame_pipe_deadline(pipe, &frame).is_err() {
                    break Err(FileError::Io);
                }
            }
            Ok(None) => break Ok(()),
            Err(e) => break Err(e),
        }
    };
    unsafe {
        CancelIoEx(pipe, ptr::null_mut());
    }
    let _ = reader.join();
    unsafe {
        CloseHandle(pipe);
    }
    res
}

pub(crate) fn run_helper() -> c_int {
    let Ok(pipe_name) = resolve_pipe_name(DEFAULT_ENDPOINT) else {
        return 1;
    };
    let mut stdin = io::stdin().lock();
    let first = match read_frame(&mut stdin) {
        Ok(Some(frame)) => frame,
        Ok(None) => return 0,
        Err(_) => return 1,
    };
    drop(stdin);

    if crate::protocol::is_host_allow_foreground_command(&first) {
        let reason = if let Some(pipe) = connect_pipe(&pipe_name) {
            if let Some(pid) = verified_server_pid(pipe) {
                unsafe {
                    AllowSetForegroundWindow(pid);
                }
            }
            unsafe {
                CloseHandle(pipe);
            }
            HostStatusReason::Ready
        } else {
            HostStatusReason::AppNotRunning
        };
        let mut stdout = io::stdout().lock();
        return if write_frame(&mut stdout, &encode_host_status_frame(reason)).is_ok() {
            0
        } else {
            1
        };
    }

    let outcome = run_bridge(
        first,
        Duration::from_millis(LAUNCH_POLL_INTERVAL_MS),
        Duration::from_millis(LAUNCH_WAIT_RUNNING_MS),
        Duration::from_millis(LAUNCH_WAIT_COLD_MS),
        || connect_pipe(&pipe_name),
        || false,
        launch_sibling_app,
        |reason: HostStatusReason| {
            let mut stdout = io::stdout().lock();
            write_frame(&mut stdout, &encode_host_status_frame(reason))
        },
        |pipe, bytes| write_frame_pipe_deadline(*pipe, bytes),
        relay_pipe,
    );
    match outcome {
        BridgeOutcome::Finished => 0,
        BridgeOutcome::Failed => 1,
    }
}
