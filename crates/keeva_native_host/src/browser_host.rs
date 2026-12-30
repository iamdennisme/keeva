//! Extensible browser Native Messaging host registration interface.
//!
//! Currently ships only `BrowserKind::Chrome` (`ChromeRegistrar`). Additional
//! Chromium-family browsers can implement `BrowserHostRegistrar` and register
//! with `BrowserHostRegistry` without changing callers.

use std::fs::{self, File};
use std::io::Write;
use std::path::{Component, Path, PathBuf};

use keeva_platform::FileError;

#[cfg(any(target_os = "macos", test))]
use crate::protocol::HELPER_BINARY_NAME_UNIX;

pub const DEFAULT_APP_NAME: &str = "Keeva";
pub const DEFAULT_HOST_ID: &str = "tech.taicheng.keeva";
pub const DEFAULT_CHROME_ORIGIN: &str = "chrome-extension://ilbggiplepcnckedpafmnenhdgjobpab/";
pub const DEFAULT_FIREFOX_EXTENSION_ID: &str = "keeva@taicheng.tech";
pub const CHROME_WINDOWS_REGISTRY_SUBKEY: &str =
    "Software\\Google\\Chrome\\NativeMessagingHosts\\tech.taicheng.keeva";
pub const EDGE_WINDOWS_REGISTRY_SUBKEY: &str =
    "Software\\Microsoft\\Edge\\NativeMessagingHosts\\tech.taicheng.keeva";
pub const FIREFOX_WINDOWS_REGISTRY_SUBKEY: &str =
    "Software\\Mozilla\\NativeMessagingHosts\\tech.taicheng.keeva";
const MAX_MANIFEST_BYTES: u64 = 64 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum BrowserKind {
    Chrome,
    Edge,
    Firefox,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HostRegistrationTarget {
    pub host_id: String,
    pub app_name: String,
    pub allowed_origin: String,
    pub helper_path: PathBuf,
}

impl HostRegistrationTarget {
    pub fn default_for_helper(helper_path: PathBuf) -> Self {
        Self {
            host_id: DEFAULT_HOST_ID.to_owned(),
            app_name: DEFAULT_APP_NAME.to_owned(),
            allowed_origin: DEFAULT_CHROME_ORIGIN.to_owned(),
            helper_path,
        }
    }
}

pub trait BrowserHostRegistrar: Send + Sync {
    fn browser(&self) -> BrowserKind;
    fn register(&self, target: &HostRegistrationTarget) -> Result<(), FileError>;
    fn unregister(&self, host_id: &str) -> Result<(), FileError>;
}

pub struct BrowserHostRegistry {
    registrars: Vec<Box<dyn BrowserHostRegistrar>>,
}

impl BrowserHostRegistry {
    pub fn new(registrars: Vec<Box<dyn BrowserHostRegistrar>>) -> Self {
        Self { registrars }
    }

    pub fn default_desktop() -> Self {
        let mut registrars: Vec<Box<dyn BrowserHostRegistrar>> = Vec::new();
        if let Some(chrome) = ChromeRegistrar::system_default() {
            registrars.push(Box::new(chrome));
        }
        if let Some(edge) = EdgeRegistrar::system_default() {
            registrars.push(Box::new(edge));
        }
        if let Some(firefox) = FirefoxRegistrar::system_default() {
            registrars.push(Box::new(firefox));
        }
        Self { registrars }
    }

    pub fn registrars(&self) -> &[Box<dyn BrowserHostRegistrar>] {
        &self.registrars
    }

    pub fn register_all(&self, target: &HostRegistrationTarget) -> Result<(), FileError> {
        validate_host_id(&target.host_id)?;
        let helper_str = target
            .helper_path
            .to_str()
            .ok_or(FileError::InvalidReference)?;
        validate_helper_path(helper_str)?;
        let mut first_err: Option<FileError> = None;
        for registrar in &self.registrars {
            if let Err(err) = registrar.register(target)
                && first_err.is_none()
            {
                first_err = Some(err);
            }
        }
        match first_err {
            Some(err) => Err(err),
            None => Ok(()),
        }
    }

    pub fn unregister_all(&self, host_id: &str) -> Result<(), FileError> {
        validate_host_id(host_id)?;
        let mut first_err: Option<FileError> = None;
        for registrar in &self.registrars {
            if let Err(err) = registrar.unregister(host_id)
                && first_err.is_none()
            {
                first_err = Some(err);
            }
        }
        match first_err {
            Some(err) => Err(err),
            None => Ok(()),
        }
    }
}

pub fn validate_host_id(host_id: &str) -> Result<(), FileError> {
    if host_id.is_empty()
        || host_id.len() > 128
        || host_id.starts_with('.')
        || host_id.ends_with('.')
        || !host_id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
    {
        return Err(FileError::InvalidReference);
    }
    Ok(())
}

pub fn validate_helper_path(path_str: &str) -> Result<(), FileError> {
    if path_str.is_empty() || path_str.chars().any(char::is_control) {
        return Err(FileError::InvalidReference);
    }
    let bytes = path_str.as_bytes();
    let is_posix_abs = path_str.starts_with('/') && !path_str.starts_with("//");
    let is_windows_abs = bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'\\' || bytes[2] == b'/');
    if !is_posix_abs && !is_windows_abs {
        return Err(FileError::InvalidReference);
    }
    for segment in path_str.split(['/', '\\']) {
        if segment == ".." || segment == "." {
            return Err(FileError::InvalidReference);
        }
    }
    if cfg!(target_os = "macos")
        && (path_str.starts_with("/Volumes/") || path_str.contains("/AppTranslocation/"))
    {
        return Err(FileError::InvalidReference);
    }
    Ok(())
}

