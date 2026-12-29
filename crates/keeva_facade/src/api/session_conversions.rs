use super::{close::*, session_views::*, ui::dispatch_reply_events};
use keeva_core::{
    ClipboardField, ClipboardSource, CloseScope, CreateDestination, CreateKeyFileMode,
    CreateValidationError, CreatedKeyFileState, Event, FileError, KeychainError, LockReason,
    OpenError, QuickUnlockError, ReadError, close,
};

impl From<QuickUnlockError> for QuickUnlockErrorView {
    fn from(e: QuickUnlockError) -> Self {
        match e {
            QuickUnlockError::Keychain(KeychainError::Cancelled | KeychainError::NotForeground) => {
                Self::Cancelled
            }
            QuickUnlockError::Keychain(KeychainError::NotFound | KeychainError::Unavailable) => {
                Self::Unavailable
            }
            QuickUnlockError::Keychain(KeychainError::Failed) => Self::Failed,
            QuickUnlockError::NotAvailable => Self::NotAvailable,
            QuickUnlockError::Invalidated => Self::Invalidated,
            QuickUnlockError::Busy => Self::Busy,
        }
    }
}

impl From<CloseScopeView> for CloseScope {
    fn from(value: CloseScopeView) -> Self {
        match value {
            CloseScopeView::Window => Self::Window,
            CloseScopeView::Process => Self::Process,
        }
    }
}

impl From<CloseScope> for CloseScopeView {
    fn from(value: CloseScope) -> Self {
        match value {
            CloseScope::Window => Self::Window,
            CloseScope::Process => Self::Process,
        }
    }
}

impl From<CloseDecisionView> for close::Decision {
    fn from(value: CloseDecisionView) -> Self {
        match value {
            CloseDecisionView::ContinueEditing => Self::Continue,
            CloseDecisionView::Discard => Self::Discard,
            CloseDecisionView::Save => Self::Save,
        }
    }
}

impl From<close::CloseReply> for CloseReplyView {
    fn from(value: close::CloseReply) -> Self {
        match value {
            close::CloseReply::Allow(reply) => {
                let _ = dispatch_reply_events(reply);
                Self::Allow
            }
            close::CloseReply::Cancel => Self::Cancel,
            close::CloseReply::Confirm { can_save } => Self::Confirm { can_save },
            close::CloseReply::StartSave(reply) => {
                let events = dispatch_reply_events(reply);
                let immediate_issue = events.into_iter().rev().find_map(|event| match event {
                    Event::Save(keeva_core::save::Event::Failed(issue)) => Some(issue.into()),
                    _ => None,
                });
                Self::StartSave { immediate_issue }
            }
            close::CloseReply::WaitForSave => Self::WaitForSave,
        }
    }
}

impl From<OpenError> for OpenErrorView {
    fn from(e: OpenError) -> Self {
        match e {
            OpenError::Read(r) => match r {
                ReadError::TooLarge => Self::TooLarge,
                ReadError::PasswordTooLong => Self::PasswordTooLong,
                ReadError::NotKdbx => Self::NotKdbx,
                ReadError::UnsupportedVersion => Self::UnsupportedVersion,
                ReadError::ResourceLimit => Self::ResourceLimit,
                ReadError::WrongPassword => Self::WrongPassword,
                ReadError::Corrupted => Self::Corrupted,
                ReadError::InvalidKeyFile => Self::InvalidKeyFile,
            },
            OpenError::NotFound => Self::NotFound,
            OpenError::PermissionDenied => Self::PermissionDenied,
            OpenError::Io => Self::Io,
            OpenError::StaleSession => Self::StaleSession,
            OpenError::Busy => Self::Busy,
            OpenError::NoSuchItem => Self::NoSuchItem,
            OpenError::EmptyPassword => Self::EmptyPassword,
            OpenError::InvalidWebsite => Self::InvalidWebsite,
            OpenError::AlreadyExists => Self::AlreadyExists,
            OpenError::Unsupported => Self::Unsupported,
            OpenError::TooLarge => Self::TooLarge,
            OpenError::OutcomeUncertain => Self::OutcomeUncertain,
            OpenError::NetworkUnavailable => Self::NetworkUnavailable,
            OpenError::TlsFailed => Self::TlsFailed,
            OpenError::InvalidResponse => Self::InvalidResponse,
        }
    }
}

