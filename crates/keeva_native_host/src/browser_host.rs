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
#[cfg(any(target_os = "windows", test))]
use crate::protocol::HELPER_BINARY_NAME_WIN;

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
    const KEY_READ: Dword = 0x0002_0019;
    const KEY_WRITE: Dword = 0x0002_0006;
    const KEY_WOW64_64KEY: Dword = 0x0100;
    const REG_SZ: Dword = 1;
    const REG_EXPAND_SZ: Dword = 2;
    const ERROR_SUCCESS: LStatus = 0;
    const ERROR_FILE_NOT_FOUND: LStatus = 2;
    const ERROR_ACCESS_DENIED: LStatus = 5;
    const ERROR_MORE_DATA: LStatus = 234;

    #[link(name = "advapi32")]
    unsafe extern "system" {
        fn RegOpenKeyExW(
            key: HKey,
            subkey: *const u16,
            options: Dword,
            sam: Dword,
            result: *mut HKey,
        ) -> LStatus;
        fn RegQueryValueExW(
            key: HKey,
            value_name: *const u16,
            reserved: *mut Dword,
            value_type: *mut Dword,
            data: *mut u8,
            cb_data: *mut Dword,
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

    pub fn read_default_string(all_users: bool, subkey: &str) -> Result<Option<String>, FileError> {
        let root = if all_users {
            HKEY_LOCAL_MACHINE
        } else {
            HKEY_CURRENT_USER
        };
        let subkey_w = wide_null(subkey);
        let mut handle: HKey = ptr::null_mut();
        let status = unsafe {
            RegOpenKeyExW(
                root,
                subkey_w.as_ptr(),
                0,
                KEY_READ | KEY_WOW64_64KEY,
                &mut handle,
            )
        };
        if status == ERROR_FILE_NOT_FOUND {
            return Ok(None);
        }
        if status == ERROR_ACCESS_DENIED {
            return Err(FileError::PermissionDenied);
        }
        if status != ERROR_SUCCESS {
            return Err(FileError::Io);
        }

        let result = (|| -> Result<Option<String>, FileError> {
            let mut value_type: Dword = 0;
            let mut byte_len: Dword = 0;
            let probe = unsafe {
                RegQueryValueExW(
                    handle,
                    ptr::null(),
                    ptr::null_mut(),
                    &mut value_type,
                    ptr::null_mut(),
                    &mut byte_len,
                )
            };
            if probe == ERROR_FILE_NOT_FOUND {
                return Ok(None);
            }
            if probe != ERROR_SUCCESS && probe != ERROR_MORE_DATA {
                return Err(if probe == ERROR_ACCESS_DENIED {
                    FileError::PermissionDenied
                } else {
                    FileError::Io
                });
            }
            if (value_type != REG_SZ && value_type != REG_EXPAND_SZ) || byte_len == 0 {
                return Ok(None);
            }
            if byte_len as usize > 64 * 1024 {
                return Err(FileError::Io);
            }

            let mut buf = vec![0u8; byte_len as usize];
            let mut read_len = byte_len;
            let read_status = unsafe {
                RegQueryValueExW(
                    handle,
                    ptr::null(),
                    ptr::null_mut(),
                    &mut value_type,
                    buf.as_mut_ptr(),
                    &mut read_len,
                )
            };
            if read_status == ERROR_FILE_NOT_FOUND {
                return Ok(None);
            }
            if read_status != ERROR_SUCCESS {
                return Err(if read_status == ERROR_ACCESS_DENIED {
                    FileError::PermissionDenied
                } else {
                    FileError::Io
                });
            }
            if (value_type != REG_SZ && value_type != REG_EXPAND_SZ) || read_len == 0 {
                return Ok(None);
            }
            let slice = &buf[..(read_len as usize).min(buf.len())];
            let units: Vec<u16> = slice
                .as_chunks::<2>()
                .0
                .iter()
                .map(|c| u16::from_le_bytes(*c))
                .collect();
            let decoded = String::from_utf16_lossy(&units);
            let trimmed = decoded.trim_end_matches('\0');
            if trimmed.is_empty() {
                Ok(None)
            } else {
                Ok(Some(trimmed.to_owned()))
            }
        })();

        unsafe { RegCloseKey(handle) };
        result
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
        } else if status == ERROR_ACCESS_DENIED {
            Err(FileError::PermissionDenied)
        } else {
            Err(FileError::Io)
        }
    }
}