pub fn build_manifest_json(target: &HostRegistrationTarget) -> Result<String, FileError> {
    validate_host_id(&target.host_id)?;
    let helper_str = target
        .helper_path
        .to_str()
        .ok_or(FileError::InvalidReference)?;
    validate_helper_path(helper_str)?;
    let value = serde_json::json!({
        "name": target.host_id,
        "description": target.app_name,
        "path": helper_str,
        "type": "stdio",
        "allowed_origins": [target.allowed_origin],
    });
    let mut text = serde_json::to_string_pretty(&value).map_err(|_| FileError::Io)?;
    text.push('\n');
    Ok(text)
}

pub fn build_firefox_manifest_json(
    target: &HostRegistrationTarget,
    allowed_extension_id: &str,
) -> Result<String, FileError> {
    validate_host_id(&target.host_id)?;
    let helper_str = target
        .helper_path
        .to_str()
        .ok_or(FileError::InvalidReference)?;
    validate_helper_path(helper_str)?;
    if allowed_extension_id.is_empty() || allowed_extension_id.chars().any(char::is_control) {
        return Err(FileError::InvalidReference);
    }
    let value = serde_json::json!({
        "name": target.host_id,
        "description": target.app_name,
        "path": helper_str,
        "type": "stdio",
        "allowed_extensions": [allowed_extension_id],
    });
    let mut text = serde_json::to_string_pretty(&value).map_err(|_| FileError::Io)?;
    text.push('\n');
    Ok(text)
}

fn ensure_no_symlink_in_ancestors(path: &Path, base_root: &Path) -> Result<(), FileError> {
    if !path.starts_with(base_root) {
        return Err(FileError::PermissionDenied);
    }
    let relative = path
        .strip_prefix(base_root)
        .map_err(|_| FileError::PermissionDenied)?;
    let mut current = base_root.to_path_buf();
    for component in relative.components() {
        match component {
            Component::Normal(part) => {
                current.push(part);
                match fs::symlink_metadata(&current) {
                    Ok(meta) => {
                        if meta.file_type().is_symlink() {
                            return Err(FileError::PermissionDenied);
                        }
                    }
                    Err(err) if err.kind() == std::io::ErrorKind::NotFound => break,
                    Err(_) => return Err(FileError::Io),
                }
            }
            _ => return Err(FileError::InvalidReference),
        }
    }
    Ok(())
}

fn ensure_directory_no_symlink(dir: &Path, base_root: &Path) -> Result<(), FileError> {
    ensure_no_symlink_in_ancestors(dir, base_root)?;
    fs::create_dir_all(dir).map_err(|err| match err.kind() {
        std::io::ErrorKind::PermissionDenied => FileError::PermissionDenied,
        _ => FileError::Io,
    })?;
    let meta = fs::symlink_metadata(dir).map_err(|_| FileError::Io)?;
    if meta.file_type().is_symlink() || !meta.is_dir() {
        return Err(FileError::PermissionDenied);
    }
    Ok(())
}

pub fn write_manifest_atomic(
    manifest_path: &Path,
    base_root: &Path,
    target: &HostRegistrationTarget,
) -> Result<(), FileError> {
    let json_text = build_manifest_json(target)?;
    write_manifest_text_atomic(manifest_path, base_root, &json_text)
}

