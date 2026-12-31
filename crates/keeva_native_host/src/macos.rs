//! macOS AF_UNIX local IPC path, Security.framework peer verification, and Native Messaging helper.

use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::fs::File;
use std::mem::{self, MaybeUninit};
use std::os::unix::io::FromRawFd;
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::OnceLock;
use std::time::Duration;

use keeva_platform::FileError;

use crate::MacOsHostCallbacks;
use crate::framing::{read_frame, write_frame, write_frame_fd_deadline};
use crate::protocol::{
    BridgeOutcome, DEFAULT_ENDPOINT, HELPER_BINARY_NAME_UNIX, HostStatusReason,
    LAUNCH_POLL_INTERVAL_MS, LAUNCH_WAIT_COLD_MS, LAUNCH_WAIT_RUNNING_MS, PEER_APP_MACOS,
    PEER_HELPER_MACOS, SEND_TIMEOUT_MS, encode_host_status_frame, run_bridge, validate_endpoint,
};

pub const IPC_HOME_RELATIVE_DIRECTORY: &str = "/Library/Caches/tech.taicheng.keeva.ipc";
const SOL_LOCAL: c_int = 0;
const LOCAL_PEERTOKEN: c_int = 0x006;

const CS_VALID: u32 = 0x0000_0001;
const CS_GET_TASK_ALLOW: u32 = 0x0000_0004;
const CS_RUNTIME_STATIC: u32 = 0x0001_0000;
const CS_DEBUGGED: u32 = 0x1000_0000;
const CS_DYNAMIC_RUNTIME: u32 = 0x0001_0000;
const K_SEC_CS_SIGNING_INFORMATION: u32 = 1 << 1;
const K_SEC_CS_DYNAMIC_INFORMATION: u32 = 1 << 3;
const K_CF_STRING_ENCODING_UTF8: u32 = 0x0800_0100;
const ERR_SEC_SUCCESS: i32 = 0;

#[link(name = "CoreFoundation", kind = "framework")]
unsafe extern "C" {
    fn CFRelease(cf: *const c_void);
    fn CFRetain(cf: *const c_void) -> *const c_void;
    fn CFGetTypeID(cf: *const c_void) -> usize;
    fn CFBooleanGetTypeID() -> usize;
    fn CFBooleanGetValue(boolean: *const c_void) -> u8;
    fn CFNumberGetValue(number: *const c_void, the_type: isize, value_ptr: *mut c_void) -> u8;
    fn CFNumberGetTypeID() -> usize;
    fn CFStringCreateWithBytes(
        alloc: *const c_void,
        bytes: *const u8,
        num_bytes: isize,
        encoding: u32,
        is_external_representation: u8,
    ) -> *const c_void;
    fn CFStringGetLength(the_string: *const c_void) -> isize;
    fn CFStringGetMaximumSizeForEncoding(length: isize, encoding: u32) -> isize;
    fn CFStringGetCString(
        the_string: *const c_void,
        buffer: *mut c_char,
        buffer_size: isize,
        encoding: u32,
    ) -> u8;
    fn CFDataCreate(alloc: *const c_void, bytes: *const u8, length: isize) -> *const c_void;
    fn CFDataGetBytePtr(the_data: *const c_void) -> *const u8;
    fn CFDataGetLength(the_data: *const c_void) -> isize;
    fn CFArrayGetCount(the_array: *const c_void) -> isize;
    fn CFArrayGetValueAtIndex(the_array: *const c_void, idx: isize) -> *const c_void;
    fn CFDictionaryCreate(
        alloc: *const c_void,
        keys: *const *const c_void,
        values: *const *const c_void,
        num_values: isize,
        key_callbacks: *const c_void,
        value_callbacks: *const c_void,
    ) -> *const c_void;
    fn CFDictionaryGetValue(the_dict: *const c_void, key: *const c_void) -> *const c_void;
    fn CFDictionaryGetCount(the_dict: *const c_void) -> isize;
    fn CFDictionaryGetKeysAndValues(
        the_dict: *const c_void,
        keys: *mut *const c_void,
        values: *mut *const c_void,
    );
    fn CFURLCreateFromFileSystemRepresentation(
        alloc: *const c_void,
        buffer: *const u8,
        buf_len: isize,
        is_directory: u8,
    ) -> *const c_void;
    static kCFTypeDictionaryKeyCallBacks: c_void;
    static kCFTypeDictionaryValueCallBacks: c_void;
}