#[cfg(any(target_os = "windows", test))]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WindowsBrowserHostError {
    HelperMissing,
    PermissionDenied,
    Io,
}

#[cfg(any(target_os = "windows", test))]
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WindowsBrowserHostState {
    Registered,
    NotRegistered,
    Conflict { existing_dir: Option<String> },
    Failed(WindowsBrowserHostError),
}

#[cfg(any(target_os = "windows", test))]
pub trait WindowsRegistryStore: Send + Sync {
    fn read_default_string(
        &self,
        all_users: bool,
        subkey: &str,
    ) -> Result<Option<String>, FileError>;
    fn write_default_string(
        &self,
        all_users: bool,
        subkey: &str,
        value: &str,
    ) -> Result<(), FileError>;
    fn delete_key(&self, all_users: bool, subkey: &str) -> Result<(), FileError>;
}

#[cfg(target_os = "windows")]
pub struct SystemWindowsRegistry;

#[cfg(target_os = "windows")]
impl WindowsRegistryStore for SystemWindowsRegistry {
    fn read_default_string(
        &self,
        all_users: bool,
        subkey: &str,
    ) -> Result<Option<String>, FileError> {
        windows_registry::read_default_string(all_users, subkey)
    }

    fn write_default_string(
        &self,
        all_users: bool,
        subkey: &str,
        value: &str,
    ) -> Result<(), FileError> {
        windows_registry::write_default_string(all_users, subkey, value)
    }

    fn delete_key(&self, all_users: bool, subkey: &str) -> Result<(), FileError> {
        windows_registry::delete_key(all_users, subkey)
    }
}

#[cfg(any(target_os = "windows", test))]
struct WindowsBrowserSpec {
    subkey: &'static str,
    manifest_filename: &'static str,
    is_firefox: bool,
}

#[cfg(any(target_os = "windows", test))]
const WINDOWS_BROWSER_SPECS: [WindowsBrowserSpec; 3] = [
    WindowsBrowserSpec {
        subkey: CHROME_WINDOWS_REGISTRY_SUBKEY,
        manifest_filename: "tech.taicheng.keeva.json",
        is_firefox: false,
    },
    WindowsBrowserSpec {
        subkey: EDGE_WINDOWS_REGISTRY_SUBKEY,
        manifest_filename: "tech.taicheng.keeva.json",
        is_firefox: false,
    },
    WindowsBrowserSpec {
        subkey: FIREFOX_WINDOWS_REGISTRY_SUBKEY,
        manifest_filename: "tech.taicheng.keeva.firefox.json",
        is_firefox: true,
    },
];

#[cfg(any(target_os = "windows", test))]
fn strip_verbatim_prefix(raw: &str) -> String {
    if let Some(rest) = raw.strip_prefix(r"\\?\UNC\") {
        format!(r"\\{rest}")
    } else if let Some(rest) = raw.strip_prefix(r"\\?\") {
        rest.to_owned()
    } else {
        raw.to_owned()
    }
}

#[cfg(any(target_os = "windows", test))]
fn normalize_windows_path(path: &Path) -> String {
    let resolved = fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
    let text = strip_verbatim_prefix(&resolved.to_string_lossy());
    let slashed = text.replace('/', "\\");
    let trimmed = slashed.trim_end_matches('\\');
    trimmed.to_ascii_lowercase()
}

#[cfg(any(target_os = "windows", test))]
pub fn paths_match_windows(a: &Path, b: &Path) -> bool {
    normalize_windows_path(a) == normalize_windows_path(b)
}