pub fn write_firefox_manifest_atomic(
    manifest_path: &Path,
    base_root: &Path,
    target: &HostRegistrationTarget,
    allowed_extension_id: &str,
) -> Result<(), FileError> {
    let json_text = build_firefox_manifest_json(target, allowed_extension_id)?;
    write_manifest_text_atomic(manifest_path, base_root, &json_text)
}

fn write_manifest_text_atomic(
    manifest_path: &Path,
    base_root: &Path,
    json_text: &str,
) -> Result<(), FileError> {
    let parent = manifest_path.parent().ok_or(FileError::InvalidReference)?;
    ensure_directory_no_symlink(parent, base_root)?;
    if let Ok(meta) = fs::symlink_metadata(manifest_path)
        && meta.file_type().is_symlink()
    {
        return Err(FileError::PermissionDenied);
    }
    let file_name = manifest_path
        .file_name()
        .and_then(|n| n.to_str())
        .ok_or(FileError::InvalidReference)?;
    let tmp_path = parent.join(format!(".{file_name}.{}.tmp", std::process::id()));
    let write_res = (|| -> Result<(), FileError> {
        let mut file = File::create(&tmp_path).map_err(|err| match err.kind() {
            std::io::ErrorKind::PermissionDenied => FileError::PermissionDenied,
            _ => FileError::Io,
        })?;
        file.write_all(json_text.as_bytes())
            .map_err(|_| FileError::Io)?;
        file.sync_all().map_err(|_| FileError::Io)?;
        drop(file);
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(&tmp_path, fs::Permissions::from_mode(0o644));
        }
        fs::rename(&tmp_path, manifest_path).map_err(|err| match err.kind() {
            std::io::ErrorKind::PermissionDenied => FileError::PermissionDenied,
            _ => FileError::Io,
        })?;
        Ok(())
    })();
    if write_res.is_err() {
        let _ = fs::remove_file(&tmp_path);
    }
    write_res
}

pub fn remove_owned_manifest(
    manifest_path: &Path,
    base_root: &Path,
    host_id: &str,
) -> Result<(), FileError> {
    validate_host_id(host_id)?;
    ensure_no_symlink_in_ancestors(manifest_path, base_root)?;
    let meta = match fs::symlink_metadata(manifest_path) {
        Ok(m) => m,
        Err(err) if err.kind() == std::io::ErrorKind::NotFound => return Ok(()),
        Err(_) => return Err(FileError::Io),
    };
    if meta.file_type().is_symlink() || !meta.is_file() || meta.len() > MAX_MANIFEST_BYTES {
        return Ok(());
    }
    let raw = match fs::read_to_string(manifest_path) {
        Ok(s) => s,
        Err(_) => return Ok(()),
    };
    let parsed: serde_json::Value = match serde_json::from_str(&raw) {
        Ok(v) => v,
        Err(_) => return Ok(()),
    };
    let name_ok = parsed.get("name").and_then(serde_json::Value::as_str) == Some(host_id);
    let helper_ok = parsed
        .get("path")
        .and_then(serde_json::Value::as_str)
        .is_some_and(|p| {
            validate_helper_path(p).is_ok()
                && (p.ends_with("/KeevaNativeMessagingHost")
                    || p.ends_with("\\KeevaNativeMessagingHost.exe")
                    || p.ends_with("/KeevaNativeMessagingHost.exe"))
        });
    if name_ok && helper_ok {
        match fs::remove_file(manifest_path) {
            Ok(()) => Ok(()),
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(err) if err.kind() == std::io::ErrorKind::PermissionDenied => {
                Err(FileError::PermissionDenied)
            }
            Err(_) => Err(FileError::Io),
        }
    } else {
        Ok(())
    }
}

#[cfg(target_os = "macos")]
pub fn resolve_current_macos_helper() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    resolve_macos_helper_from_exe(&exe)
}

#[cfg(any(target_os = "macos", test))]
pub fn resolve_macos_helper_from_exe(exe: &Path) -> Option<PathBuf> {
    let exe_str = exe.to_str()?;
    if exe_str.starts_with("/Volumes/") || exe_str.contains("/AppTranslocation/") {
        return None;
    }
    if exe.file_name()?.to_str()? != DEFAULT_APP_NAME {
        return None;
    }
    let macos_dir = exe.parent()?;
    if macos_dir.file_name()?.to_str()? != "MacOS" {
        return None;
    }
    let contents_dir = macos_dir.parent()?;
    if contents_dir.file_name()?.to_str()? != "Contents" {
        return None;
    }
    let app_bundle = contents_dir.parent()?;
    if app_bundle.extension()?.to_str()? != "app" {
        return None;
    }
    Some(contents_dir.join("Helpers").join(HELPER_BINARY_NAME_UNIX))
}

