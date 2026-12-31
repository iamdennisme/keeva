//! Platform capability inventory, typed requests/receipts, and dispatch.

#![forbid(unsafe_code)]

mod effect;
mod platform;
mod storage;
mod types;

pub use effect::{Effect, EffectClass, Outcome};
pub use platform::{Platform, drive_effects, execute_effect};
pub use storage::{
    AppStorage, AppStorageWriteError, LogSlotStamp, MemoryAppStorage, log_slot_keys,
    validate_storage_key,
};
pub use types::{
    BiometricMethod, ClipboardClearResult, CloseScope, CreatedFile, FileError, FileIdentity,
    FileRead, FileSelection, GlobalHotkey, HOTKEY_MOD_ALT, HOTKEY_MOD_CTRL, HOTKEY_MOD_MASK,
    HOTKEY_MOD_META, HOTKEY_MOD_SHIFT, HotkeyKey, ImageReadError, InputInjectionCapability,
    InputInjectionError, InputKey, InputStep, InstallPackageError, InstallPackageOutcome,
    KeychainError, KeychainInteraction, KeychainPolicy, KeychainPromptKind, LocalIpcEvent,
    PackageKind, PlatformFailure, PlatformResult, SaveGrant, StatusItem, StatusItemAction,
    SystemErrorDetail, SystemErrorDomain, SystemEvent, Token, WebAuthError,
};

pub const CAPABILITIES: &[&str] = &[
    "pickOpenFile",
    "pickSaveFile",
    "applicationSupportDirectory",
    "createReference",
    "releaseReference",
    "discardHandle",
    "readFile",
    "atomicReplace",
    "writeNewFile",
    "discardSaveGrant",
    "keychainPut",
    "keychainGet",
    "keychainDelete",
    "keychainList",
    "biometricCapability",
    "clipboardWrite",
    "clipboardClearIfToken",
    "clipboardReadImage",
    "captureScreenImage",
    "pickPhotoImage",
    "captureCameraImage",
    "setStatusItem",
    "activateWindow",
    "hideWindow",
    "requestApplicationTermination",
    "openURL",
    "openWebAuth",
    "installPackage",
    "revealInFileManager",
    "setGlobalHotkey",
    "inputInjectionCapability",
    "performInputSequence",
    "openInputInjectionSettings",
];

pub const BANNED_WORDS: &[&str] = &[
    "vault",
    "unlock",
    "entry",
    "recycle",
    "attachment",
    "creation",
    "recovery",
    "cleanup",
    "backup",
    "preference",
    "quickunlock",
    "editing",
    "history",
    "epoch",
    "generation",
    "selection",
    "browser",
    "chrome",
    "autofill",
    "credential",
    "session",
];