#[link(name = "Security", kind = "framework")]
unsafe extern "C" {
    static kSecGuestAttributeAudit: *const c_void;
    static kSecCodeInfoCertificates: *const c_void;
    static kSecCodeInfoFlags: *const c_void;
    static kSecCodeInfoStatus: *const c_void;
    static kSecCodeInfoEntitlements: *const c_void;
    static kSecCodeInfoEntitlementsDict: *const c_void;
    fn SecCodeCopySelf(flags: u32, self_code: *mut *const c_void) -> i32;
    fn SecCodeCopyStaticCode(
        code: *const c_void,
        flags: u32,
        static_code: *mut *const c_void,
    ) -> i32;
    fn SecStaticCodeCreateWithPath(
        path: *const c_void,
        flags: u32,
        static_code: *mut *const c_void,
    ) -> i32;
    fn SecCodeCopyGuestWithAttributes(
        host: *const c_void,
        attributes: *const c_void,
        flags: u32,
        guest: *mut *const c_void,
    ) -> i32;
    fn SecCodeCopySigningInformation(
        code: *const c_void,
        flags: u32,
        information: *mut *const c_void,
    ) -> i32;
    fn SecRequirementCreateWithString(
        text: *const c_void,
        flags: u32,
        requirement: *mut *const c_void,
    ) -> i32;
    fn SecCodeCheckValidity(code: *const c_void, flags: u32, requirement: *const c_void) -> i32;
    fn SecStaticCodeCheckValidity(
        static_code: *const c_void,
        flags: u32,
        requirement: *const c_void,
    ) -> i32;
    fn SecCertificateCopyData(certificate: *const c_void) -> *const c_void;
}

unsafe extern "C" {
    fn CC_SHA1(data: *const c_void, len: u32, md: *mut u8) -> *mut u8;
}

struct CfRef(*const c_void);

impl CfRef {
    fn from_create(ptr: *const c_void) -> Option<Self> {
        (!ptr.is_null()).then_some(Self(ptr))
    }

    fn from_get(ptr: *const c_void) -> Option<Self> {
        if ptr.is_null() {
            return None;
        }
        let retained = unsafe { CFRetain(ptr) };
        Some(Self(retained))
    }

    fn as_ptr(&self) -> *const c_void {
        self.0
    }
}

impl Drop for CfRef {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { CFRelease(self.0) };
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum PeerKind {
    App,
    Helper,
}

impl PeerKind {
    pub const fn identifier(self) -> &'static str {
        match self {
            Self::App => PEER_APP_MACOS,
            Self::Helper => PEER_HELPER_MACOS,
        }
    }
}

pub fn peer_requirement_string(peer: PeerKind, leaf_sha1: &str) -> Option<String> {
    let normalized = leaf_sha1.to_ascii_lowercase();
    if normalized.len() != 40 || !normalized.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    Some(format!(
        "identifier \"{}\" and certificate leaf = H\"{normalized}\"",
        peer.identifier()
    ))
}

pub fn has_active_hardened_runtime(static_flags: u32, status: u32, allow_debugged: bool) -> bool {
    if (static_flags & CS_RUNTIME_STATIC) == 0
        || (status & CS_VALID) == 0
        || (status & CS_DYNAMIC_RUNTIME) == 0
    {
        return false;
    }
    if !allow_debugged && ((status & CS_DEBUGGED) != 0 || (status & CS_GET_TASK_ALLOW) != 0) {
        return false;
    }
    true
}

pub fn has_allowed_entitlements(
    peer: PeerKind,
    has_raw_entitlements: bool,
    entitlements: Option<&[(String, bool)]>,
    allow_debug_entitlements: bool,
) -> bool {
    if has_raw_entitlements && entitlements.is_none() {
        return false;
    }
    let Some(actual) = entitlements else {
        return true;
    };
    let allowed: &[&str] = match (peer, allow_debug_entitlements) {
        (PeerKind::Helper, false) => &[],
        (PeerKind::App, false) => &["com.apple.security.cs.disable-library-validation"],
        (PeerKind::Helper, true) => &["com.apple.security.get-task-allow"],
        (PeerKind::App, true) => &[
            "com.apple.security.get-task-allow",
            "com.apple.security.cs.allow-jit",
            "com.apple.security.cs.disable-library-validation",
        ],
    };
    actual
        .iter()
        .all(|(key, val)| *val && allowed.contains(&key.as_str()))
}

pub fn self_entitlements_allow_debug_peer(entitlements: Option<&[(String, bool)]>) -> bool {
    entitlements.is_some_and(|entries| {
        entries.iter().any(|(key, val)| {
            *val && matches!(
                key.as_str(),
                "com.apple.security.get-task-allow" | "com.apple.security.cs.allow-jit"
            )
        })
    })
}

fn cf_string(text: &str) -> Option<CfRef> {
    let ptr = unsafe {
        CFStringCreateWithBytes(
            ptr::null(),
            text.as_ptr(),
            text.len() as isize,
            K_CF_STRING_ENCODING_UTF8,
            0,
        )
    };
    CfRef::from_create(ptr)
}

fn cf_string_to_rust(ptr: *const c_void) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    let len = unsafe { CFStringGetLength(ptr) };
    let cap = unsafe { CFStringGetMaximumSizeForEncoding(len, K_CF_STRING_ENCODING_UTF8) } + 1;
    if cap <= 0 {
        return None;
    }
    let mut buf = vec![0u8; cap as usize];
    let ok = unsafe {
        CFStringGetCString(
            ptr,
            buf.as_mut_ptr().cast::<c_char>(),
            cap,
            K_CF_STRING_ENCODING_UTF8,
        )
    };
    if ok == 0 {
        return None;
    }
    let cstr = unsafe { CStr::from_ptr(buf.as_ptr().cast::<c_char>()) };
    cstr.to_str().ok().map(str::to_owned)
}