#[cfg(any(target_os = "macos", target_os = "linux"))]
fn current_user_home() -> Option<PathBuf> {
    let pw = unsafe { libc::getpwuid(libc::getuid()) };
    if !pw.is_null() && !unsafe { (*pw).pw_dir }.is_null() {
        let dir = unsafe { std::ffi::CStr::from_ptr((*pw).pw_dir) };
        if let Ok(text) = dir.to_str()
            && !text.is_empty()
        {
            return Some(PathBuf::from(text));
        }
    }
    std::env::var_os("HOME").map(PathBuf::from)
}

pub struct ChromeRegistrar {
    base_root: PathBuf,
    manifest_dir: PathBuf,
    #[cfg(target_os = "windows")]
    registry_all_users: Option<bool>,
}

impl ChromeRegistrar {
    pub fn with_manifest_dir(base_root: PathBuf, manifest_dir: PathBuf) -> Self {
        Self {
            base_root,
            manifest_dir,
            #[cfg(target_os = "windows")]
            registry_all_users: None,
        }
    }

    #[cfg(target_os = "windows")]
    pub fn for_windows_install(install_dir: PathBuf, all_users: bool) -> Self {
        Self {
            base_root: install_dir.clone(),
            manifest_dir: install_dir,
            registry_all_users: Some(all_users),
        }
    }

    pub fn system_default() -> Option<Self> {
        #[cfg(target_os = "macos")]
        {
            let home = current_user_home()?;
            let manifest_dir = home
                .join("Library")
                .join("Application Support")
                .join("Google")
                .join("Chrome")
                .join("NativeMessagingHosts");
            Some(Self::with_manifest_dir(home, manifest_dir))
        }
        #[cfg(target_os = "linux")]
        {
            let home = current_user_home()?;
            let manifest_dir = home
                .join(".config")
                .join("google-chrome")
                .join("NativeMessagingHosts");
            Some(Self::with_manifest_dir(home, manifest_dir))
        }
        #[cfg(target_os = "windows")]
        {
            None
        }
        #[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
        {
            None
        }
    }

    pub fn manifest_path(&self, host_id: &str) -> PathBuf {
        self.manifest_dir.join(format!("{host_id}.json"))
    }
}

impl BrowserHostRegistrar for ChromeRegistrar {
    fn browser(&self) -> BrowserKind {
        BrowserKind::Chrome
    }

    fn register(&self, target: &HostRegistrationTarget) -> Result<(), FileError> {
        let manifest_path = self.manifest_path(&target.host_id);
        write_manifest_atomic(&manifest_path, &self.base_root, target)?;
        #[cfg(target_os = "windows")]
        if let Some(all_users) = self.registry_all_users {
            windows_registry::write_default_string(
                all_users,
                &format!(
                    "Software\\Google\\Chrome\\NativeMessagingHosts\\{}",
                    target.host_id
                ),
                manifest_path.to_str().ok_or(FileError::InvalidReference)?,
            )?;
        }
        Ok(())
    }

    fn unregister(&self, host_id: &str) -> Result<(), FileError> {
        let manifest_path = self.manifest_path(host_id);
        remove_owned_manifest(&manifest_path, &self.base_root, host_id)?;
        #[cfg(target_os = "windows")]
        if let Some(all_users) = self.registry_all_users {
            windows_registry::delete_key(
                all_users,
                &format!("Software\\Google\\Chrome\\NativeMessagingHosts\\{host_id}"),
            )?;
        }
        Ok(())
    }
}

pub struct EdgeRegistrar {
    base_root: PathBuf,
    manifest_dir: PathBuf,
    #[cfg(target_os = "windows")]
    registry_all_users: Option<bool>,
}

impl EdgeRegistrar {
    pub fn with_manifest_dir(base_root: PathBuf, manifest_dir: PathBuf) -> Self {
        Self {
            base_root,
            manifest_dir,
            #[cfg(target_os = "windows")]
            registry_all_users: None,
        }
    }

    #[cfg(target_os = "windows")]
    pub fn for_windows_install(install_dir: PathBuf, all_users: bool) -> Self {
        Self {
            base_root: install_dir.clone(),
            manifest_dir: install_dir,
            registry_all_users: Some(all_users),
        }
    }