#[cfg(any(target_os = "windows", test))]
fn display_clean_windows_path(path: &Path) -> String {
    let resolved = fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
    strip_verbatim_prefix(&resolved.to_string_lossy())
}

#[cfg(any(target_os = "windows", test))]
struct ManifestInspection {
    helper_path: PathBuf,
    allowed_id_current: bool,
}

#[cfg(any(target_os = "windows", test))]
fn inspect_manifest_file(manifest_path: &Path, is_firefox: bool) -> Option<ManifestInspection> {
    let meta = fs::symlink_metadata(manifest_path).ok()?;
    if meta.file_type().is_symlink() || !meta.is_file() || meta.len() > MAX_MANIFEST_BYTES {
        return None;
    }
    let raw = fs::read_to_string(manifest_path).ok()?;
    let parsed: serde_json::Value = serde_json::from_str(&raw).ok()?;
    if parsed.get("name").and_then(serde_json::Value::as_str) != Some(DEFAULT_HOST_ID) {
        return None;
    }
    let helper_str = parsed.get("path").and_then(serde_json::Value::as_str)?;
    if validate_helper_path(helper_str).is_err() {
        return None;
    }
    let helper_path = PathBuf::from(helper_str);
    if !helper_path.is_file() {
        return None;
    }
    let allowed_id_current = if is_firefox {
        parsed
            .get("allowed_extensions")
            .and_then(serde_json::Value::as_array)
            .is_some_and(|items| {
                items
                    .iter()
                    .any(|item| item.as_str() == Some(DEFAULT_FIREFOX_EXTENSION_ID))
            })
    } else {
        parsed
            .get("allowed_origins")
            .and_then(serde_json::Value::as_array)
            .is_some_and(|items| {
                items
                    .iter()
                    .any(|item| item.as_str() == Some(DEFAULT_CHROME_ORIGIN))
            })
    };
    Some(ManifestInspection {
        helper_path,
        allowed_id_current,
    })
}

#[cfg(any(target_os = "windows", test))]
fn map_file_error(err: FileError) -> WindowsBrowserHostError {
    match err {
        FileError::PermissionDenied => WindowsBrowserHostError::PermissionDenied,
        _ => WindowsBrowserHostError::Io,
    }
}

#[cfg(any(target_os = "windows", test))]
pub fn inspect_windows_portable_hosts(
    portable_dir: &Path,
    registry: &dyn WindowsRegistryStore,
) -> WindowsBrowserHostState {
    let expected_helper = portable_dir.join(HELPER_BINARY_NAME_WIN);
    if !expected_helper.is_file() {
        return WindowsBrowserHostState::Failed(WindowsBrowserHostError::HelperMissing);
    }

    let mut matched_count = 0usize;
    let mut conflict: Option<Option<String>> = None;

    for spec in &WINDOWS_BROWSER_SPECS {
        let hkcu = match registry.read_default_string(false, spec.subkey) {
            Ok(val) => val,
            Err(err) => return WindowsBrowserHostState::Failed(map_file_error(err)),
        };
        let hklm = match registry.read_default_string(true, spec.subkey) {
            Ok(val) => val,
            Err(err) => return WindowsBrowserHostState::Failed(map_file_error(err)),
        };
        let Some(raw_manifest_path) = hkcu.as_deref().or(hklm.as_deref()) else {
            continue;
        };
        let expected_manifest = portable_dir.join(spec.manifest_filename);
        let registered_manifest = Path::new(raw_manifest_path);
        let Some(info) = inspect_manifest_file(registered_manifest, spec.is_firefox) else {
            continue;
        };
        if paths_match_windows(registered_manifest, &expected_manifest)
            && paths_match_windows(&info.helper_path, &expected_helper)
            && info.allowed_id_current
        {
            matched_count += 1;
        } else if !paths_match_windows(&info.helper_path, &expected_helper) {
            let existing_dir = info.helper_path.parent().map(display_clean_windows_path);
            match &mut conflict {
                None => conflict = Some(existing_dir),
                Some(prev) if prev.is_none() && existing_dir.is_some() => *prev = existing_dir,
                Some(_) => {}
            }
        }
    }

    if let Some(existing_dir) = conflict {
        WindowsBrowserHostState::Conflict { existing_dir }
    } else if matched_count == WINDOWS_BROWSER_SPECS.len() {
        WindowsBrowserHostState::Registered
    } else {
        WindowsBrowserHostState::NotRegistered
    }
}

