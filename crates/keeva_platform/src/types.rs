use serde::{Deserialize, Serialize};
use std::fmt;
use zeroize::Zeroizing;

/// Opaque correlation token, returned unchanged to the caller.
pub type Token = u64;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClipboardClearResult {
    Cleared,
    OwnerChanged,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WebAuthError {
    Cancelled,
    Unsupported,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PackageKind {
    MacosDmg,
    WindowsInstaller,
    LinuxTarGz,
    LinuxDeb,
    AndroidApk,
}

impl PackageKind {
    pub const fn wire_name(self) -> &'static str {
        match self {
            Self::MacosDmg => "macos_dmg",
            Self::WindowsInstaller => "windows_installer",
            Self::LinuxTarGz => "linux_tar_gz",
            Self::LinuxDeb => "linux_deb",
            Self::AndroidApk => "android_apk",
        }
    }

    pub fn from_wire_name(value: &str) -> Option<Self> {
        match value {
            "macos_dmg" => Some(Self::MacosDmg),
            "windows_installer" => Some(Self::WindowsInstaller),
            "linux_tar_gz" => Some(Self::LinuxTarGz),
            "linux_deb" => Some(Self::LinuxDeb),
            "android_apk" => Some(Self::AndroidApk),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum InstallPackageOutcome {
    Launched { needs_termination: bool },
    FallbackOpened { hint: Option<String> },
    PermissionRequired,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InstallPackageError {
    NotFound,
    PermissionDenied,
    VerificationFailed,
    Unsupported,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ImageReadError {
    Empty,
    TooLarge,
    PermissionDenied,
    Cancelled,
    Unavailable,
    Unsupported,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileIdentity {
    pub scope: String,
    pub value: String,
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileSelection {
    pub reference: String,
    #[serde(default)]
    pub display_name: Option<String>,
    pub directory: Option<String>,
    pub writable: Option<bool>,
}

#[derive(Clone, PartialEq, Eq)]
pub struct FileRead {
    pub bytes: Zeroizing<Vec<u8>>,
    pub identity: Option<FileIdentity>,
    pub writable: Option<bool>,
}

impl fmt::Debug for FileRead {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("FileRead")
            .field("len", &self.bytes.len())
            .finish_non_exhaustive()
    }
}

#[derive(Clone, PartialEq, Eq)]
pub struct SaveGrant {
    pub token: String,
    pub display_name: Option<String>,
    pub directory: Option<String>,
    /// Optional opaque OS target identity used to detect duplicate destinations.
    pub destination_identity: Option<FileIdentity>,
}

#[derive(Clone, PartialEq, Eq)]
pub struct CreatedFile {
    pub reference: String,
    pub display_name: Option<String>,
    pub directory: Option<String>,
    pub identity: Option<FileIdentity>,
}

impl fmt::Debug for FileSelection {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("FileSelection").finish_non_exhaustive()
    }
}

impl fmt::Debug for SaveGrant {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SaveGrant").finish_non_exhaustive()
    }
}

impl fmt::Debug for CreatedFile {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("CreatedFile").finish_non_exhaustive()
    }
}

/// Whitelisted OS error domains permitted across the platform boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SystemErrorDomain {
    Cocoa,
    Posix,
    LocalAuthentication,
    OsStatus,
    AndroidBiometric,
    AndroidKeystore,
    Http,
    Tls,
    Win32,
    HResult,
}

impl SystemErrorDomain {
    pub fn parse(domain: &str) -> Option<Self> {
        match domain {
            "cocoa" | "Cocoa" | "NSCocoaErrorDomain" => Some(Self::Cocoa),
            "posix" | "Posix" | "NSPOSIXErrorDomain" => Some(Self::Posix),
            "local_authentication"
            | "localAuthentication"
            | "LocalAuthentication"
            | "LAErrorDomain" => Some(Self::LocalAuthentication),
            "os_status" | "osStatus" | "OsStatus" | "NSOSStatusErrorDomain" => Some(Self::OsStatus),
            "android_biometric" | "androidBiometric" | "AndroidBiometric" => {
                Some(Self::AndroidBiometric)
            }
            "android_keystore" | "androidKeystore" | "AndroidKeystore" => {
                Some(Self::AndroidKeystore)
            }
            "http" | "Http" => Some(Self::Http),
            "tls" | "Tls" => Some(Self::Tls),
            "win32" | "Win32" => Some(Self::Win32),
            "hresult" | "HResult" | "h_result" => Some(Self::HResult),
            _ => None,
        }
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Cocoa => "cocoa",
            Self::Posix => "posix",
            Self::LocalAuthentication => "local_authentication",
            Self::OsStatus => "os_status",
            Self::AndroidBiometric => "android_biometric",
            Self::AndroidKeystore => "android_keystore",
            Self::Http => "http",
            Self::Tls => "tls",
            Self::Win32 => "win32",
            Self::HResult => "h_result",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SystemErrorDetail {
    pub domain: SystemErrorDomain,
    pub code: i32,
}

impl SystemErrorDetail {
    pub const fn new(domain: SystemErrorDomain, code: i32) -> Self {
        Self { domain, code }
    }

    pub fn from_whitelisted(domain: &str, code: i32) -> Option<Self> {
        SystemErrorDomain::parse(domain).map(|domain| Self { domain, code })
    }
}

/// Structured file operation error reported across the platform boundary.
///
/// Classified non-commit errors (`NotFound`, `PermissionDenied`, `AlreadyExists`,
/// `TooLarge`, `InvalidReference`, `Unsupported`, and known `Io`) retain their
/// existing semantics. For writes, `OutcomeUncertain` and `Unexpected` carry
/// unknown write facts decided by Core and must not be assumed to leave the
/// destination unmodified.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileError {
    NotFound,
    PermissionDenied,
    AlreadyExists,
    TooLarge,
    InvalidReference,
    Unsupported,
    Io,
    /// The write may have taken effect. Check the destination before retrying.
    OutcomeUncertain,
    /// Unclassified host failure without raw error text; write facts are unknown.
    Unexpected,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeychainPolicy {
    BiometricProtected,
    DeviceUnlocked,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeychainInteraction {
    Silent,
    ForegroundInteractive,
    ExternalInteractive,
}

impl KeychainInteraction {
    pub const fn is_interactive(self) -> bool {
        !matches!(self, Self::Silent)
    }

    pub const fn allows_background_presentation(self) -> bool {
        matches!(self, Self::ExternalInteractive)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeychainPromptKind {
    Access,
    Enroll,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlatformFailure<E> {
    pub error: E,
    pub system_error: Option<SystemErrorDetail>,
}

impl<E> PlatformFailure<E> {
    pub const fn new(error: E) -> Self {
        Self {
            error,
            system_error: None,
        }
    }

    pub const fn with_system_error(error: E, system_error: Option<SystemErrorDetail>) -> Self {
        Self {
            error,
            system_error,
        }
    }
}

pub type PlatformResult<T, E> = Result<T, PlatformFailure<E>>;

impl KeychainPolicy {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::BiometricProtected => "biometricProtected",
            Self::DeviceUnlocked => "deviceUnlocked",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeychainError {
    Cancelled,
    NotForeground,
    NotFound,
    Unavailable,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BiometricMethod {
    TouchId,
    FaceId,
    Fingerprint,
    Device,
    WindowsHello,
}

/// Facts received from a local transport. Byte payloads are opaque to the host.
#[derive(PartialEq, Eq)]
pub enum LocalIpcEvent {
    Connected {
        connection_id: String,
        peer: String,
    },
    Message {
        connection_id: String,
        bytes: Zeroizing<Vec<u8>>,
    },
    Disconnected {
        connection_id: String,
    },
}

impl LocalIpcEvent {
    pub fn channel_name(&self) -> &'static str {
        match self {
            Self::Connected { .. } => "localIpcConnected",
            Self::Message { .. } => "localIpcMessage",
            Self::Disconnected { .. } => "localIpcDisconnected",
        }
    }
}

impl fmt::Debug for LocalIpcEvent {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.channel_name())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SystemEvent {
    ScreenLocked,
    WillSleep,
    DidWake,
    AppActivated,
    AppDeactivated,
    BiometricEnvironmentChanged,
}

pub const HOTKEY_MOD_CTRL: u32 = 1 << 0;
pub const HOTKEY_MOD_ALT: u32 = 1 << 1;
pub const HOTKEY_MOD_SHIFT: u32 = 1 << 2;
pub const HOTKEY_MOD_META: u32 = 1 << 3;
pub const HOTKEY_MOD_MASK: u32 =
    HOTKEY_MOD_CTRL | HOTKEY_MOD_ALT | HOTKEY_MOD_SHIFT | HOTKEY_MOD_META;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HotkeyKey {
    A,
    B,
    C,
    D,
    E,
    F,
    G,
    H,
    I,
    J,
    K,
    L,
    M,
    N,
    O,
    P,
    Q,
    R,
    S,
    T,
    U,
    V,
    W,
    X,
    Y,
    Z,
    Digit0,
    Digit1,
    Digit2,
    Digit3,
    Digit4,
    Digit5,
    Digit6,
    Digit7,
    Digit8,
    Digit9,
    Backquote,
    Space,
    F1,
    F2,
    F3,
    F4,
    F5,
    F6,
    F7,
    F8,
    F9,
    F10,
    F11,
    F12,
}

impl HotkeyKey {
    pub const fn wire_name(self) -> &'static str {
        match self {
            Self::A => "a",
            Self::B => "b",
            Self::C => "c",
            Self::D => "d",
            Self::E => "e",
            Self::F => "f",
            Self::G => "g",
            Self::H => "h",
            Self::I => "i",
            Self::J => "j",
            Self::K => "k",
            Self::L => "l",
            Self::M => "m",
            Self::N => "n",
            Self::O => "o",
            Self::P => "p",
            Self::Q => "q",
            Self::R => "r",
            Self::S => "s",
            Self::T => "t",
            Self::U => "u",
            Self::V => "v",
            Self::W => "w",
            Self::X => "x",
            Self::Y => "y",
            Self::Z => "z",
            Self::Digit0 => "digit0",
            Self::Digit1 => "digit1",
            Self::Digit2 => "digit2",
            Self::Digit3 => "digit3",
            Self::Digit4 => "digit4",
            Self::Digit5 => "digit5",
            Self::Digit6 => "digit6",
            Self::Digit7 => "digit7",
            Self::Digit8 => "digit8",
            Self::Digit9 => "digit9",
            Self::Backquote => "backquote",
            Self::Space => "space",
            Self::F1 => "f1",
            Self::F2 => "f2",
            Self::F3 => "f3",
            Self::F4 => "f4",
            Self::F5 => "f5",
            Self::F6 => "f6",
            Self::F7 => "f7",
            Self::F8 => "f8",
            Self::F9 => "f9",
            Self::F10 => "f10",
            Self::F11 => "f11",
            Self::F12 => "f12",
        }
    }

    pub fn from_wire_name(value: &str) -> Option<Self> {
        Some(match value {
            "a" => Self::A,
            "b" => Self::B,
            "c" => Self::C,
            "d" => Self::D,
            "e" => Self::E,
            "f" => Self::F,
            "g" => Self::G,
            "h" => Self::H,
            "i" => Self::I,
            "j" => Self::J,
            "k" => Self::K,
            "l" => Self::L,
            "m" => Self::M,
            "n" => Self::N,
            "o" => Self::O,
            "p" => Self::P,
            "q" => Self::Q,
            "r" => Self::R,
            "s" => Self::S,
            "t" => Self::T,
            "u" => Self::U,
            "v" => Self::V,
            "w" => Self::W,
            "x" => Self::X,
            "y" => Self::Y,
            "z" => Self::Z,
            "digit0" => Self::Digit0,
            "digit1" => Self::Digit1,
            "digit2" => Self::Digit2,
            "digit3" => Self::Digit3,
            "digit4" => Self::Digit4,
            "digit5" => Self::Digit5,
            "digit6" => Self::Digit6,
            "digit7" => Self::Digit7,
            "digit8" => Self::Digit8,
            "digit9" => Self::Digit9,
            "backquote" => Self::Backquote,
            "space" => Self::Space,
            "f1" => Self::F1,
            "f2" => Self::F2,
            "f3" => Self::F3,
            "f4" => Self::F4,
            "f5" => Self::F5,
            "f6" => Self::F6,
            "f7" => Self::F7,
            "f8" => Self::F8,
            "f9" => Self::F9,
            "f10" => Self::F10,
            "f11" => Self::F11,
            "f12" => Self::F12,
            _ => return None,
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct GlobalHotkey {
    pub modifiers: u32,
    pub key: HotkeyKey,
}

impl GlobalHotkey {
    pub fn is_valid(self) -> bool {
        let mods = self.modifiers;
        mods != 0 && (mods & !HOTKEY_MOD_MASK) == 0
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InputInjectionCapability {
    Ready,
    PermissionRequired,
    Unsupported,
}

impl InputInjectionCapability {
    pub const fn wire_name(self) -> &'static str {
        match self {
            Self::Ready => "ready",
            Self::PermissionRequired => "permissionRequired",
            Self::Unsupported => "unsupported",
        }
    }

    pub fn from_wire_name(value: &str) -> Option<Self> {
        match value {
            "ready" => Some(Self::Ready),
            "permissionRequired" => Some(Self::PermissionRequired),
            "unsupported" => Some(Self::Unsupported),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InputInjectionError {
    PermissionDenied,
    FocusChanged,
    HotkeyConflict,
    Cancelled,
    Unsupported,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InputKey {
    Tab,
    Enter,
    Space,
    Backspace,
    Delete,
    Insert,
    Escape,
    Up,
    Down,
    Left,
    Right,
    Home,
    End,
    PageUp,
    PageDown,
    F1,
    F2,
    F3,
    F4,
    F5,
    F6,
    F7,
    F8,
    F9,
    F10,
    F11,
    F12,
    F13,
    F14,
    F15,
    F16,
    ClearField,
}

impl InputKey {
    pub const fn wire_name(self) -> &'static str {
        match self {
            Self::Tab => "tab",
            Self::Enter => "enter",
            Self::Space => "space",
            Self::Backspace => "backspace",
            Self::Delete => "delete",
            Self::Insert => "insert",
            Self::Escape => "escape",
            Self::Up => "up",
            Self::Down => "down",
            Self::Left => "left",
            Self::Right => "right",
            Self::Home => "home",
            Self::End => "end",
            Self::PageUp => "pageUp",
            Self::PageDown => "pageDown",
            Self::F1 => "f1",
            Self::F2 => "f2",
            Self::F3 => "f3",
            Self::F4 => "f4",
            Self::F5 => "f5",
            Self::F6 => "f6",
            Self::F7 => "f7",
            Self::F8 => "f8",
            Self::F9 => "f9",
            Self::F10 => "f10",
            Self::F11 => "f11",
            Self::F12 => "f12",
            Self::F13 => "f13",
            Self::F14 => "f14",
            Self::F15 => "f15",
            Self::F16 => "f16",
            Self::ClearField => "clearField",
        }
    }
}

#[derive(Clone, PartialEq, Eq)]
pub enum InputStep {
    Text(Zeroizing<String>),
    Key(InputKey),
    ModifiedKey { modifiers: u32, key: InputKey },
    ModifiedChar { modifiers: u32, ch: char },
    DelayMs(u32),
}

impl fmt::Debug for InputStep {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Text(text) => f.debug_tuple("Text").field(&text.len()).finish(),
            Self::Key(key) => f.debug_tuple("Key").field(key).finish(),
            Self::ModifiedKey { modifiers, key } => f
                .debug_struct("ModifiedKey")
                .field("modifiers", modifiers)
                .field("key", key)
                .finish(),
            Self::ModifiedChar { modifiers, .. } => f
                .debug_struct("ModifiedChar")
                .field("modifiers", modifiers)
                .finish_non_exhaustive(),
            Self::DelayMs(ms) => f.debug_tuple("DelayMs").field(ms).finish(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CloseScope {
    Window,
    Process,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StatusItemAction {
    pub id: String,
    pub title: String,
    pub enabled: bool,
    pub reference: String,
    pub separator_before: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StatusItem {
    pub header: String,
    /// Rust-issued reference returned unchanged for a primary icon activation.
    pub primary_reference: String,
    pub actions: Vec<StatusItemAction>,
}

#[cfg(test)]
mod tests {
    use super::{FileIdentity, SaveGrant};

    #[test]
    fn save_grant_destination_identity_is_preserved_and_debug_is_redacted() {
        let identity = FileIdentity {
            scope: "synthetic-scope-sentinel".to_owned(),
            value: "synthetic-value-sentinel".to_owned(),
        };
        let grant = SaveGrant {
            token: "synthetic-grant-token-sentinel".to_owned(),
            display_name: Some("synthetic-display-sentinel".to_owned()),
            directory: Some("/synthetic/dir/sentinel".to_owned()),
            destination_identity: Some(identity.clone()),
        };
        assert_eq!(grant.destination_identity.as_ref(), Some(&identity));

        for rendered in [format!("{grant:?}"), format!("{grant:#?}")] {
            assert_eq!(rendered, "SaveGrant { .. }");
            for secret in [
                "synthetic-grant-token-sentinel",
                "synthetic-display-sentinel",
                "synthetic/dir/sentinel",
                "synthetic-scope-sentinel",
                "synthetic-value-sentinel",
            ] {
                assert!(!rendered.contains(secret));
            }
        }
    }
}