    pub fn system_default() -> Option<Self> {
        #[cfg(target_os = "macos")]
        {
            let home = current_user_home()?;
            let manifest_dir = home
                .join("Library")
                .join("Application Support")
                .join("Microsoft Edge")
                .join("NativeMessagingHosts");
            Some(Self::with_manifest_dir(home, manifest_dir))
        }
        #[cfg(target_os = "linux")]
        {
            let home = current_user_home()?;
            let manifest_dir = home
                .join(".config")
                .join("microsoft-edge")
                .join("NativeMessagingHosts");
            Some(Self::with_manifest_dir(home, manifest_dir))
        }
        #[cfg(not(any(target_os = "macos", target_os = "linux")))]
        {
            None
        }
    }

    pub fn manifest_path(&self, host_id: &str) -> PathBuf {
        self.manifest_dir.join(format!("{host_id}.json"))
    }
}

impl BrowserHostRegistrar for EdgeRegistrar {
    fn browser(&self) -> BrowserKind {
        BrowserKind::Edge
    }

    fn register(&self, target: &HostRegistrationTarget) -> Result<(), FileError> {
        let manifest_path = self.manifest_path(&target.host_id);
        write_manifest_atomic(&manifest_path, &self.base_root, target)?;
        #[cfg(target_os = "windows")]
        if let Some(all_users) = self.registry_all_users {
            windows_registry::write_default_string(
                all_users,
                &format!(
                    "Software\\Microsoft\\Edge\\NativeMessagingHosts\\{}",
                    target.host_id
                ),
                manifest_path.to_str().ok_or(FileError::InvalidReference)?,
            )?;
        }
        Ok(())
    }

    fn unregister(&self, host_id: &str) -> Result<(), FileError> {
        let manifest_path = self.manifest_path(host_id);
        remove_owned_manifest(&manifest_path, &self.base_root, host_id)?;
        #[cfg(target_os = "windows")]
        if let Some(all_users) = self.registry_all_users {
            windows_registry::delete_key(
                all_users,
                &format!("Software\\Microsoft\\Edge\\NativeMessagingHosts\\{host_id}"),
            )?;
        }
        Ok(())
    }
}

pub struct FirefoxRegistrar {
    base_root: PathBuf,
    manifest_dir: PathBuf,
    extension_id: String,
    manifest_filename_override: Option<String>,
    #[cfg(target_os = "windows")]
    registry_all_users: Option<bool>,
}

impl FirefoxRegistrar {
    pub fn with_manifest_dir(base_root: PathBuf, manifest_dir: PathBuf) -> Self {
        Self {
            base_root,
            manifest_dir,
            extension_id: DEFAULT_FIREFOX_EXTENSION_ID.to_owned(),
            manifest_filename_override: None,
            #[cfg(target_os = "windows")]
            registry_all_users: None,
        }
    }

    #[cfg(target_os = "windows")]
    pub fn for_windows_install(install_dir: PathBuf, all_users: bool) -> Self {
        Self {
            base_root: install_dir.clone(),
            manifest_dir: install_dir,
            extension_id: DEFAULT_FIREFOX_EXTENSION_ID.to_owned(),
            manifest_filename_override: Some(format!("{DEFAULT_HOST_ID}.firefox.json")),
            registry_all_users: Some(all_users),
        }
    }

    pub fn system_default() -> Option<Self> {
        #[cfg(target_os = "macos")]
        {
            let home = current_user_home()?;
            let manifest_dir = home
                .join("Library")
                .join("Application Support")
                .join("Mozilla")
                .join("NativeMessagingHosts");
            Some(Self::with_manifest_dir(home, manifest_dir))
        }
        #[cfg(target_os = "linux")]
        {
            let home = current_user_home()?;
            let manifest_dir = home.join(".mozilla").join("native-messaging-hosts");
            Some(Self::with_manifest_dir(home, manifest_dir))
        }
        #[cfg(not(any(target_os = "macos", target_os = "linux")))]
        {
            None
        }
    }

    pub fn manifest_path(&self, host_id: &str) -> PathBuf {
        if let Some(name) = &self.manifest_filename_override {
            self.manifest_dir.join(name)
        } else {
            self.manifest_dir.join(format!("{host_id}.json"))
        }
    }
}

impl BrowserHostRegistrar for FirefoxRegistrar {
    fn browser(&self) -> BrowserKind {
        BrowserKind::Firefox
    }

    fn register(&self, target: &HostRegistrationTarget) -> Result<(), FileError> {
        let manifest_path = self.manifest_path(&target.host_id);
        write_firefox_manifest_atomic(&manifest_path, &self.base_root, target, &self.extension_id)?;
        #[cfg(target_os = "windows")]
        if let Some(all_users) = self.registry_all_users {
            windows_registry::write_default_string(
                all_users,
                &format!(
                    "Software\\Mozilla\\NativeMessagingHosts\\{}",
                    target.host_id
                ),
                manifest_path.to_str().ok_or(FileError::InvalidReference)?,
            )?;
        }
        Ok(())
    }

