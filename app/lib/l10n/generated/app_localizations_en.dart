// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Keeva';

  @override
  String get settingsWindowTitle => 'Settings';

  @override
  String get settingsLanguageSectionTitle => 'Language';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsLanguageZhHans => '简体中文';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsAppearanceModeTitle => 'Appearance';

  @override
  String get settingsAppearanceModeSystem => 'System';

  @override
  String get settingsAppearanceModeLight => 'Light';

  @override
  String get settingsAppearanceModeDark => 'Dark';

  @override
  String get settingsSurfaceMaterialTitle => 'Interface material';

  @override
  String get settingsSurfaceMaterialLiquid => 'Liquid glass';

  @override
  String get settingsSurfaceMaterialStandard => 'Standard';

  @override
  String get settingsIconPackTitle => 'Icon style';

  @override
  String get settingsIconPackSolar => 'Solar Duotone';

  @override
  String get settingsIconPackPhosphor => 'Phosphor Duotone';

  @override
  String get settingsIconPackMingcute => 'Mingcute Solid';

  @override
  String get settingsIconPackHugeicons => 'Minimal Stroke';

  @override
  String get settingsColorThemeTitle => 'Color theme';

  @override
  String get settingsColorOcean => 'Ocean';

  @override
  String get settingsColorViolet => 'Violet';

  @override
  String get settingsColorEmerald => 'Emerald';

  @override
  String get settingsColorTerracotta => 'Terracotta';

  @override
  String get settingsColorAmber => 'Amber';

  @override
  String get settingsColorBerry => 'Berry';

  @override
  String get settingsHighContrastNotice => 'Using system high contrast';

  @override
  String get settingsLeaveTitle => 'Discard changes and close?';

  @override
  String get settingsLeaveDetail =>
      'Unable to save right now. Unsaved changes will be lost.';

  @override
  String get settingsLeaveCancel => 'Keep editing';

  @override
  String get settingsLeaveDiscard => 'Discard and close';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonSave => 'Save';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonDeleting => 'Deleting…';

  @override
  String get commonRemove => 'Remove';

  @override
  String get commonOpen => 'Open';

  @override
  String get commonNew => 'New';

  @override
  String get commonAdd => 'Add';

  @override
  String get commonBack => 'Back';

  @override
  String get commonNext => 'Next';

  @override
  String get commonChange => 'Change';

  @override
  String get commonClear => 'Clear';

  @override
  String get commonRefresh => 'Refresh';

  @override
  String get commonEdit => 'Edit';

  @override
  String get commonRestore => 'Restore';

  @override
  String get commonCopy => 'Copy';

  @override
  String get commonUpdating => 'Updating…';

  @override
  String get commonLocal => 'Local';

  @override
  String get commonLocalFileEllipsis => 'Local file…';

  @override
  String get commonReauthorize => 'Reauthorize';

  @override
  String get commonRelocate => 'Relocate';

  @override
  String get commonOpenOfflineCache => 'Open read-only offline cache';

  @override
  String get commonUnnamedVault => 'Untitled vault';

  @override
  String get commonUnnamedFile => 'Untitled file';

  @override
  String get commonUnnamedEntry => 'Untitled entry';

  @override
  String get commonCurrent => 'Current';

  @override
  String get commonReadOnly => 'Read-only';

  @override
  String get commonUnavailable => 'Unavailable';

  @override
  String get commonDetails => 'Details';

  @override
  String get commonMove => 'Move';

  @override
  String get commonRevealFile => 'Show file';

  @override
  String get commonExportEllipsis => 'Export…';

  @override
  String get commonShow => 'Show';

  @override
  String get commonHide => 'Hide';

  @override
  String get commonSkip => 'Skip';

  @override
  String get commonLater => 'Later';

  @override
  String get commonAllow => 'Allow';

  @override
  String get commonDeny => 'Deny';

  @override
  String get commonRevoke => 'Revoke';

  @override
  String get commonReplace => 'Replace';

  @override
  String get commonBind => 'Bind';

  @override
  String get commonLogin => 'Sign in';

  @override
  String get commonDiscard => 'Discard';

  @override
  String uiButtonBusy(String label) {
    return '$label, processing';
  }

  @override
  String uiChoiceSubtitleA11y(String label, String subtitle) {
    return '$label, $subtitle';
  }

  @override
  String uiSelectValueA11y(String title, String value) {
    return '$title, $value';
  }

  @override
  String get uiWindowMinimize => 'Minimize';

  @override
  String get uiWindowMaximize => 'Maximize';

  @override
  String get uiWindowRestore => 'Restore';

  @override
  String get uiWindowClose => 'Close';

  @override
  String uiNavItemCountA11y(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label, $count entries',
      one: '$label, $count entry',
    );
    return '$_temp0';
  }

  @override
  String get uiRemotePathLabel => 'Remote path';

  @override
  String uiRemoteFolderOnlyItemA11y(String name) {
    return '$name, folders only';
  }

  @override
  String get uiRemoteFolderOnly => 'Folders only';

  @override
  String get uiRemoteEmptyFolders => 'No subfolders in this folder';

  @override
  String get uiRemoteEmptyVaults => 'No vaults in this folder';

  @override
  String get uiRemoteCreateHere => 'Create vault here';

  @override
  String get uiRemoteLoadingFolder => 'Loading remote folder…';

  @override
  String uiRemoteFieldLabelA11y(String label, String value) {
    return '$label: $value';
  }

  @override
  String get uiStrengthVeryWeak => 'Very weak';

  @override
  String get uiStrengthWeak => 'Weak';

  @override
  String get uiStrengthFair => 'Fair';

  @override
  String get uiStrengthStrong => 'Strong';

  @override
  String get uiStrengthVeryStrong => 'Very strong';

  @override
  String get uiStrengthLabel => 'Password strength';

  @override
  String uiToastClearInSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: 'Clears in $seconds seconds',
      one: 'Clears in $seconds second',
    );
    return '$_temp0';
  }

  @override
  String get uiToastClose => 'Dismiss notice';

  @override
  String uiTotpRemainingSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds remaining',
      one: '$seconds second remaining',
    );
    return '$_temp0';
  }

  @override
  String get hostCloseSavingTitle => 'Saving…';

  @override
  String get hostCloseSavingDetail => 'Do not force quit until finished';

  @override
  String get hostCloseWindowSaveTitle =>
      'Save changes before closing this window?';

  @override
  String get hostCloseWindowSaveAction => 'Save and close';

  @override
  String get hostCloseWindowDiscardTitle => 'Discard changes and close window?';

  @override
  String get hostCloseWindowDiscardAction => 'Discard and close';

  @override
  String get hostCloseProcessSaveTitle => 'Save changes before quitting?';

  @override
  String get hostCloseProcessSaveAction => 'Save and quit';

  @override
  String get hostCloseProcessDiscardTitle => 'Discard changes and quit?';

  @override
  String get hostCloseProcessDiscardAction => 'Discard and quit';

  @override
  String get hostCloseSaveDetail =>
      'Save your changes first, or discard unsaved edits.';

  @override
  String get hostCloseDiscardDetail =>
      'Unable to save right now. Unsaved changes will be lost.';

  @override
  String get hostRevealInFinder => 'Reveal in Finder';

  @override
  String get hostRevealInExplorer => 'Show in File Explorer';

  @override
  String get hostRevealInFileManager => 'Show in File Manager';

  @override
  String get menuOpenMain => 'Open Main Window';

  @override
  String get menuGenerator => 'Generate Password';

  @override
  String get menuLock => 'Lock Vault';

  @override
  String get menuAppSettings => 'Settings…';

  @override
  String get menuQuit => 'Quit Keeva';

  @override
  String get menuNewVault => 'New Vault';

  @override
  String get menuOpenVault => 'Open Vault…';

  @override
  String get menuCloseWindow => 'Close Window';

  @override
  String get menuNewEntry => 'New Entry';

  @override
  String get menuEditEntry => 'Edit Entry';

  @override
  String get menuRecycleEntry => 'Move to Recycle Bin';

  @override
  String get menuSave => 'Save';

  @override
  String get menuVaultSettings => 'Vault Settings…';

  @override
  String get menuImportVault => 'Import…';

  @override
  String get menuExportVault => 'Export…';

  @override
  String get menuSearch => 'Search Vault';

  @override
  String get menuToggleSidebar => 'Toggle Sidebar';

  @override
  String get menuUndo => 'Undo';

  @override
  String get menuRedo => 'Redo';

  @override
  String get menuCut => 'Cut';

  @override
  String get menuCopy => 'Copy';

  @override
  String get menuPaste => 'Paste';

  @override
  String get menuDelete => 'Delete';

  @override
  String get menuSelectAll => 'Select All';

  @override
  String get menuUpdateFailed => 'Unable to update application menu';

  @override
  String get fieldTitle => 'Title';

  @override
  String get fieldUsername => 'Username';

  @override
  String get fieldPassword => 'Password';

  @override
  String get fieldUrl => 'URL';

  @override
  String get fieldNotes => 'Notes';

  @override
  String get fieldCardholder => 'Cardholder';

  @override
  String get fieldCardNumber => 'Card number';

  @override
  String get fieldExpiryDate => 'Expiry date';

  @override
  String get fieldSecurityCode => 'Security code';

  @override
  String get fieldFullName => 'Full name';

  @override
  String get fieldIdNumber => 'ID number';

  @override
  String get fieldBirthDate => 'Birth date';

  @override
  String get fieldHost => 'Host';

  @override
  String get fieldPort => 'Port';

  @override
  String get fieldPrivateKey => 'Private key';

  @override
  String get fieldSectionHeading => 'Fields';

  @override
  String fieldAttachmentSlowSave(String size) {
    return '$size · Large attachment, saving may be slow';
  }

  @override
  String get fieldSaveBlockExternalDraft =>
      'The vault was modified by another app. Your current draft was not overwritten.';

  @override
  String get fieldSaveBlockConflictDraft =>
      'Vault version conflict. Your current draft was not overwritten.';

  @override
  String get fieldSaveBlockUncertainDraft =>
      'Could not confirm whether the last save succeeded. Your draft is preserved.';

  @override
  String get fieldSaveBlockExternal => 'The vault was modified by another app.';

  @override
  String get fieldSaveBlockConflict => 'Vault version conflict.';

  @override
  String get fieldSaveBlockUncertain =>
      'Could not confirm whether the last save succeeded.';

  @override
  String fieldSaveBlockDraftHint(String message) {
    return '$message Copy your edits first; reloading discards this draft.';
  }

  @override
  String get fieldSaveBlockReload => 'Reload';

  @override
  String get fieldSaveBlockLoadLatest => 'Load latest';

  @override
  String get fieldSaveBlockDiscard => 'Discard changes';

  @override
  String get totpIssuer => 'Issuer';

  @override
  String get totpConfiguration => 'Configuration';

  @override
  String totpConfigurationValue(int digits, int period) {
    return '$digits digits · $period s';
  }

  @override
  String totpRemainingShort(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds s left',
      one: '$seconds s left',
    );
    return '$_temp0';
  }

  @override
  String get totpWaitingRefresh => 'Refreshing…';

  @override
  String get accessClipboardGeneratedPassword => 'Generated password';

  @override
  String get accessClipboardTotp => 'Verification code';

  @override
  String accessClipboardCustomField(String name) {
    return '“$name”';
  }

  @override
  String accessClipboardCopiedHistory(String label) {
    return 'Copied previous version · $label';
  }

  @override
  String accessClipboardCopied(String label) {
    return 'Copied $label';
  }

  @override
  String get accessLost => 'This vault is no longer accessible';

  @override
  String get accessErrorWrongPassword =>
      'Incorrect master password or key file. Check both and retry; if correct, verify the file was not modified.';

  @override
  String get accessErrorNotKdbx => 'The selected file is not a readable vault';

  @override
  String get accessErrorUnsupportedVersion =>
      'Only KDBX 4.0 and 4.1 are supported';

  @override
  String get accessErrorTooLarge => 'The vault exceeds the size limit';

  @override
  String get accessErrorPasswordTooLong =>
      'The master password exceeds the length limit';

  @override
  String get accessErrorResourceLimit =>
      'File size or encryption parameters exceed supported limits. Adjust and retry.';

  @override
  String get accessErrorCorrupted =>
      'The vault file is corrupted and cannot be read. Try opening a backup.';

  @override
  String get accessErrorNotFound =>
      'Vault file not found. Check its location and retry.';

  @override
  String get accessErrorPermissionDenied =>
      'Permission denied reading this vault. Check file permissions and retry.';

  @override
  String get accessErrorBusy =>
      'Operation in progress. Please try again shortly.';

  @override
  String get accessErrorStaleSession =>
      'The vault is locked. Please unlock again.';

  @override
  String get accessErrorNoSuchItem => 'Entry does not exist';

  @override
  String get accessErrorInvalidWebsite =>
      'Invalid URL. Check the format and retry.';

  @override
  String get accessErrorInvalidKeyFile =>
      'Invalid key file format. Choose another file.';

  @override
  String get accessErrorEmptyPassword => 'Enter the master password';

  @override
  String get accessErrorAlreadyExists =>
      'A file with this name already exists. Choose a different name.';

  @override
  String get accessErrorUnsupported =>
      'Saving is not supported at this location';

  @override
  String get accessErrorOutcomeUncertain =>
      'Could not confirm creation. Check the destination folder.';

  @override
  String get accessErrorIo =>
      'Failed to read the vault. Check the file and retry.';

  @override
  String get accessKeyFileErrorNotFound =>
      'Key file not found. Check its location and choose again.';

  @override
  String get accessKeyFileErrorPermissionDenied =>
      'Permission denied reading the key file. Check permissions or choose another file.';

  @override
  String get accessKeyFileErrorTooLarge =>
      'Key file is too large. Confirm you selected the right file.';

  @override
  String get accessKeyFileErrorReadFailed =>
      'Unable to read the key file. Choose another file.';

  @override
  String accessCreateKeyFileSaved(String name) {
    return 'Key file “$name” was saved and will not be deleted automatically';
  }

  @override
  String accessCreateKeyFileUncertain(String name) {
    return 'Key file “$name” may have been created. Check the destination folder.';
  }

  @override
  String get accessLockReasonIdle => 'Locked automatically due to inactivity';

  @override
  String get accessLockReasonScreenLocked =>
      'Locked automatically when screen locked';

  @override
  String get accessLockReasonSleep => 'Locked automatically on sleep';

  @override
  String get accessUnavailablePermissionHeading => 'File access required';

  @override
  String get accessUnavailablePermissionDesc =>
      'Keeva does not have permission to read this vault';

  @override
  String get accessUnavailableNotFoundHeading => 'Vault file not found';

  @override
  String get accessUnavailableNotFoundDesc =>
      'The original file may have been moved or deleted';

  @override
  String get accessUnavailableAuthExpiredHeading => 'Reauthorization required';

  @override
  String get accessUnavailableAuthExpiredDesc =>
      'Connection authorization expired. Please reauthorize.';

  @override
  String get accessUnavailableNetworkHeading => 'Unable to reach remote server';

  @override
  String get accessUnavailableNetworkDesc =>
      'Check your network connection and retry';

  @override
  String get accessUnavailableUnreadableHeading => 'Unable to read vault';

  @override
  String get accessUnavailableUnreadableDesc =>
      'Check the file location or connection status';

  @override
  String accessUnavailableAuthExpiredSource(String source) {
    return '$source authorization expired';
  }

  @override
  String accessUnavailableOriginalPath(String description, String path) {
    return '$description\nOriginal path: $path';
  }

  @override
  String get accessIssueRequiresPassword =>
      'Verification succeeded, but the vault could not be opened. Unlock with your master password.';

  @override
  String get accessIssueDifferentFile =>
      'The selected file does not match the original vault';

  @override
  String get accessIssueSaveFailed => 'Unable to update the recent vaults list';

  @override
  String get accessQuickUnlockInvalidated =>
      'Quick unlock expired. Unlock with your master password and enable it again.';

  @override
  String accessQuickUnlockUnavailableNamed(String name) {
    return '$name is temporarily unavailable. Unlock with your master password.';
  }

  @override
  String get accessQuickUnlockLabelDefault => 'Quick unlock';

  @override
  String get accessBiometricFaceIdAndroid => 'Face unlock';

  @override
  String get accessBiometricFingerprint => 'Fingerprint';

  @override
  String get accessBiometricDevice => 'Device authentication';

  @override
  String accessQuickUnlockAction(String name) {
    return 'Unlock with $name';
  }

  @override
  String accessQuickUnlockSwitchNamed(String name) {
    return 'Use $name';
  }

  @override
  String get accessQuickUnlockUnavailableGeneric =>
      'Biometrics are currently unavailable';

  @override
  String accessQuickUnlockUnavailableBiometric(String name) {
    return '$name is currently unavailable';
  }

  @override
  String get accessQuickUnlockEnableNotAvailable =>
      'Unlock with your master password first';

  @override
  String get accessQuickUnlockEnableBusy =>
      'Updating quick unlock. Please wait.';

  @override
  String get accessQuickUnlockEnableInvalidated =>
      'Quick unlock expired. Enable it again.';

  @override
  String get accessQuickUnlockEnableFailed =>
      'Failed to enable quick unlock. Please try again later.';

  @override
  String get accessQuickUnlockDisableFailed =>
      'Failed to disable quick unlock. Please try again later.';

  @override
  String get accessPickOriginalFile => 'Choose original file…';

  @override
  String get accessChooseAnotherVault => 'Choose another vault…';

  @override
  String get remoteErrorInvalidUrl => 'Enter a valid HTTPS URL';

  @override
  String get remoteErrorInsecureTransport => 'Only HTTPS URLs are supported';

  @override
  String get remoteErrorAuthExpired =>
      'Connection authorization expired. Please reauthorize.';

  @override
  String get remoteErrorNetworkUnavailable =>
      'Unable to connect. Check your network and retry.';

  @override
  String get remoteErrorDropboxNotConfigured =>
      'Dropbox authorization is not configured in this build';

  @override
  String get remoteErrorBusy => 'Connection is in use. Try again shortly.';

  @override
  String get remoteErrorTlsFailed =>
      'Unable to establish a secure connection. Check the server certificate.';

  @override
  String get remoteErrorInvalidPath => 'Invalid remote path';

  @override
  String get remoteErrorInvalidResponse =>
      'Received an unreadable response from the server';

  @override
  String get remoteErrorTooLarge => 'Remote data exceeds the size limit';

  @override
  String get remoteErrorInvalidConnection =>
      'Invalid connection details. Check and retry.';

  @override
  String get remoteErrorNotStarted =>
      'Operation has not started. Please retry.';

  @override
  String get remoteErrorKeychain =>
      'Unable to save or read connection credentials';

  @override
  String get remoteErrorStorage => 'Unable to save or read connection settings';

  @override
  String get remoteErrorNotFound => 'Remote file not found';

  @override
  String get remoteErrorUnsupported =>
      'This operation is not supported for this connection';

  @override
  String get relocateErrorNotFound => 'Original vault file not found';

  @override
  String get relocateErrorBusy =>
      'Save or finish pending changes, or lock the vault, before moving.';

  @override
  String get relocateErrorInstallDirectory =>
      'Cannot move a vault into the app installation directory';

  @override
  String get relocateErrorNotWritable =>
      'Destination directory is not writable. Choose another location.';

  @override
  String get relocateErrorSameLocation =>
      'Destination is the same as the current location';

  @override
  String get relocateErrorInvalidPath => 'Invalid destination path';

  @override
  String get relocateErrorWriteFailed =>
      'Failed to write destination file. Original file was unchanged.';

  @override
  String get relocateErrorVerifyFailed =>
      'Failed to verify the copied file. Original file was kept.';

  @override
  String get relocateErrorHeaderInvalid =>
      'Could not parse the vault header. Original file was kept.';

  @override
  String get relocateErrorStorageFailed =>
      'Failed to update the vault index. Original file was kept.';

  @override
  String get relocateErrorRemote =>
      'Cloud storage read/write failed. Check network or authorization and retry.';

  @override
  String get shellGeneratorClose => 'Close password generator';

  @override
  String get shellCopyFailed => 'Copy failed. Please retry.';

  @override
  String get shellAttachmentSaved => 'Attachment saved';

  @override
  String get shellAttachmentPermissionDenied =>
      'Permission denied saving to this location. Check permissions or choose another folder.';

  @override
  String get shellAttachmentNotFound =>
      'Destination or attachment not found. Please retry.';

  @override
  String get shellAttachmentTooLarge =>
      'Attachment exceeds the destination size limit. Choose another location.';

  @override
  String get shellAttachmentSaveFailed =>
      'Failed to save attachment. Check the destination and retry.';

  @override
  String get shellWebsiteOpenFailed =>
      'Unable to open URL. Check the URL format or default browser settings.';

  @override
  String get shellClipboardCleared => 'Clipboard cleared';

  @override
  String get shellRecentSaveFailed =>
      'Unable to update the recent vaults list. Your current vault is unaffected.';

  @override
  String get unlockOpenVault => 'Open vault…';

  @override
  String get unlockNewVault => 'New vault';

  @override
  String get unlockChecking => 'Checking…';

  @override
  String get unlockUnlocking => 'Unlocking…';

  @override
  String get unlockAction => 'Unlock';

  @override
  String get unlockMasterPassword => 'Master password';

  @override
  String get unlockHideMasterPassword => 'Hide master password';

  @override
  String get unlockShowMasterPassword => 'Show master password';

  @override
  String get unlockKeyFileOptional => 'Key file (optional)';

  @override
  String get unlockChooseKeyFile => 'Choose key file';

  @override
  String unlockReplaceKeyFile(String name) {
    return 'Change key file · $name';
  }

  @override
  String get unlockClearKeyFile => 'Remove key file';

  @override
  String get createDefaultKeyFileName => 'keyfile.keyx';

  @override
  String get createDirInstallError =>
      'Cannot write to this folder (app installation directory)';

  @override
  String get createDirInvalidError => 'Cannot write to this folder';

  @override
  String get createExistingKeyReadError => 'Unable to read key file';

  @override
  String get createNameRequired => 'Enter a name';

  @override
  String get createPasswordMismatch => 'Master passwords do not match';

  @override
  String get createAbandonTitle => 'Discard new vault?';

  @override
  String get createAbandonDetail => 'Your entered details will be lost';

  @override
  String get createAbandonCancel => 'Keep editing';

  @override
  String get createStepKeyFileTitle => 'Key file';

  @override
  String get createTitle => 'New vault';

  @override
  String get createDismissError => 'Dismiss error';

  @override
  String get createSubmitting => 'Creating…';

  @override
  String get createSubmit => 'Create vault';

  @override
  String get createConfirmPassword => 'Confirm master password';

  @override
  String get createShowConfirmPassword => 'Show confirm master password';

  @override
  String get createHideConfirmPassword => 'Hide confirm master password';

  @override
  String get createNoFolderSelected => 'No folder selected yet';

  @override
  String get createSaveTo => 'Save to';

  @override
  String get createChooseFolder => 'Choose folder…';

  @override
  String get createCheckingFolder => 'Checking folder…';

  @override
  String get createAddStorage => 'Add storage';

  @override
  String createLocalWithPath(String path) {
    return 'Local · $path';
  }

  @override
  String get createNoFolder => 'No folder selected';

  @override
  String get createSameDirHint => 'Recommend storing separately from the vault';

  @override
  String get createNoKeyFileSelected => 'No key file selected';

  @override
  String get createChooseFile => 'Choose file…';

  @override
  String get createKeyModeNone => 'Do not use a key file';

  @override
  String get createKeyModeGenerate => 'Generate a new key file';

  @override
  String createKeyModeGenerateSubtitle(String name) {
    return 'Creates $name (stored locally only)';
  }

  @override
  String get createKeyModeExisting => 'Use an existing key file';

  @override
  String get remoteConnectionMissing =>
      'This connection was deleted or does not exist. Go back and select another.';

  @override
  String get remoteBusyReauthDropbox => 'Reauthorizing Dropbox…';

  @override
  String get remoteBusyOpenVault => 'Opening remote vault…';

  @override
  String remoteConnectingLabel(String label) {
    return 'Connecting to $label…';
  }

  @override
  String get remoteStorageActions => 'Storage actions';

  @override
  String get remoteBrowseFolders => 'Browse folders';

  @override
  String get remoteBrowseVaults => 'Browse vaults';

  @override
  String get remoteDeleteStorage => 'Delete storage';

  @override
  String remoteStorageActionFor(String name) {
    return 'Storage actions · $name';
  }

  @override
  String get remoteAuthExpiredChip => 'Reauth required';

  @override
  String remoteReauthLabel(String name) {
    return 'Reauthorizing $name…';
  }

  @override
  String get remoteDropboxDisabledTip =>
      'Dropbox App Key is not configured. Go to Settings → Advanced to configure it.';

  @override
  String get remoteDropboxDisabledTipLabel =>
      'View Dropbox configuration notice';

  @override
  String get remoteDropboxUnconfigured => 'Dropbox (App Key not configured)';

  @override
  String get remoteCloudStorage => 'Cloud storage';

  @override
  String get remoteDropboxAppKeyRequired => 'Configure Dropbox App Key first';

  @override
  String get remoteConfigure => 'Configure';

  @override
  String get remoteTitlePickFolder => 'Choose storage location';

  @override
  String get remoteTitleOpenVault => 'Open vault';

  @override
  String get remoteTitleWebdavAdd => 'Add WebDAV';

  @override
  String get remoteTitleChooseVault => 'Choose vault';

  @override
  String get remoteBackToBrowser => 'Back to vault picker';

  @override
  String get remoteBackToStorage => 'Back to storage';

  @override
  String get remoteSwitchStorage => 'Switch storage';

  @override
  String get remoteCloseAddStorage => 'Close add storage';

  @override
  String get remoteClosePickFolder => 'Close storage location picker';

  @override
  String get remoteCloseOpenVault => 'Close open vault';

  @override
  String get remoteUseThisFolder => 'Use this folder';

  @override
  String get remoteStorageAdded => 'Storage added';

  @override
  String get remoteDeleteConfirmTitle => 'Delete storage?';

  @override
  String get remoteDeleteConfirmDetail =>
      'Removes it from Keeva only. Cloud files are not deleted.';

  @override
  String get remoteDeleteConfirmAffected =>
      'These vaults will also be removed from your list. Cloud files are unaffected.';

  @override
  String get remoteWebdavName => 'Name';

  @override
  String get remoteWebdavNameError => 'Check the name';

  @override
  String get remoteWebdavUrl => 'HTTPS URL';

  @override
  String get remoteWebdavCredentialsError => 'Check username and password';

  @override
  String get remoteWebdavCredentialsFormatError =>
      'Check username and password format';

  @override
  String get remoteWebdavShowPassword => 'Show password';

  @override
  String get remoteWebdavHidePassword => 'Hide password';

  @override
  String get remoteWebdavUpdatingAuth => 'Updating WebDAV authorization…';

  @override
  String get remoteWebdavConnecting => 'Connecting to WebDAV…';

  @override
  String get remoteWebdavUpdateAuth => 'Update authorization';

  @override
  String get remoteDropboxStatusCustom => 'Current: Custom';

  @override
  String get remoteDropboxStatusBuiltin => 'Current: Built-in';

  @override
  String get remoteDropboxStatusUnconfigured => 'Current: Not configured';

  @override
  String get remoteDropboxStatusUnconfiguredLong =>
      'Current: Not configured (Dropbox unavailable)';

  @override
  String get remoteDropboxConfigure => 'Configure…';

  @override
  String get remoteDropboxCloseDialog => 'Close Dropbox App Key settings';

  @override
  String get remoteDropboxRedirectCopied => 'Redirect URI copied';

  @override
  String get remoteDropboxRedirectCopyFailed =>
      'Failed to copy redirect URI. Select and copy it manually.';

  @override
  String get remoteDropboxKeyRequired => 'Enter an App Key';

  @override
  String get remoteDropboxResetDone => 'Restored default App Key';

  @override
  String get remoteDropboxClearedDone => 'Cleared custom App Key';

  @override
  String get remoteDropboxSavedDone => 'Saved Dropbox App Key';

  @override
  String get remoteDropboxSaveFailed =>
      'Failed to save. Please try again later.';

  @override
  String get remoteDropboxKeyInvalid =>
      'Invalid App Key format. Do not include spaces.';

  @override
  String get remoteDropboxLockFirst => 'Lock the active Dropbox vault first';

  @override
  String get remoteDropboxResetDefault => 'Restore default';

  @override
  String get remoteDropboxClearCustom => 'Clear custom';

  @override
  String get remoteDropboxRedirectLabel => 'Redirect URI';

  @override
  String get remoteDropboxRedirectCopy => 'Copy redirect URI';

  @override
  String get remoteDropboxRedirectHelper =>
      'Add this URI as an OAuth redirect URI in the Dropbox Developer Console';

  @override
  String get remoteDropboxLockFirstDetail =>
      'Lock the active Dropbox vault before editing';

  @override
  String get remoteDropboxChangeUnavailable =>
      'Unable to change Dropbox App Key right now. Try again later.';

  @override
  String get remoteDropboxChangeUnavailableShort =>
      'Dropbox App Key cannot be changed right now';

  @override
  String get remoteDropboxCustomKeyLabel => 'Custom App Key';

  @override
  String get autofillPairingTitle => 'Allow a new Chrome extension connection?';

  @override
  String autofillPairingSubject(String id) {
    return 'Extension ID: $id';
  }

  @override
  String get autofillPairingDetail =>
      'Only allow this if you just clicked the Chrome extension. Once allowed, it can autofill while unlocked.';

  @override
  String get autofillPairingFailed =>
      'Failed to process Chrome extension authorization. Please retry.';

  @override
  String get autofillPasskeyTitle => 'Passkey';

  @override
  String get autofillPasskeyExpired =>
      'Passkey request expired and was reloaded';

  @override
  String get autofillPasskeyAssertFailed =>
      'Unable to complete passkey verification. Please retry.';

  @override
  String get autofillPasskeyPrepareFailed =>
      'Unable to prepare passkey request. Please retry.';

  @override
  String get autofillPasskeySavedNoCallback =>
      'Passkey saved to your vault, but could not return to the app or site. Check whether it succeeded.';

  @override
  String get autofillPasskeySaveFailedNoCallback =>
      'Failed to save passkey. No registration result was returned to the site.';

  @override
  String get autofillPasskeySaveFailed =>
      'Failed to save passkey. Please retry.';

  @override
  String get autofillConfirmTitle => 'Confirm autofill?';

  @override
  String autofillConfirmDetail(String target) {
    return 'Fill this entry into $target';
  }

  @override
  String get autofillConfirmAction => 'Fill';

  @override
  String get autofillMatchExpired => 'Matches expired and were refreshed';

  @override
  String get autofillMissingFields =>
      'This entry is missing fields required by this form. Complete them in Keeva first.';

  @override
  String get autofillFillFailed => 'Unable to complete autofill. Please retry.';

  @override
  String get autofillCurrentApp => 'Current app';

  @override
  String get autofillMatchApp => 'App match';

  @override
  String get autofillMatchHost => 'Exact match';

  @override
  String get autofillMatchSite => 'Same domain';

  @override
  String get autofillMatchManual => 'Manual search';

  @override
  String autofillMatchWithTotp(String level) {
    return '$level · Has code';
  }

  @override
  String get autofillUnlockTitle => 'Unlock Keeva';

  @override
  String get autofillOpenMainToCreate =>
      'Open Keeva to create a new vault first';

  @override
  String get autofillSelectEntryTitle => 'Choose entry';

  @override
  String get autofillRequestSource => 'Requested by';

  @override
  String get autofillMatchedEntries => 'Matching entries';

  @override
  String get autofillSearchResults => 'Search results';

  @override
  String get autofillSearchHint => 'Search entries';

  @override
  String get autofillClearSearch => 'Clear search';

  @override
  String get autofillNoMatches => 'No matching entries';

  @override
  String autofillNoSearchResults(String keyword) {
    return 'No entries matching “$keyword”';
  }

  @override
  String get autofillNoMatchesSearchHint =>
      'No matching entries. Enter a keyword to search.';

  @override
  String get autofillSettingsUpdateFailed =>
      'Failed to update autofill settings';

  @override
  String get autofillRevokeTitle => 'Revoke browser authorization?';

  @override
  String get autofillRevokeDetail =>
      'You will need to authorize it again after revoking';

  @override
  String get autofillRevokeAction => 'Revoke';

  @override
  String get autofillServiceStopped => 'Service not running';

  @override
  String get autofillChromeExtensionTitle => 'Chrome extension';

  @override
  String get autofillBrowserTitle => 'Browser autofill';

  @override
  String get autofillAuthorizedBrowsersTitle => 'Authorized browsers';

  @override
  String get autofillRefreshing => 'Refreshing…';

  @override
  String get autofillNoAuthorizedExtensions => 'No authorized extensions';

  @override
  String get autofillIssueSecureStore =>
      'Unable to access system secure storage';

  @override
  String get autofillIssueStartFailed => 'Autofill service failed to start';

  @override
  String get autofillIssueConnectFailed =>
      'Unable to connect to autofill service';

  @override
  String get autofillAndroidOpenFailed =>
      'Unable to open. Enable it in system settings.';

  @override
  String get autofillAndroidChromeOpenFailed =>
      'Unable to open Chrome settings. Enable “Autofill using another service” in Chrome.';

  @override
  String get autofillAndroidChecking => 'Checking…';

  @override
  String get autofillAndroidUnavailable => 'Unable to read status';

  @override
  String get autofillAndroidEnabled => 'Enabled';

  @override
  String get autofillAndroidDisabled => 'Not enabled';

  @override
  String get autofillAndroidSectionTitle => 'System autofill';

  @override
  String get autofillAndroidSubtitle =>
      'Responds only to system autofill requests';

  @override
  String get autofillAndroidOpenSettings => 'Open system settings';

  @override
  String get autofillAndroidChromeEnabled =>
      'Chrome third-party autofill enabled';

  @override
  String get autofillAndroidChromeDisabled =>
      'Chrome third-party autofill not enabled';

  @override
  String get autofillAndroidChromeEnabledDesc =>
      'Native third-party autofill is enabled in Chrome';

  @override
  String get autofillAndroidChromeDisabledDesc =>
      'Enable “Autofill using another service” in Chrome settings and restart Chrome';

  @override
  String get autofillAndroidOpenChromeSettings => 'Open Chrome settings';

  @override
  String autofillExtensionRowLabel(String id) {
    return 'Chrome extension · $id';
  }

  @override
  String get passkeyBlockReadOnly => 'Vault is read-only';

  @override
  String get passkeyBlockSaveBlocked => 'Unfinished changes exist';

  @override
  String get passkeyBlockExcluded => 'A passkey already exists for this site';

  @override
  String get passkeyErrorLocked => 'Vault is locked';

  @override
  String get passkeyErrorUnsupported => 'This passkey request is not supported';

  @override
  String get passkeyErrorUnsupportedAlgorithm =>
      'This site\'s algorithm is not supported';

  @override
  String get passkeyErrorNoMatch => 'No matching passkey';

  @override
  String get passkeyErrorExpired => 'Request expired. Please retry.';

  @override
  String get passkeyErrorSaveFailed => 'Save failed';

  @override
  String get passkeyErrorReadbackUncertain => 'Save status unconfirmed';

  @override
  String get passkeyErrorUnavailable => 'Unable to complete request right now';

  @override
  String passkeyUnverifiedSourceWithPackage(String package) {
    return 'Unverified source · $package';
  }

  @override
  String get passkeyUnverifiedSource => 'Unverified source';

  @override
  String get passkeyChooseAccount => 'Choose account';

  @override
  String get passkeySaveTitle => 'Save passkey';

  @override
  String get passkeyPreparing => 'Preparing…';

  @override
  String get passkeySaving => 'Saving…';

  @override
  String get passkeyCannotSave => 'Cannot save right now';

  @override
  String get passkeyExistingEntries => 'Existing entries';

  @override
  String passkeyCandidateHasKeyA11y(String title) {
    return '$title, has passkey';
  }

  @override
  String get passkeyHasKeyChip => 'Has key';

  @override
  String get passkeyNewEntry => 'New entry';

  @override
  String get passkeyCollapseEditInfo => 'Collapse details';

  @override
  String get passkeyExpandEditInfo => 'Expand details';

  @override
  String get passkeyEditInfo => 'Edit details';

  @override
  String get passkeyOverwriteTitle => 'Replace passkey?';

  @override
  String get passkeyOverwriteDetail =>
      'The previous passkey will remain in history.';

  @override
  String get settingsPreferenceSaveFailed =>
      'Unable to save this setting. Previous value restored. Try again later.';

  @override
  String get settingsOpenVaultFirst => 'Open and unlock a vault first';

  @override
  String get settingsCloseTitle => 'Close settings';

  @override
  String get settingsBackTitle => 'Back to settings';

  @override
  String get settingsCategoriesLabel => 'Settings categories';

  @override
  String get settingsGroupPreferences => 'Preferences';

  @override
  String get settingsGroupData => 'Data';

  @override
  String settingsGroupCurrentVault(String name) {
    return 'Current vault · $name';
  }

  @override
  String get settingsGroupSystem => 'System';

  @override
  String get settingsCategoryAppearance => 'Appearance';

  @override
  String get settingsCategorySecurity => 'Security';

  @override
  String get settingsCategoryAutofill => 'Autofill';

  @override
  String get settingsCategoryVaults => 'Vaults';

  @override
  String get settingsCategoryStorage => 'Storage';

  @override
  String get settingsCategoryAdvanced => 'Advanced';

  @override
  String get settingsCategoryAbout => 'About';

  @override
  String get settingsCategoryGeneral => 'General';

  @override
  String get settingsCategoryCredentials => 'Password & key';

  @override
  String get settingsCategoryTransfer => 'Import & export';

  @override
  String settingsMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutes',
      one: '$minutes minute',
    );
    return '$_temp0';
  }

  @override
  String settingsSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds',
      one: '$seconds second',
    );
    return '$_temp0';
  }

  @override
  String get settingsUnlockLandingAll => 'All';

  @override
  String get settingsUnlockLandingTotp => 'Codes';

  @override
  String get settingsUnlockLandingLastSection => 'Last section';

  @override
  String settingsSummarySecurityWithQuick(String idle, String clipboard) {
    return 'Quick unlock · Idle $idle · Clipboard $clipboard';
  }

  @override
  String settingsSummarySecurity(String idle, String clipboard) {
    return 'Idle $idle · Clipboard $clipboard';
  }

  @override
  String get settingsSummaryAutofill => 'System autofill and passkeys';

  @override
  String settingsSummaryVaultCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count vaults',
      one: '$count vault',
      zero: 'No vaults',
    );
    return '$_temp0';
  }

  @override
  String settingsSummaryStorageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cloud storages',
      one: '$count cloud storage',
      zero: 'No cloud storage',
    );
    return '$_temp0';
  }

  @override
  String settingsSummaryHistoryMax(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Keep $count history versions',
      one: 'Keep $count history version',
    );
    return '$_temp0';
  }

  @override
  String get settingsSummaryHistoryEnabled => 'Keep history versions';

  @override
  String get settingsSummaryHistoryDisabled => 'History disabled';

  @override
  String get settingsSummaryCredsWithKey => 'Master password · Key file';

  @override
  String get settingsSummaryDiagnosticsEnabled => 'Logging on';

  @override
  String get settingsSummaryDiagnosticsDisabled => 'Logging off';

  @override
  String get settingsSummaryDiagnosticsHasLogs => 'Logs available';

  @override
  String get settingsSummaryDiagnosticsReadFailed =>
      'Failed to read log status';

  @override
  String get settingsSectionQuickUnlock => 'Quick unlock';

  @override
  String get settingsSectionAutoLock => 'Auto-lock';

  @override
  String get settingsSectionClipboard => 'Clipboard';

  @override
  String get settingsSectionStartup => 'Startup';

  @override
  String get settingsUnlockLandingTitle => 'Default view after unlock';

  @override
  String get settingsQuickUnlockChecking => 'Checking quick unlock status…';

  @override
  String settingsQuickUnlockBiometricPaused(String name) {
    return '$name · Biometrics temporarily unavailable';
  }

  @override
  String settingsQuickUnlockUnlockWithPassword(String name) {
    return 'Unlock “$name” with your master password first';
  }

  @override
  String settingsQuickUnlockCannotModify(String name) {
    return '$name · Quick unlock cannot be changed right now';
  }

  @override
  String get settingsIdleLockTitle => 'Lock when idle';

  @override
  String get settingsLockOnScreen => 'Lock when screen locks';

  @override
  String get settingsLockOnScreenOrSleep => 'Lock on screen lock or sleep';

  @override
  String get settingsClipboardAutoClearTitle => 'Clear clipboard automatically';

  @override
  String get settingsStorageReauthFailed =>
      'Reauthorization failed. Try again later.';

  @override
  String get settingsVaultCloseDetail => 'Close vault details';

  @override
  String get settingsVaultRemoveTitle => 'Remove vault?';

  @override
  String get settingsVaultRemoveLocalDetail =>
      'Removes from list only. Local file is not deleted.';

  @override
  String get settingsVaultRemoveRemoteDetail =>
      'Removes from list only. Cloud file is unaffected.';

  @override
  String settingsVaultActionFor(String name) {
    return 'Vault actions · $name';
  }

  @override
  String get diagnosticsToggleFailed =>
      'Unable to update logging switch. Try again later.';

  @override
  String get diagnosticsNoLogs => 'No logs to export';

  @override
  String get diagnosticsBusy => 'Processing logs. Try again later.';

  @override
  String get diagnosticsUnavailable =>
      'Diagnostics service is unavailable. Restart the app and retry.';

  @override
  String get diagnosticsPermissionDenied =>
      'Read/write permission denied. Check log folder or destination permissions.';

  @override
  String get diagnosticsExportFailed =>
      'Failed to export diagnostic logs. Try again later.';

  @override
  String get diagnosticsExported => 'Diagnostic logs exported';

  @override
  String get diagnosticsExportUncertain =>
      'Could not confirm export succeeded. Check the destination file.';

  @override
  String get diagnosticsClearTitle => 'Clear diagnostic logs?';

  @override
  String get diagnosticsClearDetailRecording =>
      'Deletes all local logs permanently. Logging is currently on, so new logs will be created.';

  @override
  String get diagnosticsClearDetail => 'Deletes all local logs permanently.';

  @override
  String get diagnosticsClearAction => 'Clear logs';

  @override
  String get diagnosticsCleared => 'Diagnostic logs cleared';

  @override
  String get diagnosticsClearPartial =>
      'Could not clear all diagnostic logs. Some files may remain. Try again later.';

  @override
  String get diagnosticsClearing => 'Clearing…';

  @override
  String get diagnosticsNoLogsStatus => 'No logs';

  @override
  String get diagnosticsStatusFailed => 'Unable to read log status';

  @override
  String get diagnosticsTitle => 'Diagnostic logs';

  @override
  String get diagnosticsFooter =>
      'Diagnostic logs are stored locally and exclude passwords and file paths.';

  @override
  String get diagnosticsRecording => 'Record logs';

  @override
  String get diagnosticsStatusFailedHint =>
      'Check local storage status and retry';

  @override
  String get updateInstall => 'Install update';

  @override
  String get updateInstallAndRestart => 'Install and restart';

  @override
  String get updateErrorNetwork => 'Network connection failed';

  @override
  String get updateErrorTimeout => 'Connection timed out';

  @override
  String get updateErrorSignatureInvalid => 'Signature verification failed';

  @override
  String get updateErrorKeyNotConfigured =>
      'Update public key is not configured';

  @override
  String get updateErrorManifestInvalid => 'Invalid update manifest';

  @override
  String get updateErrorArtifactMissing =>
      'No installer available for this platform';

  @override
  String get updateErrorDownloadTooLarge => 'Installer exceeds the size limit';

  @override
  String get updateErrorChecksumMismatch => 'File checksum verification failed';

  @override
  String get updateErrorCancelled => 'Download cancelled';

  @override
  String get updateErrorHostNotAllowed => 'Untrusted update host';

  @override
  String get updateErrorInstallFailed => 'Failed to launch installer';

  @override
  String get updateErrorUnsupported =>
      'Automatic updates are not supported on this platform';

  @override
  String get updateErrorIo => 'Failed to read or write update files';

  @override
  String get updateErrorCheckFailed => 'Failed to check for updates';

  @override
  String get updateActionFailed => 'Update action failed';

  @override
  String get updateSaveSettingFailed => 'Unable to save setting';

  @override
  String updateVersionUpToDate(String version) {
    return '$version · Up to date';
  }

  @override
  String updateVersionChecking(String version) {
    return '$version · Checking…';
  }

  @override
  String get updateCheckButton => 'Check for updates';

  @override
  String get updateAutoCheckTitle => 'Check for updates automatically';

  @override
  String get updateCheckingLabel => 'Checking for updates';

  @override
  String updateNewVersion(String version) {
    return 'New version v$version';
  }

  @override
  String get updateAvailableFallback => 'Update available';

  @override
  String get updateNowButton => 'Update now';

  @override
  String get updateVerifying => 'Verifying…';

  @override
  String get updateVerifyingLabel => 'Verifying';

  @override
  String updateReadyVersion(String version) {
    return 'v$version ready';
  }

  @override
  String get updateReadyFallback => 'Update ready';

  @override
  String get updateInstalling => 'Installing…';

  @override
  String get updateInstallingLabel => 'Installing';

  @override
  String get updateFallbackOpenedTitle => 'Download page opened';

  @override
  String get updateFallbackOpenedBody => 'Finish downloading in your browser';

  @override
  String get updateRecheckButton => 'Check again';

  @override
  String get updatePermissionTitle => 'Install permission required';

  @override
  String get updatePermissionBody =>
      'Allow installing unknown apps in system settings';

  @override
  String get updateCheckFailedTitle => 'Check failed';

  @override
  String updateDownloadingVersion(String version) {
    return 'Downloading v$version';
  }

  @override
  String get updateDownloadingFallback => 'Downloading…';

  @override
  String get updateDownloadProgressLabel => 'Download progress';
}