fn cf_number_u32(ptr: *const c_void) -> Option<u32> {
    if ptr.is_null() || unsafe { CFGetTypeID(ptr) != CFNumberGetTypeID() } {
        return None;
    }
    let mut val: i64 = 0;
    let ok = unsafe { CFNumberGetValue(ptr, 4, (&mut val as *mut i64).cast::<c_void>()) };
    if ok == 0 {
        return None;
    }
    u32::try_from(val).ok()
}

fn cf_entitlements_dict(ptr: *const c_void) -> Option<Vec<(String, bool)>> {
    if ptr.is_null() {
        return None;
    }
    let count = unsafe { CFDictionaryGetCount(ptr) };
    if count < 0 {
        return None;
    }
    let n = count as usize;
    if n == 0 {
        return Some(Vec::new());
    }
    let mut keys = vec![ptr::null(); n];
    let mut values = vec![ptr::null(); n];
    unsafe { CFDictionaryGetKeysAndValues(ptr, keys.as_mut_ptr(), values.as_mut_ptr()) };
    let mut out = Vec::with_capacity(n);
    for i in 0..n {
        let key = cf_string_to_rust(keys[i])?;
        let val_ptr = values[i];
        let is_bool = !val_ptr.is_null() && unsafe { CFGetTypeID(val_ptr) == CFBooleanGetTypeID() };
        let val = is_bool && unsafe { CFBooleanGetValue(val_ptr) != 0 };
        out.push((key, val));
    }
    Some(out)
}

#[derive(Clone)]
struct SelfSigningInfo {
    leaf_sha1: String,
    allows_debug_peer: bool,
}

fn self_signing_info() -> Option<SelfSigningInfo> {
    static CACHE: OnceLock<Option<SelfSigningInfo>> = OnceLock::new();
    CACHE
        .get_or_init(|| {
            let mut self_code: *const c_void = ptr::null();
            if unsafe { SecCodeCopySelf(0, &mut self_code) } != ERR_SEC_SUCCESS {
                return None;
            }
            let self_code = CfRef::from_create(self_code)?;

            let mut static_code: *const c_void = ptr::null();
            if unsafe { SecCodeCopyStaticCode(self_code.as_ptr(), 0, &mut static_code) }
                != ERR_SEC_SUCCESS
            {
                return None;
            }
            let static_code = CfRef::from_create(static_code)?;

            let mut info_ptr: *const c_void = ptr::null();
            if unsafe {
                SecCodeCopySigningInformation(
                    static_code.as_ptr(),
                    K_SEC_CS_SIGNING_INFORMATION,
                    &mut info_ptr,
                )
            } != ERR_SEC_SUCCESS
            {
                return None;
            }
            let info = CfRef::from_create(info_ptr)?;
            let certs = unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoCertificates) };
            if certs.is_null() || unsafe { CFArrayGetCount(certs) } <= 0 {
                return None;
            }
            let leaf = unsafe { CFArrayGetValueAtIndex(certs, 0) };
            let der = CfRef::from_create(unsafe { SecCertificateCopyData(leaf) })?;
            let bytes_ptr = unsafe { CFDataGetBytePtr(der.as_ptr()) };
            let len = unsafe { CFDataGetLength(der.as_ptr()) };
            if bytes_ptr.is_null() || len <= 0 {
                return None;
            }
            let mut digest = [0u8; 20];
            unsafe {
                CC_SHA1(
                    bytes_ptr.cast::<c_void>(),
                    u32::try_from(len).ok()?,
                    digest.as_mut_ptr(),
                );
            }
            let mut hex = String::with_capacity(40);
            for b in digest {
                use std::fmt::Write;
                let _ = write!(&mut hex, "{b:02x}");
            }
            let ent_dict_ptr =
                unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoEntitlementsDict) };
            let ent_dict = CfRef::from_get(ent_dict_ptr);
            let ent_vec = ent_dict
                .as_ref()
                .and_then(|d| cf_entitlements_dict(d.as_ptr()));
            let allows_debug_peer = self_entitlements_allow_debug_peer(ent_vec.as_deref());
            Some(SelfSigningInfo {
                leaf_sha1: hex,
                allows_debug_peer,
            })
        })
        .clone()
}

pub fn resolve_sibling_app_bundle(helper_executable: &Path) -> Option<PathBuf> {
    let file_name = helper_executable.file_name()?.to_str()?;
    if file_name != HELPER_BINARY_NAME_UNIX {
        return None;
    }
    let helpers = helper_executable.parent()?;
    if helpers.file_name()?.to_str()? != "Helpers" {
        return None;
    }
    let contents = helpers.parent()?;
    if contents.file_name()?.to_str()? != "Contents" {
        return None;
    }
    let app = contents.parent()?;
    if app.extension()?.to_str()? != "app" {
        return None;
    }
    Some(app.to_path_buf())
}