    fn unregister(&self, host_id: &str) -> Result<(), FileError> {
        let manifest_path = self.manifest_path(host_id);
        remove_owned_manifest(&manifest_path, &self.base_root, host_id)?;
        #[cfg(target_os = "windows")]
        if let Some(all_users) = self.registry_all_users {
            windows_registry::delete_key(
                all_users,
                &format!("Software\\Mozilla\\NativeMessagingHosts\\{host_id}"),
            )?;
        }
        Ok(())
    }
}

#[cfg(target_os = "windows")]
mod windows_registry {
    use std::ffi::c_void;
    use std::ptr;

    use keeva_platform::FileError;

    type HKey = *mut c_void;
    type LStatus = i32;
    type Dword = u32;

    const HKEY_CURRENT_USER: HKey = 0x8000_0001usize as HKey;
    const HKEY_LOCAL_MACHINE: HKey = 0x8000_0002usize as HKey;
    const KEY_WRITE: Dword = 0x0002_0006;
    const KEY_WOW64_64KEY: Dword = 0x0100;
    const REG_SZ: Dword = 1;
    const ERROR_SUCCESS: LStatus = 0;
    const ERROR_FILE_NOT_FOUND: LStatus = 2;

    #[link(name = "advapi32")]
    unsafe extern "system" {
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
        fn RegSetValueExW(
            key: HKey,
            value_name: *const u16,
            reserved: Dword,
            value_type: Dword,
            data: *const u8,
            cb_data: Dword,
        ) -> LStatus;
        fn RegDeleteKeyExW(key: HKey, subkey: *const u16, sam: Dword, reserved: Dword) -> LStatus;
        fn RegCloseKey(key: HKey) -> LStatus;
    }

    fn wide_null(text: &str) -> Vec<u16> {
        text.encode_utf16().chain(std::iter::once(0)).collect()
    }

    pub fn write_default_string(
        all_users: bool,
        subkey: &str,
        value: &str,
    ) -> Result<(), FileError> {
        let root = if all_users {
            HKEY_LOCAL_MACHINE
        } else {
            HKEY_CURRENT_USER
        };
        let subkey_w = wide_null(subkey);
        let value_w = wide_null(value);
        let mut handle: HKey = ptr::null_mut();
        let status = unsafe {
            RegCreateKeyExW(
                root,
                subkey_w.as_ptr(),
                0,
                ptr::null_mut(),
                0,
                KEY_WRITE | KEY_WOW64_64KEY,
                ptr::null(),
                &mut handle,
                ptr::null_mut(),
            )
        };
        if status != ERROR_SUCCESS {
            return Err(FileError::PermissionDenied);
        }
        let byte_len = (value_w.len() * std::mem::size_of::<u16>()) as Dword;
        let set_status = unsafe {
            RegSetValueExW(
                handle,
                ptr::null(),
                0,
                REG_SZ,
                value_w.as_ptr().cast::<u8>(),
                byte_len,
            )
        };
        unsafe { RegCloseKey(handle) };
        if set_status != ERROR_SUCCESS {
            Err(FileError::Io)
        } else {
            Ok(())
        }
    }

