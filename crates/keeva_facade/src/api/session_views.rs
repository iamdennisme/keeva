//! Shared session view types exposed across the FRB bridge.
//! Core and KeePass types never appear in these definitions.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum QuickUnlockErrorView {
    Cancelled,
    /// 设备不具备能力，或 Keychain 条目不存在。
    Unavailable,
    Failed,
    /// 未解锁或库不在最近列表。
    NotAvailable,
    /// 登记已失效并清除，需用主密码重新开启。
    Invalidated,
    Busy,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OpenErrorView {
    TooLarge,
    PasswordTooLong,
    NotKdbx,
    UnsupportedVersion,
    ResourceLimit,
    /// KDBX 认证失败。原因可能是主密码、密钥文件或文件内容变化。
    WrongPassword,
    Corrupted,
    InvalidKeyFile,
    NotFound,
    PermissionDenied,
    Io,
    StaleSession,
    Busy,
    /// id 不存在或在回收站中。
    NoSuchItem,
    EmptyPassword,
    InvalidWebsite,
    AlreadyExists,
    Unsupported,
    OutcomeUncertain,
    NetworkUnavailable,
    TlsFailed,
    InvalidResponse,
}

/// Vault creation input validation errors returned before encoding or pickers run.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CreateValidationErrorView {
    EmptyName,
    EmptyPassword,
    PasswordTooLong,
    PasswordConfirmationMismatch,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LockReasonView {
    Manual,
    Idle,
    ScreenLocked,
    Sleep,
    Switched,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileErrorView {
    InvalidReference,
    NotFound,
    PermissionDenied,
    TooLarge,
    AlreadyExists,
    OutcomeUncertain,
    Unsupported,
    Io,
    Unexpected,
}

#[derive(Clone)]
pub enum CreatedKeyFileStateView {
    Saved { display_name: Option<String> },
    Uncertain { display_name: Option<String> },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClipboardSourceView {
    Entry,
    History,
    Generator,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ClipboardFieldView {
    Username,
    Password,
    Url,
    Notes,
    Totp,
    GeneratedPassword,
    Custom(String),
}

/// Key file strategy during vault creation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CreateKeyFileModeView {
    None,
    Generate,
    Existing,
}

#[derive(Clone)]
pub enum CreateKeyFilePickOutcomeView {
    Picked {
        display_name: String,
        directory: String,
    },
    Cancelled,
    Failed {
        error: OpenErrorView,
    },
}

/// Destination input. Core owns path validation and exclusive creation.
#[derive(Clone, PartialEq, Eq)]
pub enum CreateDestinationView {
    Local,
    Remote {
        connection_id: String,
        folder_path: String,
    },
}