pub fn verify_sibling_app_bundle(app_path: &Path) -> Result<(), FileError> {
    let self_info = self_signing_info().ok_or(FileError::PermissionDenied)?;
    let rule = peer_requirement_string(PeerKind::App, &self_info.leaf_sha1)
        .ok_or(FileError::PermissionDenied)?;
    let rule_cf = cf_string(&rule).ok_or(FileError::PermissionDenied)?;
    let path_bytes = app_path.to_string_lossy();
    let url = CfRef::from_create(unsafe {
        CFURLCreateFromFileSystemRepresentation(
            ptr::null(),
            path_bytes.as_ptr(),
            path_bytes.len() as isize,
            1,
        )
    })
    .ok_or(FileError::PermissionDenied)?;
    let mut code_ptr: *const c_void = ptr::null();
    if unsafe { SecStaticCodeCreateWithPath(url.as_ptr(), 0, &mut code_ptr) } != ERR_SEC_SUCCESS {
        return Err(FileError::PermissionDenied);
    }
    let code = CfRef::from_create(code_ptr).ok_or(FileError::PermissionDenied)?;
    let mut req_ptr: *const c_void = ptr::null();
    if unsafe { SecRequirementCreateWithString(rule_cf.as_ptr(), 0, &mut req_ptr) }
        != ERR_SEC_SUCCESS
    {
        return Err(FileError::PermissionDenied);
    }
    let req = CfRef::from_create(req_ptr).ok_or(FileError::PermissionDenied)?;
    if unsafe { SecStaticCodeCheckValidity(code.as_ptr(), 0, req.as_ptr()) } != ERR_SEC_SUCCESS {
        return Err(FileError::PermissionDenied);
    }
    let mut info_ptr: *const c_void = ptr::null();
    if unsafe {
        SecCodeCopySigningInformation(code.as_ptr(), K_SEC_CS_SIGNING_INFORMATION, &mut info_ptr)
    } != ERR_SEC_SUCCESS
    {
        return Err(FileError::PermissionDenied);
    }
    let info = CfRef::from_create(info_ptr).ok_or(FileError::PermissionDenied)?;
    let flags = cf_number_u32(unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoFlags) })
        .ok_or(FileError::PermissionDenied)?;
    if (flags & CS_RUNTIME_STATIC) == 0 {
        return Err(FileError::PermissionDenied);
    }
    let raw_entitlements = unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoEntitlements) };
    let ent_dict_ptr = unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoEntitlementsDict) };
    let ent_dict = CfRef::from_get(ent_dict_ptr);
    let ent_vec = ent_dict
        .as_ref()
        .and_then(|d| cf_entitlements_dict(d.as_ptr()));
    let allow_debug = self_info.allows_debug_peer;
    if !has_allowed_entitlements(
        PeerKind::App,
        !raw_entitlements.is_null(),
        ent_vec.as_deref(),
        allow_debug,
    ) {
        return Err(FileError::PermissionDenied);
    }
    Ok(())
}

pub fn verify_peer(fd: c_int, peer: PeerKind) -> Result<(), FileError> {
    let mut uid: libc::uid_t = 0;
    let mut gid: libc::gid_t = 0;
    if unsafe { libc::getpeereid(fd, &mut uid, &mut gid) } != 0 || uid != unsafe { libc::geteuid() }
    {
        return Err(FileError::PermissionDenied);
    }
    let mut token = [0u32; 8];
    let mut len = mem::size_of_val(&token) as libc::socklen_t;
    if unsafe {
        libc::getsockopt(
            fd,
            SOL_LOCAL,
            LOCAL_PEERTOKEN,
            token.as_mut_ptr().cast::<c_void>(),
            &mut len,
        )
    } != 0
        || len as usize != mem::size_of_val(&token)
    {
        return Err(FileError::PermissionDenied);
    }
    let self_info = self_signing_info().ok_or(FileError::PermissionDenied)?;
    let rule =
        peer_requirement_string(peer, &self_info.leaf_sha1).ok_or(FileError::PermissionDenied)?;
    let rule_cf = cf_string(&rule).ok_or(FileError::PermissionDenied)?;
    let token_bytes = unsafe {
        std::slice::from_raw_parts(token.as_ptr().cast::<u8>(), mem::size_of_val(&token))
    };
    let token_data = CfRef::from_create(unsafe {
        CFDataCreate(
            ptr::null(),
            token_bytes.as_ptr(),
            token_bytes.len() as isize,
        )
    })
    .ok_or(FileError::PermissionDenied)?;
    let keys = [unsafe { kSecGuestAttributeAudit }];
    let values = [token_data.as_ptr()];
    let attrs = CfRef::from_create(unsafe {
        CFDictionaryCreate(
            ptr::null(),
            keys.as_ptr(),
            values.as_ptr(),
            1,
            &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks,
        )
    })
    .ok_or(FileError::PermissionDenied)?;
    let mut guest_ptr: *const c_void = ptr::null();
    if unsafe { SecCodeCopyGuestWithAttributes(ptr::null(), attrs.as_ptr(), 0, &mut guest_ptr) }
        != ERR_SEC_SUCCESS
    {
        return Err(FileError::PermissionDenied);
    }
    let guest = CfRef::from_create(guest_ptr).ok_or(FileError::PermissionDenied)?;
    let mut req_ptr: *const c_void = ptr::null();
    if unsafe { SecRequirementCreateWithString(rule_cf.as_ptr(), 0, &mut req_ptr) }
        != ERR_SEC_SUCCESS
    {
        return Err(FileError::PermissionDenied);
    }
    let req = CfRef::from_create(req_ptr).ok_or(FileError::PermissionDenied)?;
    if unsafe { SecCodeCheckValidity(guest.as_ptr(), 0, req.as_ptr()) } != ERR_SEC_SUCCESS {
        return Err(FileError::PermissionDenied);
    }
    let mut info_ptr: *const c_void = ptr::null();
    if unsafe {
        SecCodeCopySigningInformation(guest.as_ptr(), K_SEC_CS_DYNAMIC_INFORMATION, &mut info_ptr)
    } != ERR_SEC_SUCCESS
    {
        return Err(FileError::PermissionDenied);
    }
    let info = CfRef::from_create(info_ptr).ok_or(FileError::PermissionDenied)?;
    let static_flags =
        cf_number_u32(unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoFlags) })
            .ok_or(FileError::PermissionDenied)?;
    let status = cf_number_u32(unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoStatus) })
        .ok_or(FileError::PermissionDenied)?;
    let allow_debug = self_info.allows_debug_peer;
    if !has_active_hardened_runtime(static_flags, status, allow_debug) {
        return Err(FileError::PermissionDenied);
    }
    let raw_entitlements = unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoEntitlements) };
    let ent_dict_ptr = unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoEntitlementsDict) };
    let ent_dict = CfRef::from_get(ent_dict_ptr);
    let ent_vec = ent_dict
        .as_ref()
        .and_then(|d| cf_entitlements_dict(d.as_ptr()));
    if !has_allowed_entitlements(
        peer,
        !raw_entitlements.is_null(),
        ent_vec.as_deref(),
        allow_debug,
    ) {
        return Err(FileError::PermissionDenied);
    }
    Ok(())
}