#[cfg(any(target_os = "windows", test))]
pub fn register_windows_portable_hosts(
    portable_dir: &Path,
    registry: &dyn WindowsRegistryStore,
) -> WindowsBrowserHostState {
    let expected_helper = portable_dir.join(HELPER_BINARY_NAME_WIN);
    if !expected_helper.is_file() {
        return WindowsBrowserHostState::Failed(WindowsBrowserHostError::HelperMissing);
    }

    let target = HostRegistrationTarget::default_for_helper(expected_helper);
    let chromium_manifest = portable_dir.join(format!("{DEFAULT_HOST_ID}.json"));
    let firefox_manifest = portable_dir.join(format!("{DEFAULT_HOST_ID}.firefox.json"));

    if let Err(err) = write_manifest_atomic(&chromium_manifest, portable_dir, &target) {
        return WindowsBrowserHostState::Failed(map_file_error(err));
    }
    if let Err(err) = write_firefox_manifest_atomic(
        &firefox_manifest,
        portable_dir,
        &target,
        DEFAULT_FIREFOX_EXTENSION_ID,
    ) {
        return WindowsBrowserHostState::Failed(map_file_error(err));
    }

    for spec in &WINDOWS_BROWSER_SPECS {
        let manifest_path = portable_dir.join(spec.manifest_filename);
        let Some(manifest_str) = manifest_path.to_str() else {
            return WindowsBrowserHostState::Failed(WindowsBrowserHostError::Io);
        };
        if let Err(err) = registry.write_default_string(false, spec.subkey, manifest_str) {
            return WindowsBrowserHostState::Failed(map_file_error(err));
        }
    }

    inspect_windows_portable_hosts(portable_dir, registry)
}