    pub fn delete_key(all_users: bool, subkey: &str) -> Result<(), FileError> {
        let root = if all_users {
            HKEY_LOCAL_MACHINE
        } else {
            HKEY_CURRENT_USER
        };
        let subkey_w = wide_null(subkey);
        let status = unsafe { RegDeleteKeyExW(root, subkey_w.as_ptr(), KEY_WOW64_64KEY, 0) };
        if status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND {
            Ok(())
        } else {
            Err(FileError::Io)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};

    #[test]
    fn manifest_json_matches_contract_and_validates_paths() {
        let helper =
            PathBuf::from("/Applications/Keeva.app/Contents/Helpers/KeevaNativeMessagingHost");
        let target = HostRegistrationTarget::default_for_helper(helper.clone());
        let text = build_manifest_json(&target).unwrap();
        let parsed: serde_json::Value = serde_json::from_str(&text).unwrap();
        assert_eq!(
            parsed,
            serde_json::json!({
                "name": DEFAULT_HOST_ID,
                "description": DEFAULT_APP_NAME,
                "path": helper.to_str().unwrap(),
                "type": "stdio",
                "allowed_origins": [DEFAULT_CHROME_ORIGIN],
            })
        );

        for invalid in [
            "",
            "relative/helper",
            "//server/share/KeevaNativeMessagingHost",
            "/Applications/../KeevaNativeMessagingHost",
            "/Applications/./KeevaNativeMessagingHost",
            "/Applications/bad\nname",
            "C:relative.exe",
        ] {
            assert_eq!(
                validate_helper_path(invalid),
                Err(FileError::InvalidReference),
                "expected rejection for {invalid:?}"
            );
        }
    }

    #[test]
    fn chrome_registrar_writes_verifies_ownership_and_rejects_symlinks() {
        let temp = tempfile::tempdir().unwrap();
        let base = temp.path().to_path_buf();
        let dir = base.join("Google/Chrome/NativeMessagingHosts");
        let registrar = ChromeRegistrar::with_manifest_dir(base.clone(), dir.clone());
        let helper =
            PathBuf::from("/Applications/Keeva.app/Contents/Helpers/KeevaNativeMessagingHost");
        let target = HostRegistrationTarget::default_for_helper(helper);

        registrar.register(&target).unwrap();
        let manifest = registrar.manifest_path(DEFAULT_HOST_ID);
        assert!(manifest.is_file());

        // Preserves unrelated host manifests with different name and helper.
        let foreign = dir.join("other.host.json");
        let foreign_content = r#"{"name":"other.host","path":"/Applications/Other.app/Contents/Helpers/OtherHelper"}"#;
        fs::write(&foreign, foreign_content).unwrap();
        registrar.unregister("other.host").unwrap();
        let _ = fs::read_to_string(&foreign).unwrap();

        // Removes own manifest idempotently.
        registrar.unregister(DEFAULT_HOST_ID).unwrap();
        assert!(!manifest.exists());
        registrar.unregister(DEFAULT_HOST_ID).unwrap();

        // Preserves foreign content written to our filename.
        fs::write(
            &manifest,
            r#"{"name":"third.party","path":"/Applications/Other/helper"}"#,
        )
        .unwrap();
        registrar.unregister(DEFAULT_HOST_ID).unwrap();
        assert!(manifest.exists());

        #[cfg(unix)]
        {
            let outside = tempfile::tempdir().unwrap();
            let linked_dir = base.join("LinkedHosts");
            std::os::unix::fs::symlink(outside.path(), &linked_dir).unwrap();
            let symlink_registrar = ChromeRegistrar::with_manifest_dir(base, linked_dir);
            assert_eq!(
                symlink_registrar.register(&target),
                Err(FileError::PermissionDenied)
            );
        }
    }

    #[test]
    fn registry_supports_plugging_additional_registrars() {
        struct RecordingRegistrar {
            calls: Arc<Mutex<Vec<String>>>,
        }

        impl BrowserHostRegistrar for RecordingRegistrar {
            fn browser(&self) -> BrowserKind {
                BrowserKind::Chrome
            }

            fn register(&self, target: &HostRegistrationTarget) -> Result<(), FileError> {
                self.calls
                    .lock()
                    .unwrap()
                    .push(format!("reg:{}", target.host_id));
                Ok(())
            }

            fn unregister(&self, host_id: &str) -> Result<(), FileError> {
                self.calls.lock().unwrap().push(format!("unreg:{host_id}"));
                Ok(())
            }
        }

        let calls = Arc::new(Mutex::new(Vec::new()));
        let registry = BrowserHostRegistry::new(vec![Box::new(RecordingRegistrar {
            calls: Arc::clone(&calls),
        })]);
        let target = HostRegistrationTarget::default_for_helper(PathBuf::from(
            "/Applications/Keeva.app/Contents/Helpers/KeevaNativeMessagingHost",
        ));
        registry.register_all(&target).unwrap();
        registry.unregister_all(DEFAULT_HOST_ID).unwrap();
        assert_eq!(
            *calls.lock().unwrap(),
            vec![
                format!("reg:{DEFAULT_HOST_ID}"),
                format!("unreg:{DEFAULT_HOST_ID}"),
            ]
        );
    }

    #[test]
    fn macos_helper_resolution_rejects_non_bundle_and_dmg_paths() {
        assert_eq!(
            resolve_macos_helper_from_exe(Path::new(
                "/Applications/Keeva.app/Contents/MacOS/Keeva"
            )),
            Some(PathBuf::from(
                "/Applications/Keeva.app/Contents/Helpers/KeevaNativeMessagingHost"
            ))
        );
        assert_eq!(
            resolve_macos_helper_from_exe(Path::new("/tmp/test_runner")),
            None
        );
        #[cfg(target_os = "macos")]
        {
            assert_eq!(
                resolve_macos_helper_from_exe(Path::new(
                    "/Volumes/Keeva/Keeva.app/Contents/MacOS/Keeva"
                )),
                None
            );
            assert_eq!(
                resolve_macos_helper_from_exe(Path::new(
                    "/private/var/folders/xx/T/AppTranslocation/1234/d/Keeva.app/Contents/MacOS/Keeva"
                )),
                None
            );
        }
    }

    #[test]
    fn edge_and_firefox_registrars_write_browser_specific_manifests() {
        let temp = tempfile::tempdir().unwrap();
        let base = temp.path().to_path_buf();
        let helper =
            PathBuf::from("/Applications/Keeva.app/Contents/Helpers/KeevaNativeMessagingHost");
        let target = HostRegistrationTarget::default_for_helper(helper.clone());

        let edge_dir = base.join("Microsoft Edge/NativeMessagingHosts");
        let edge = EdgeRegistrar::with_manifest_dir(base.clone(), edge_dir);
        assert_eq!(edge.browser(), BrowserKind::Edge);
        edge.register(&target).unwrap();
        let edge_json: serde_json::Value =
            serde_json::from_str(&fs::read_to_string(edge.manifest_path(DEFAULT_HOST_ID)).unwrap())
                .unwrap();
        assert_eq!(
            edge_json["allowed_origins"],
            serde_json::json!([DEFAULT_CHROME_ORIGIN])
        );
        assert!(edge_json.get("allowed_extensions").is_none());
        edge.unregister(DEFAULT_HOST_ID).unwrap();
        assert!(!edge.manifest_path(DEFAULT_HOST_ID).exists());

        let ff_dir = base.join("Mozilla/NativeMessagingHosts");
        let firefox = FirefoxRegistrar::with_manifest_dir(base, ff_dir);
        assert_eq!(firefox.browser(), BrowserKind::Firefox);
        firefox.register(&target).unwrap();
        let ff_json: serde_json::Value = serde_json::from_str(
            &fs::read_to_string(firefox.manifest_path(DEFAULT_HOST_ID)).unwrap(),
        )
        .unwrap();
        assert_eq!(
            ff_json["allowed_extensions"],
            serde_json::json!([DEFAULT_FIREFOX_EXTENSION_ID])
        );
        assert!(ff_json.get("allowed_origins").is_none());
        firefox.unregister(DEFAULT_HOST_ID).unwrap();
        assert!(!firefox.manifest_path(DEFAULT_HOST_ID).exists());
    }

    #[test]
    fn shared_install_dir_registry_registers_and_unregisters_chrome_edge_and_firefox() {
        let temp = tempfile::tempdir().unwrap();
        let install_dir = temp.path().to_path_buf();
        let helper = install_dir.join("KeevaNativeMessagingHost.exe");
        let target = HostRegistrationTarget::default_for_helper(helper);

        let chrome = ChromeRegistrar::with_manifest_dir(install_dir.clone(), install_dir.clone());
        let edge = EdgeRegistrar::with_manifest_dir(install_dir.clone(), install_dir.clone());
        let firefox = FirefoxRegistrar {
            base_root: install_dir.clone(),
            manifest_dir: install_dir.clone(),
            extension_id: DEFAULT_FIREFOX_EXTENSION_ID.to_owned(),
            manifest_filename_override: Some(format!("{DEFAULT_HOST_ID}.firefox.json")),
            #[cfg(target_os = "windows")]
            registry_all_users: None,
        };
        let registry =
            BrowserHostRegistry::new(vec![Box::new(chrome), Box::new(edge), Box::new(firefox)]);

        registry.register_all(&target).unwrap();
        let chromium_manifest = install_dir.join(format!("{DEFAULT_HOST_ID}.json"));
        let firefox_manifest = install_dir.join(format!("{DEFAULT_HOST_ID}.firefox.json"));
        assert!(chromium_manifest.is_file());
        assert!(firefox_manifest.is_file());

        let chromium_json: serde_json::Value =
            serde_json::from_str(&fs::read_to_string(&chromium_manifest).unwrap()).unwrap();
        assert_eq!(
            chromium_json["allowed_origins"],
            serde_json::json!([DEFAULT_CHROME_ORIGIN])
        );
        let firefox_json: serde_json::Value =
            serde_json::from_str(&fs::read_to_string(&firefox_manifest).unwrap()).unwrap();
        assert_eq!(
            firefox_json["allowed_extensions"],
            serde_json::json!([DEFAULT_FIREFOX_EXTENSION_ID])
        );

        registry.unregister_all(DEFAULT_HOST_ID).unwrap();
        assert!(!chromium_manifest.exists());
        assert!(!firefox_manifest.exists());
    }
}