pub fn map_errno(err: c_int) -> FileError {
    match err {
        libc::EACCES | libc::EPERM | libc::ELOOP | libc::ENOTDIR => FileError::PermissionDenied,
        libc::EADDRINUSE | libc::EEXIST => FileError::AlreadyExists,
        libc::ENOENT => FileError::NotFound,
        libc::EINVAL | libc::ENAMETOOLONG => FileError::InvalidReference,
        libc::EMSGSIZE => FileError::TooLarge,
        _ => FileError::Io,
    }
}

pub fn last_errno() -> c_int {
    std::io::Error::last_os_error()
        .raw_os_error()
        .unwrap_or(libc::EIO)
}

pub fn ensure_private_dir(dir: &Path) -> Result<(), FileError> {
    let dir_c =
        CString::new(dir.to_string_lossy().as_bytes()).map_err(|_| FileError::InvalidReference)?;
    let mut info = MaybeUninit::<libc::stat>::uninit();
    if unsafe { libc::lstat(dir_c.as_ptr(), info.as_mut_ptr()) } != 0 {
        let err = last_errno();
        if err != libc::ENOENT {
            return Err(map_errno(err));
        }
        if let Some(parent) = dir.parent()
            && !parent.as_os_str().is_empty()
            && parent != Path::new("/")
            && let Ok(parent_c) = CString::new(parent.to_string_lossy().as_bytes())
        {
            unsafe { libc::mkdir(parent_c.as_ptr(), 0o700) };
        }
        if unsafe { libc::mkdir(dir_c.as_ptr(), 0o700) } != 0 {
            let mk_err = last_errno();
            if mk_err != libc::EEXIST {
                return Err(map_errno(mk_err));
            }
        }
    }
    let dir_fd = unsafe {
        libc::open(
            dir_c.as_ptr(),
            libc::O_RDONLY | libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC,
        )
    };
    if dir_fd < 0 {
        let err = last_errno();
        return Err(match err {
            libc::ENOTDIR | libc::ELOOP | libc::EACCES | libc::EPERM => FileError::PermissionDenied,
            _ => map_errno(err),
        });
    }
    let mut stat_buf = MaybeUninit::<libc::stat>::uninit();
    let fstat_ok = unsafe { libc::fstat(dir_fd, stat_buf.as_mut_ptr()) } == 0;
    let fstat_err = last_errno();
    unsafe { libc::close(dir_fd) };
    if !fstat_ok {
        return Err(map_errno(fstat_err));
    }
    let dir_info = unsafe { stat_buf.assume_init() };
    if (dir_info.st_mode & libc::S_IFMT) != libc::S_IFDIR
        || dir_info.st_uid != unsafe { libc::geteuid() }
        || (dir_info.st_mode & 0o777) != 0o700
    {
        return Err(FileError::PermissionDenied);
    }
    Ok(())
}

pub fn socket_path_in(dir: &Path, endpoint: &str) -> Result<PathBuf, FileError> {
    validate_endpoint(endpoint)?;
    ensure_private_dir(dir)?;
    let path = dir.join(endpoint);
    let probe: libc::sockaddr_un = unsafe { mem::zeroed() };
    if path.to_string_lossy().len() + 1 > probe.sun_path.len() {
        return Err(FileError::InvalidReference);
    }
    Ok(path)
}