#[cfg(any(target_os = "windows", test))]
pub fn unregister_owned_windows_portable_hosts(
    portable_dir: &Path,
    registry: &dyn WindowsRegistryStore,
) -> WindowsBrowserHostState {
    for spec in &WINDOWS_BROWSER_SPECS {
        let expected_manifest = portable_dir.join(spec.manifest_filename);
        let hkcu = match registry.read_default_string(false, spec.subkey) {
            Ok(val) => val,
            Err(err) => return WindowsBrowserHostState::Failed(map_file_error(err)),
        };
        if let Some(val) = hkcu
            && paths_match_windows(Path::new(&val), &expected_manifest)
            && let Err(err) = registry.delete_key(false, spec.subkey)
        {
            return WindowsBrowserHostState::Failed(map_file_error(err));
        }
    }

    let chromium_manifest = portable_dir.join(format!("{DEFAULT_HOST_ID}.json"));
    let firefox_manifest = portable_dir.join(format!("{DEFAULT_HOST_ID}.firefox.json"));
    if let Err(err) = remove_owned_manifest(&chromium_manifest, portable_dir, DEFAULT_HOST_ID) {
        return WindowsBrowserHostState::Failed(map_file_error(err));
    }
    if let Err(err) = remove_owned_manifest(&firefox_manifest, portable_dir, DEFAULT_HOST_ID) {
        return WindowsBrowserHostState::Failed(map_file_error(err));
    }

    inspect_windows_portable_hosts(portable_dir, registry)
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

    #[derive(Default)]
    struct FakeWindowsRegistry {
        values: Mutex<std::collections::HashMap<(bool, String), String>>,
        fail_write: Option<FileError>,
    }

    impl FakeWindowsRegistry {
        fn get(&self, all_users: bool, subkey: &str) -> Option<String> {
            self.values
                .lock()
                .unwrap()
                .get(&(all_users, subkey.to_owned()))
                .cloned()
        }

        fn set(&self, all_users: bool, subkey: &str, value: &str) {
            self.values
                .lock()
                .unwrap()
                .insert((all_users, subkey.to_owned()), value.to_owned());
        }
    }

    impl WindowsRegistryStore for FakeWindowsRegistry {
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
            if let Some(err) = self.fail_write {
                return Err(err);
            }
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

    fn write_dummy_helper(dir: &Path) -> PathBuf {
        let helper = dir.join(HELPER_BINARY_NAME_WIN);
        fs::write(&helper, b"synthetic-helper").unwrap();
        helper
    }

    #[test]
    fn windows_portable_fresh_register_and_inspect() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        write_dummy_helper(dir);
        let reg = FakeWindowsRegistry::default();

        assert_eq!(
            inspect_windows_portable_hosts(dir, &reg),
            WindowsBrowserHostState::NotRegistered
        );
        assert_eq!(
            register_windows_portable_hosts(dir, &reg),
            WindowsBrowserHostState::Registered
        );
        assert!(dir.join("tech.taicheng.keeva.json").is_file());
        assert!(dir.join("tech.taicheng.keeva.firefox.json").is_file());
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_some());
        assert!(reg.get(false, EDGE_WINDOWS_REGISTRY_SUBKEY).is_some());
        assert!(reg.get(false, FIREFOX_WINDOWS_REGISTRY_SUBKEY).is_some());
        assert!(reg.get(true, CHROME_WINDOWS_REGISTRY_SUBKEY).is_none());
    }

    #[test]
    fn windows_portable_moved_dir_treats_stale_hkcu_as_not_registered() {
        let temp_a = tempfile::tempdir().unwrap();
        let dir_a = temp_a.path().to_path_buf();
        write_dummy_helper(&dir_a);
        let reg = FakeWindowsRegistry::default();
        assert_eq!(
            register_windows_portable_hosts(&dir_a, &reg),
            WindowsBrowserHostState::Registered
        );
        drop(temp_a);

        let temp_b = tempfile::tempdir().unwrap();
        let dir_b = temp_b.path();
        write_dummy_helper(dir_b);

        assert_eq!(
            inspect_windows_portable_hosts(dir_b, &reg),
            WindowsBrowserHostState::NotRegistered
        );
        assert_eq!(
            register_windows_portable_hosts(dir_b, &reg),
            WindowsBrowserHostState::Registered
        );
        let chrome_path = reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).unwrap();
        assert!(paths_match_windows(
            Path::new(&chrome_path),
            &dir_b.join("tech.taicheng.keeva.json")
        ));
    }

    #[test]
    fn windows_portable_detects_hklm_conflict_and_preserves_hklm_on_unregister() {
        let install_tmp = tempfile::tempdir().unwrap();
        let install_dir = install_tmp.path();
        let install_helper = write_dummy_helper(install_dir);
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

        let reg = FakeWindowsRegistry::default();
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
        let portable_dir = portable_tmp.path();
        write_dummy_helper(portable_dir);

        let expected_install = display_clean_windows_path(install_dir);
        assert_eq!(
            inspect_windows_portable_hosts(portable_dir, &reg),
            WindowsBrowserHostState::Conflict {
                existing_dir: Some(expected_install.clone()),
            }
        );

        assert_eq!(
            register_windows_portable_hosts(portable_dir, &reg),
            WindowsBrowserHostState::Registered
        );
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_some());

        assert_eq!(
            unregister_owned_windows_portable_hosts(portable_dir, &reg),
            WindowsBrowserHostState::Conflict {
                existing_dir: Some(expected_install),
            }
        );
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_none());
        assert!(reg.get(true, CHROME_WINDOWS_REGISTRY_SUBKEY).is_some());
        assert!(!portable_dir.join("tech.taicheng.keeva.json").exists());
        assert!(
            !portable_dir
                .join("tech.taicheng.keeva.firefox.json")
                .exists()
        );
    }

    #[test]
    fn windows_portable_unregister_does_not_delete_other_hkcu_owner() {
        let other_tmp = tempfile::tempdir().unwrap();
        let other_dir = other_tmp.path();
        write_dummy_helper(other_dir);
        let reg = FakeWindowsRegistry::default();
        assert_eq!(
            register_windows_portable_hosts(other_dir, &reg),
            WindowsBrowserHostState::Registered
        );

        let portable_tmp = tempfile::tempdir().unwrap();
        let portable_dir = portable_tmp.path();
        write_dummy_helper(portable_dir);

        let expected_other = display_clean_windows_path(other_dir);
        assert_eq!(
            inspect_windows_portable_hosts(portable_dir, &reg),
            WindowsBrowserHostState::Conflict {
                existing_dir: Some(expected_other.clone()),
            }
        );
        assert_eq!(
            unregister_owned_windows_portable_hosts(portable_dir, &reg),
            WindowsBrowserHostState::Conflict {
                existing_dir: Some(expected_other),
            }
        );
        assert!(reg.get(false, CHROME_WINDOWS_REGISTRY_SUBKEY).is_some());
        assert!(reg.get(false, EDGE_WINDOWS_REGISTRY_SUBKEY).is_some());
        assert!(reg.get(false, FIREFOX_WINDOWS_REGISTRY_SUBKEY).is_some());
    }

    #[test]
    fn windows_portable_partial_registration_is_not_registered_until_repaired() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let helper = write_dummy_helper(dir);
        let target = HostRegistrationTarget::default_for_helper(helper);
        let chrome_manifest = dir.join("tech.taicheng.keeva.json");
        write_manifest_atomic(&chrome_manifest, dir, &target).unwrap();

        let reg = FakeWindowsRegistry::default();
        reg.set(
            false,
            CHROME_WINDOWS_REGISTRY_SUBKEY,
            chrome_manifest.to_str().unwrap(),
        );
        assert_eq!(
            inspect_windows_portable_hosts(dir, &reg),
            WindowsBrowserHostState::NotRegistered
        );
        assert_eq!(
            register_windows_portable_hosts(dir, &reg),
            WindowsBrowserHostState::Registered
        );
    }

    #[test]
    fn windows_portable_missing_helper_and_permission_denied() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let reg = FakeWindowsRegistry::default();
        assert_eq!(
            inspect_windows_portable_hosts(dir, &reg),
            WindowsBrowserHostState::Failed(WindowsBrowserHostError::HelperMissing)
        );
        assert_eq!(
            register_windows_portable_hosts(dir, &reg),
            WindowsBrowserHostState::Failed(WindowsBrowserHostError::HelperMissing)
        );

        write_dummy_helper(dir);
        let denied = FakeWindowsRegistry {
            values: Mutex::default(),
            fail_write: Some(FileError::PermissionDenied),
        };
        assert_eq!(
            register_windows_portable_hosts(dir, &denied),
            WindowsBrowserHostState::Failed(WindowsBrowserHostError::PermissionDenied)
        );
    }

    #[test]
    fn windows_path_matching_normalizes_verbatim_case_and_separators() {
        assert!(paths_match_windows(
            Path::new(r"\\?\C:\Keeva\Portable\KeevaNativeMessagingHost.exe"),
            Path::new(r"c:/keeva/portable/keevanativemessaginghost.exe"),
        ));
        assert!(!paths_match_windows(
            Path::new(r"C:\Keeva\One\KeevaNativeMessagingHost.exe"),
            Path::new(r"C:\Keeva\Two\KeevaNativeMessagingHost.exe"),
        ));
    }
}