impl From<CreateValidationError> for CreateValidationErrorView {
    fn from(value: CreateValidationError) -> Self {
        match value {
            CreateValidationError::EmptyName => Self::EmptyName,
            CreateValidationError::EmptyPassword => Self::EmptyPassword,
            CreateValidationError::PasswordTooLong => Self::PasswordTooLong,
            CreateValidationError::PasswordConfirmationMismatch => {
                Self::PasswordConfirmationMismatch
            }
        }
    }
}

impl From<LockReason> for LockReasonView {
    fn from(r: LockReason) -> Self {
        use LockReason as R;
        match r {
            R::Manual => Self::Manual,
            R::Idle => Self::Idle,
            R::ScreenLocked => Self::ScreenLocked,
            R::Sleep => Self::Sleep,
            R::Switched => Self::Switched,
        }
    }
}

impl From<FileErrorView> for FileError {
    fn from(value: FileErrorView) -> Self {
        match value {
            FileErrorView::InvalidReference => Self::InvalidReference,
            FileErrorView::NotFound => Self::NotFound,
            FileErrorView::PermissionDenied => Self::PermissionDenied,
            FileErrorView::TooLarge => Self::TooLarge,
            FileErrorView::AlreadyExists => Self::AlreadyExists,
            FileErrorView::OutcomeUncertain => Self::OutcomeUncertain,
            FileErrorView::Unsupported => Self::Unsupported,
            FileErrorView::Io => Self::Io,
            FileErrorView::Unexpected => Self::Unexpected,
        }
    }
}

impl From<FileError> for FileErrorView {
    fn from(value: FileError) -> Self {
        match value {
            FileError::InvalidReference => Self::InvalidReference,
            FileError::NotFound => Self::NotFound,
            FileError::PermissionDenied => Self::PermissionDenied,
            FileError::TooLarge => Self::TooLarge,
            FileError::AlreadyExists => Self::AlreadyExists,
            FileError::OutcomeUncertain => Self::OutcomeUncertain,
            FileError::Unsupported => Self::Unsupported,
            FileError::Io => Self::Io,
            FileError::Unexpected => Self::Unexpected,
        }
    }
}

impl From<CreatedKeyFileState> for CreatedKeyFileStateView {
    fn from(value: CreatedKeyFileState) -> Self {
        match value {
            CreatedKeyFileState::Saved { display_name } => Self::Saved { display_name },
            CreatedKeyFileState::Uncertain { display_name } => Self::Uncertain { display_name },
        }
    }
}

impl From<ClipboardSource> for ClipboardSourceView {
    fn from(source: ClipboardSource) -> Self {
        match source {
            ClipboardSource::Entry => Self::Entry,
            ClipboardSource::History => Self::History,
            ClipboardSource::Generator => Self::Generator,
        }
    }
}

impl From<ClipboardField> for ClipboardFieldView {
    fn from(field: ClipboardField) -> Self {
        match field {
            ClipboardField::Username => Self::Username,
            ClipboardField::Password => Self::Password,
            ClipboardField::Url => Self::Url,
            ClipboardField::Notes => Self::Notes,
            ClipboardField::Totp => Self::Totp,
            ClipboardField::GeneratedPassword => Self::GeneratedPassword,
            ClipboardField::Custom(name) => Self::Custom(name),
        }
    }
}

impl From<CreateKeyFileModeView> for CreateKeyFileMode {
    fn from(value: CreateKeyFileModeView) -> Self {
        match value {
            CreateKeyFileModeView::None => Self::None,
            CreateKeyFileModeView::Generate => Self::Generate,
            CreateKeyFileModeView::Existing => Self::Existing,
        }
    }
}

impl From<CreateDestinationView> for CreateDestination {
    fn from(value: CreateDestinationView) -> Self {
        match value {
            CreateDestinationView::Local => Self::Local,
            CreateDestinationView::Remote {
                connection_id,
                folder_path,
            } => Self::Remote {
                connection_id,
                folder_path,
            },
        }
    }
}