pub fn default_socket_path(endpoint: &str) -> Result<PathBuf, FileError> {
    validate_endpoint(endpoint)?;
    let pw = unsafe { libc::getpwuid(libc::getuid()) };
    if pw.is_null() || unsafe { (*pw).pw_dir }.is_null() {
        return Err(FileError::PermissionDenied);
    }
    let home = unsafe { CStr::from_ptr((*pw).pw_dir) }
        .to_str()
        .map_err(|_| FileError::PermissionDenied)?;
    let dir = PathBuf::from(format!("{home}{IPC_HOME_RELATIVE_DIRECTORY}"));
    socket_path_in(&dir, endpoint)
}

pub fn make_sockaddr_un(path: &Path) -> Result<(libc::sockaddr_un, libc::socklen_t), FileError> {
    let bytes = path.to_string_lossy();
    let mut addr: libc::sockaddr_un = unsafe { mem::zeroed() };
    if bytes.len() + 1 > addr.sun_path.len() {
        return Err(FileError::InvalidReference);
    }
    for (i, b) in bytes.bytes().enumerate() {
        addr.sun_path[i] = b as c_char;
    }
    addr.sun_family = libc::AF_UNIX as libc::sa_family_t;
    addr.sun_len = mem::size_of::<libc::sockaddr_un>() as u8;
    Ok((addr, mem::size_of::<libc::sockaddr_un>() as libc::socklen_t))
}

pub fn configure_socket(fd: c_int) -> Result<(), FileError> {
    let enabled: c_int = 1;
    if unsafe { libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC) } != 0
        || unsafe {
            libc::setsockopt(
                fd,
                libc::SOL_SOCKET,
                libc::SO_NOSIGPIPE,
                (&enabled as *const c_int).cast::<c_void>(),
                mem::size_of::<c_int>() as libc::socklen_t,
            )
        } != 0
    {
        return Err(map_errno(last_errno()));
    }
    Ok(())
}

pub fn connect_verified_app(endpoint: &str) -> Result<c_int, FileError> {
    let path = default_socket_path(endpoint)?;
    let fd = unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_STREAM, 0) };
    if fd < 0 {
        return Err(map_errno(last_errno()));
    }
    let res = (|| {
        configure_socket(fd)?;
        let (addr, addr_len) = make_sockaddr_un(&path)?;
        if unsafe {
            libc::connect(
                fd,
                (&addr as *const libc::sockaddr_un).cast::<libc::sockaddr>(),
                addr_len,
            )
        } != 0
        {
            return Err(map_errno(last_errno()));
        }
        verify_peer(fd, PeerKind::App)?;
        Ok(fd)
    })();
    if res.is_err() {
        unsafe { libc::close(fd) };
    }
    res
}

fn relay_fd(conn_fd: c_int) -> Result<(), FileError> {
    let reader_fd = unsafe { libc::dup(conn_fd) };
    if reader_fd < 0 {
        unsafe { libc::close(conn_fd) };
        return Err(FileError::Io);
    }
    let conn_to_stdout = std::thread::spawn(move || {
        let mut rd = unsafe { File::from_raw_fd(reader_fd) };
        let mut stdout = std::io::stdout().lock();
        loop {
            match read_frame(&mut rd) {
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
    let mut stdin = std::io::stdin().lock();
    let res = loop {
        match read_frame(&mut stdin) {
            Ok(Some(frame)) => {
                if write_frame_fd_deadline(conn_fd, &frame, SEND_TIMEOUT_MS, || false).is_err() {
                    break Err(FileError::Io);
                }
            }
            Ok(None) => break Ok(()),
            Err(e) => break Err(e),
        }
    };
    unsafe {
        libc::shutdown(conn_fd, libc::SHUT_RDWR);
        libc::close(conn_fd);
    }
    let _ = conn_to_stdout.join();
    res
}

pub(crate) fn run_helper(callbacks: *const MacOsHostCallbacks) -> c_int {
    unsafe { libc::signal(libc::SIGPIPE, libc::SIG_IGN) };
    let cb = unsafe { callbacks.as_ref() };
    let mut stdin = std::io::stdin().lock();
    let first = match read_frame(&mut stdin) {
        Ok(Some(frame)) => frame,
        Ok(None) => return 0,
        Err(_) => return 1,
    };
    drop(stdin);

    if crate::protocol::is_host_allow_foreground_command(&first) {
        let mut stdout = std::io::stdout().lock();
        return if write_frame(
            &mut stdout,
            &encode_host_status_frame(HostStatusReason::Ready),
        )
        .is_ok()
        {
            0
        } else {
            1
        };
    }

    let last_connect_denied = std::cell::Cell::new(false);
    let outcome = run_bridge(
        first,
        Duration::from_millis(LAUNCH_POLL_INTERVAL_MS),
        Duration::from_millis(LAUNCH_WAIT_RUNNING_MS),
        Duration::from_millis(LAUNCH_WAIT_COLD_MS),
        || match connect_verified_app(DEFAULT_ENDPOINT) {
            Ok(fd) => {
                last_connect_denied.set(false);
                Some(fd)
            }
            Err(err) => {
                last_connect_denied.set(matches!(err, FileError::PermissionDenied));
                None
            }
        },
        || {
            let Some(cb) = cb else { return false };
            let Some(f) = cb.is_app_running else {
                return false;
            };
            unsafe { f(cb.user_data) }
        },
        || {
            let Some(cb) = cb else { return false };
            let Some(f) = cb.launch_app_at_path else {
                return false;
            };
            let Ok(exe) = std::env::current_exe() else {
                return false;
            };
            let Some(app) = resolve_sibling_app_bundle(&exe) else {
                return false;
            };
            if verify_sibling_app_bundle(&app).is_err() {
                return false;
            }
            let Ok(app_c) = CString::new(app.to_string_lossy().as_bytes()) else {
                return false;
            };
            unsafe { f(cb.user_data, app_c.as_ptr()) }
        },
        |reason: HostStatusReason| {
            if reason != HostStatusReason::Ready && last_connect_denied.get() {
                let _ = std::io::Write::write_all(
                    &mut std::io::stderr(),
                    b"keeva-native-host: IPC peer verification or socket permission denied\n",
                );
            }
            let mut stdout = std::io::stdout().lock();
            write_frame(&mut stdout, &encode_host_status_frame(reason))
        },
        |fd, bytes| write_frame_fd_deadline(*fd, bytes, SEND_TIMEOUT_MS, || false),
        relay_fd,
    );
    match outcome {
        BridgeOutcome::Finished => 0,
        BridgeOutcome::Failed => 1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolves_sibling_app_bundle_strictly() {
        assert_eq!(
            resolve_sibling_app_bundle(Path::new(
                "/Applications/Keeva.app/Contents/Helpers/KeevaNativeMessagingHost"
            )),
            Some(PathBuf::from("/Applications/Keeva.app"))
        );
        assert_eq!(
            resolve_sibling_app_bundle(Path::new(
                "/Applications/Keeva.app/Contents/MacOS/KeevaNativeMessagingHost"
            )),
            None
        );
        assert_eq!(
            resolve_sibling_app_bundle(Path::new("/tmp/KeevaNativeMessagingHost")),
            None
        );
    }

    #[test]
    fn peer_requirement_and_entitlement_rules_are_strict() {
        let sha1 = "0123456789abcdef0123456789abcdef01234567";
        assert_eq!(
            peer_requirement_string(PeerKind::App, sha1),
            Some(format!(
                "identifier \"tech.taicheng.keeva\" and certificate leaf = H\"{sha1}\""
            ))
        );
        assert_eq!(peer_requirement_string(PeerKind::App, "bad"), None);
        assert!(has_allowed_entitlements(
            PeerKind::Helper,
            false,
            None,
            false
        ));
        assert!(!has_allowed_entitlements(
            PeerKind::Helper,
            true,
            Some(&[("com.apple.security.get-task-allow".into(), true)]),
            false
        ));
        assert!(has_allowed_entitlements(
            PeerKind::Helper,
            true,
            Some(&[("com.apple.security.get-task-allow".into(), true)]),
            true
        ));
        assert!(has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            CS_VALID | CS_DYNAMIC_RUNTIME,
            false
        ));
        assert!(!has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            CS_VALID | CS_DYNAMIC_RUNTIME | CS_GET_TASK_ALLOW,
            false
        ));
    }

    #[test]
    fn peer_requirement_pins_identifier_and_leaf_sha1() {
        let hash = "a1b2c3d4".repeat(5);
        let rule = peer_requirement_string(PeerKind::Helper, &hash.to_ascii_uppercase()).unwrap();
        assert_eq!(
            rule,
            format!("identifier \"tech.taicheng.keeva.bridge\" and certificate leaf = H\"{hash}\"")
        );
        let cf = cf_string(&rule).unwrap();
        let mut req: *const c_void = ptr::null();
        assert_eq!(
            unsafe { SecRequirementCreateWithString(cf.as_ptr(), 0, &mut req) },
            ERR_SEC_SUCCESS
        );
        assert!(CfRef::from_create(req).is_some());

        assert!(peer_requirement_string(PeerKind::Helper, "").is_none());
        assert!(peer_requirement_string(PeerKind::Helper, "abcd").is_none());
        assert!(peer_requirement_string(PeerKind::Helper, &"g".repeat(40)).is_none());
    }

    #[test]
    fn hardened_runtime_and_entitlement_policies_match_swift_contract() {
        let valid_rt = CS_VALID | CS_DYNAMIC_RUNTIME;
        assert!(has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            valid_rt,
            false
        ));
        assert!(!has_active_hardened_runtime(0, valid_rt, false));
        assert!(!has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            CS_DYNAMIC_RUNTIME,
            false
        ));
        assert!(!has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            CS_VALID,
            false
        ));
        assert!(!has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            valid_rt | CS_DEBUGGED,
            false
        ));
        assert!(!has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            valid_rt | CS_GET_TASK_ALLOW,
            false
        ));
        assert!(has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            valid_rt | CS_DEBUGGED,
            true
        ));
        assert!(has_active_hardened_runtime(
            CS_RUNTIME_STATIC,
            valid_rt | CS_GET_TASK_ALLOW,
            true
        ));

        let lv = vec![(
            "com.apple.security.cs.disable-library-validation".to_owned(),
            true,
        )];
        let debug_app = vec![
            ("com.apple.security.get-task-allow".to_owned(), true),
            ("com.apple.security.cs.allow-jit".to_owned(), true),
            (
                "com.apple.security.cs.disable-library-validation".to_owned(),
                true,
            ),
        ];
        let debug_helper = vec![("com.apple.security.get-task-allow".to_owned(), true)];
        let dyld_env = vec![(
            "com.apple.security.cs.allow-dyld-environment-variables".to_owned(),
            true,
        )];
        assert!(has_allowed_entitlements(
            PeerKind::App,
            true,
            Some(&lv),
            false
        ));
        assert!(has_allowed_entitlements(PeerKind::App, false, None, false));
        assert!(has_allowed_entitlements(
            PeerKind::Helper,
            true,
            Some(&[]),
            false
        ));
        assert!(!has_allowed_entitlements(
            PeerKind::Helper,
            true,
            Some(&lv),
            false
        ));
        assert!(!has_allowed_entitlements(
            PeerKind::App,
            true,
            Some(&debug_app),
            false
        ));
        assert!(!has_allowed_entitlements(
            PeerKind::Helper,
            true,
            Some(&debug_helper),
            false
        ));
        assert!(!has_allowed_entitlements(PeerKind::App, true, None, false));
        assert!(!has_allowed_entitlements(
            PeerKind::App,
            true,
            Some(&dyld_env),
            true
        ));
        assert!(has_allowed_entitlements(
            PeerKind::App,
            true,
            Some(&debug_app),
            true
        ));
        assert!(has_allowed_entitlements(
            PeerKind::Helper,
            true,
            Some(&debug_helper),
            true
        ));
    }

    #[test]
    fn dynamic_signing_information_reports_code_status() {
        let mut self_code: *const c_void = ptr::null();
        assert_eq!(
            unsafe { SecCodeCopySelf(0, &mut self_code) },
            ERR_SEC_SUCCESS
        );
        let self_code = CfRef::from_create(self_code).unwrap();

        let mut info_ptr: *const c_void = ptr::null();
        assert_eq!(
            unsafe {
                SecCodeCopySigningInformation(
                    self_code.as_ptr(),
                    K_SEC_CS_DYNAMIC_INFORMATION,
                    &mut info_ptr,
                )
            },
            ERR_SEC_SUCCESS
        );
        let info = CfRef::from_create(info_ptr).unwrap();
        let status =
            cf_number_u32(unsafe { CFDictionaryGetValue(info.as_ptr(), kSecCodeInfoStatus) });
        assert!(
            matches!(status, Some(code) if code != 0),
            "expected non-zero kSecCodeInfoStatus, got {status:?}"
        );
    }

    #[test]
    fn self_entitlements_allow_debug_peer_is_fail_closed() {
        let release_app = vec![(
            "com.apple.security.cs.disable-library-validation".to_owned(),
            true,
        )];
        let false_task_allow = vec![("com.apple.security.get-task-allow".to_owned(), false)];
        let false_jit = vec![("com.apple.security.cs.allow-jit".to_owned(), false)];
        let unrelated = vec![(
            "com.apple.security.cs.allow-dyld-environment-variables".to_owned(),
            true,
        )];
        let debug_helper = vec![("com.apple.security.get-task-allow".to_owned(), true)];
        let profile_app = vec![
            ("com.apple.security.cs.allow-jit".to_owned(), true),
            (
                "com.apple.security.cs.disable-library-validation".to_owned(),
                true,
            ),
        ];
        let debug_app = vec![
            ("com.apple.security.get-task-allow".to_owned(), true),
            ("com.apple.security.cs.allow-jit".to_owned(), true),
            (
                "com.apple.security.cs.disable-library-validation".to_owned(),
                true,
            ),
        ];

        assert!(!self_entitlements_allow_debug_peer(None));
        assert!(!self_entitlements_allow_debug_peer(Some(&[])));
        assert!(!self_entitlements_allow_debug_peer(Some(&release_app)));
        assert!(!self_entitlements_allow_debug_peer(Some(&false_task_allow)));
        assert!(!self_entitlements_allow_debug_peer(Some(&false_jit)));
        assert!(!self_entitlements_allow_debug_peer(Some(&unrelated)));
        assert!(self_entitlements_allow_debug_peer(Some(&debug_helper)));
        assert!(self_entitlements_allow_debug_peer(Some(&profile_app)));
        assert!(self_entitlements_allow_debug_peer(Some(&debug_app)));
    }

    #[test]
    fn empty_entitlements_dict_returns_empty_vec() {
        let empty = CfRef::from_create(unsafe {
            CFDictionaryCreate(
                ptr::null(),
                ptr::null(),
                ptr::null(),
                0,
                &kCFTypeDictionaryKeyCallBacks,
                &kCFTypeDictionaryValueCallBacks,
            )
        })
        .unwrap();
        assert_eq!(cf_entitlements_dict(empty.as_ptr()), Some(Vec::new()));
    }
}
