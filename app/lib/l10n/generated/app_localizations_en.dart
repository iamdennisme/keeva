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

  @override
  String get commonDone => 'Done';

  @override
  String get commonConfirm => 'Confirm';

  @override
  String get commonCreate => 'Create';

  @override
  String get commonChoose => 'Choose';

  @override
  String get commonChooseEllipsis => 'Choose…';

  @override
  String get commonPleaseWait => 'Please wait';

  @override
  String get commonOperationFailedRetry =>
      'Action failed. Please try again later.';

  @override
  String get commonCopied => 'Copied';

  @override
  String get commonUnknown => 'Unknown';

  @override
  String get commonTimeUnknown => 'Unknown time';

  @override
  String get commonUntitledParen => '(Untitled)';

  @override
  String get commonVaultRoot => 'Vault root';

  @override
  String get commonUnnamedGroup => 'Untitled group';

  @override
  String get commonGroup => 'Group';

  @override
  String get commonGroups => 'Groups';

  @override
  String get commonTags => 'Tags';

  @override
  String get commonAttachments => 'Attachments';

  @override
  String get commonHistoryVersions => 'History';

  @override
  String get commonSaveFailed => 'Save failed';

  @override
  String get commonActionFailed => 'Action failed';

  @override
  String get commonRetrySave => 'Retry save';

  @override
  String get commonSavingEllipsis => 'Saving…';

  @override
  String get commonPreparingEllipsis => 'Preparing…';

  @override
  String get commonOperation => 'Actions';

  @override
  String get commonCustomField => 'Custom field';

  @override
  String get commonFieldName => 'Field name';

  @override
  String get commonNoChanges => 'No changes';

  @override
  String get commonKeepEditing => 'Keep editing';

  @override
  String get commonAll => 'All';

  @override
  String get commonFavorites => 'Favorites';

  @override
  String get commonFavorited => 'Favorited';

  @override
  String get commonRecycleBin => 'Recycle Bin';

  @override
  String get commonTotp => 'One-time codes';

  @override
  String get commonPasskey => 'Passkey';

  @override
  String get commonNotSet => 'Not set';

  @override
  String get commonAlreadySet => 'Set';

  @override
  String get commonKeepUnchanged => 'Keep current';

  @override
  String get commonOffline => 'Offline';

  @override
  String get commonOfflineCacheReadOnly => 'Offline cache · Read-only';

  @override
  String get commonKeyFile => 'Key file';

  @override
  String get commonCurrentMasterPassword => 'Current master password';

  @override
  String get commonNewMasterPassword => 'New master password';

  @override
  String get commonSaveBlockedReload =>
      'There is an unresolved save conflict. Reload the vault first.';

  @override
  String get commonSaveUnsupportedLocation =>
      'Saving is not supported at this location';

  @override
  String get commonUndo => 'Undo';

  @override
  String get commonRedo => 'Redo';

  @override
  String get commonLock => 'Lock';

  @override
  String get commonSettings => 'Settings';

  @override
  String get commonSearch => 'Search';

  @override
  String get commonView => 'View';

  @override
  String get commonExport => 'Export';

  @override
  String get commonImport => 'Import';

  @override
  String commonRemoveWithName(String name) {
    return 'Remove $name';
  }

  @override
  String commonShowField(String label) {
    return 'Show $label';
  }

  @override
  String commonHideField(String label) {
    return 'Hide $label';
  }

  @override
  String commonCopyField(String label) {
    return 'Copy $label';
  }

  @override
  String get draftIssueStale => 'This draft has expired. Reopen the entry.';

  @override
  String get draftIssueBusy => 'Saving draft. Please try again shortly.';

  @override
  String get draftIssueUnavailable =>
      'Cannot edit this vault right now. Check if it is read-only or locked.';

  @override
  String get draftIssueAlreadyOpen =>
      'Another draft is already open. Save or discard it first.';

  @override
  String get draftIssueInvalidField =>
      'Invalid field value. Check and try again.';

  @override
  String get draftIssueDuplicateField =>
      'A field with this name already exists.';

  @override
  String get draftIssueInvalidGroup =>
      'This group is unavailable. Choose another.';

  @override
  String get draftIssueInvalidTag => 'Invalid tag name. Check and try again.';

  @override
  String get draftIssueInvalidTotp =>
      'Invalid verification code configuration. Check the secret or URL.';

  @override
  String get draftIssueReplaceAttachment =>
      'An attachment with this name already exists. Choose whether to replace it.';

  @override
  String get draftIssueAttachmentExpired =>
      'The selected attachment expired. Choose it again.';

  @override
  String get draftIssueTitleRequired => 'Enter an entry title';

  @override
  String get draftIssueTemplateWouldRemoveFields =>
      'Changing the entry type will remove filled fields.';

  @override
  String get draftIssueLimit =>
      'Draft exceeds the size limit. Shorten the content and try again.';

  @override
  String get draftIssueProtectionFailed =>
      'Could not protect this change. Try again.';

  @override
  String get draftSaveIssueBusy => 'Saving. Please wait.';

  @override
  String get draftSaveIssueUnavailable =>
      'Cannot save this vault right now. Check its status and try again.';

  @override
  String get draftSaveIssueExpired => 'This action has expired. Try again.';

  @override
  String get draftSaveIssueNoChanges => 'No changes to save';

  @override
  String get draftSaveIssueConflict =>
      'Vault version conflict. Changes were not saved. Reload the vault.';

  @override
  String get draftSaveIssueExternalModification =>
      'The vault was modified by another app. Changes were not saved.';

  @override
  String get draftSaveIssueNotFound =>
      'Vault file not found. Changes were not saved. Verify its location.';

  @override
  String get draftSaveIssueAlreadyExists =>
      'A file with this name already exists here. Choose another name.';

  @override
  String get draftSaveIssuePermissionDenied =>
      'No permission to save this file. Check permissions and try again.';

  @override
  String get draftSaveIssueLimit =>
      'Changes exceed the size limit. Shorten the content and try again.';

  @override
  String get draftSaveIssueCandidate =>
      'Could not build the data to save. Changes were not saved. Check your input.';

  @override
  String get draftSaveIssueWriteFailed =>
      'Write failed. Changes were not saved. Check disk space or connection.';

  @override
  String get draftSaveIssueReadFailed =>
      'Could not read the vault file. Check its status and try again.';

  @override
  String get draftSaveIssueReadbackUnavailable =>
      'Could not confirm whether the last save succeeded. Check the save result.';

  @override
  String get draftSaveIssueOutcomeUncertain =>
      'Could not confirm whether the last save succeeded. Reload to verify.';

  @override
  String get draftSaveIssueInvalidLibraryName => 'Enter a valid vault name';

  @override
  String get draftSaveIssueInvalidHistoryLimit => 'Enter a valid history limit';

  @override
  String get draftSaveIssueConfirmationRequired =>
      'Confirm deleting old history versions';

  @override
  String get draftSaveIssueEmptyCredential => 'Enter a new master password';

  @override
  String get draftSaveIssueCurrentCredentialRequired =>
      'Enter your current master password';

  @override
  String get draftSaveIssueCredentialTooLong =>
      'Master password exceeds the length limit. Shorten it and try again.';

  @override
  String get draftSaveIssueCredentialConfirmationMismatch =>
      'The new master passwords do not match. Try again.';

  @override
  String get draftSaveIssueCurrentCredentialRejected =>
      'Current master password is incorrect. Try again.';

  @override
  String get draftSaveIssueCredentialKeyFileFailed =>
      'Could not read the key file. Choose another file.';

  @override
  String get draftSaveIssueCredentialSameFile =>
      'The vault file cannot be used as a key file. Choose another file.';

  @override
  String get draftAttachmentErrorNotFound =>
      'The selected file no longer exists';

  @override
  String get draftAttachmentErrorPermissionDenied =>
      'No permission to read this attachment';

  @override
  String get draftAttachmentErrorTooLarge =>
      'Attachment exceeds the size limit';

  @override
  String get draftAttachmentErrorGeneric =>
      'Could not read the attachment. Choose another file.';

  @override
  String get draftCannotAddField => 'Could not add field';

  @override
  String get workspaceDraftResumeFailed =>
      'Could not restore the previous unsaved draft. Review the entry before editing.';

  @override
  String get workspaceRecycleSearchUnsupported =>
      'Search is not available in the Recycle Bin';

  @override
  String workspaceRestoredTo(String destination) {
    return 'Restored to \"$destination\"';
  }

  @override
  String get workspaceRememberScopeFailed =>
      'Could not save browsing position. Entries are unaffected.';

  @override
  String get workspaceReloadTitle => 'Reload vault?';

  @override
  String get workspaceReloadDetail =>
      'Reloading the vault will discard unsaved changes.';

  @override
  String get workspaceLockConfirmTitle => 'Lock vault?';

  @override
  String get workspaceLockConfirmDetail =>
      'Unsaved changes will be discarded when locked.';

  @override
  String get workspaceLockConfirmAction => 'Discard and lock';

  @override
  String get workspaceCloseReaderMedia => 'Close reader panel';

  @override
  String get workspaceUndoProgress => 'Undoing…';

  @override
  String get workspaceRedoProgress => 'Redoing…';

  @override
  String get workspaceCloseGenerator => 'Close password generator';

  @override
  String get workspaceCancelOperation => 'Cancel action';

  @override
  String get workspaceCloseTotpSetup => 'Close add verification code';

  @override
  String get workspaceCloseTagFilter => 'Close tag filter';

  @override
  String get workspaceNavMenuLabel => 'Navigation menu';

  @override
  String get structureIssueWriteRestricted =>
      'This vault is read-only and cannot be edited';

  @override
  String get structureIssueInvalidName =>
      'Enter a valid group name (cannot be empty or exceed the length limit)';

  @override
  String get structureIssueEmpty => 'Recycle Bin is empty';

  @override
  String get structureIssueLimit =>
      'This action exceeds the vault capacity limit. Reduce items and try again.';

  @override
  String get structureIssueChooseDestination =>
      'Choose a valid destination group';

  @override
  String get structureIssueExpired => 'This action has expired';

  @override
  String structureCountGroups(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count groups',
      one: '$count group',
    );
    return '$_temp0';
  }

  @override
  String structureCountEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '$count entry',
    );
    return '$_temp0';
  }

  @override
  String structureCountGroupsAndEntries(String groups, String entries) {
    return '$groups and $entries';
  }

  @override
  String get structureConfirmEmptyAll =>
      'This will permanently empty everything in the Recycle Bin and cannot be undone.';

  @override
  String structureConfirmEmptyTarget(String target) {
    return 'This will permanently delete $target (including history and attachments) from the Recycle Bin and cannot be undone.';
  }

  @override
  String get structureConfirmDeleteThis =>
      'This item will be permanently deleted and cannot be undone.';

  @override
  String structureConfirmDeleteTargetWithEntries(String target) {
    return 'This will permanently delete $target (including history and attachments) and cannot be undone.';
  }

  @override
  String structureConfirmDeleteTarget(String target) {
    return 'This will permanently delete $target and cannot be undone.';
  }

  @override
  String get structureConfirmTrashSimple =>
      'You can restore it from the Recycle Bin.';

  @override
  String structureConfirmTrashTarget(String target) {
    return 'This will move $target to the Recycle Bin. You can restore it anytime.';
  }

  @override
  String get structurePickRestoreLocation => 'Choose restore location';

  @override
  String get structureMoveGroup => 'Move group';

  @override
  String get structureMoveEntry => 'Move entry';

  @override
  String get structureRestoreHere => 'Restore here';

  @override
  String get structureMoveHere => 'Move here';

  @override
  String get structureDestinationInvalid =>
      'This group cannot be used as the destination';

  @override
  String get structureParentGroup => 'Parent folder';

  @override
  String get structureGroupName => 'Group name';

  @override
  String get structureConfirmEmptyTitle => 'Empty Recycle Bin?';

  @override
  String get structureConfirmDeleteTitle => 'Delete permanently?';

  @override
  String get structureConfirmTrashTitle => 'Move to Recycle Bin?';

  @override
  String get structureActionEmpty => 'Empty Recycle Bin';

  @override
  String get structureActionDelete => 'Delete permanently';

  @override
  String get structureActionTrash => 'Move to Recycle Bin';

  @override
  String get structureActionEmptyEllipsis => 'Empty Recycle Bin…';

  @override
  String get structureActionDeleteEllipsis => 'Delete permanently…';

  @override
  String get structureActionTrashEllipsis => 'Move to Recycle Bin…';

  @override
  String get structureBusyEmpty => 'Emptying Recycle Bin…';

  @override
  String get structureBusyTrash => 'Moving to Recycle Bin…';

  @override
  String get structureBusyRestore => 'Restoring…';

  @override
  String get structureBusyMove => 'Moving…';

  @override
  String get structureBusyLoadingGroups => 'Loading groups…';

  @override
  String get structureRetryLoadGroups => 'Retry loading groups';

  @override
  String get structureSuccessCreateGroup => 'Group created';

  @override
  String get structureSuccessRenameGroup => 'Group renamed';

  @override
  String get structureSuccessMove => 'Moved';

  @override
  String get structureSuccessTrash => 'Moved to Recycle Bin';

  @override
  String get structureSuccessDelete => 'Deleted permanently';

  @override
  String get structureSuccessRestore => 'Restored';

  @override
  String get structureSuccessEmpty => 'Recycle Bin emptied';

  @override
  String get structureSuccessUndo => 'Undone';

  @override
  String get structureSuccessRedo => 'Redone';

  @override
  String get structureEntryActions => 'Entry actions';

  @override
  String get structureGroupActions => 'Group actions';

  @override
  String get structureMoveToGroup => 'Move to group';

  @override
  String get structureMoveEllipsis => 'Move…';

  @override
  String get structureNewSubgroup => 'New subgroup';

  @override
  String get structureNewSubgroupEllipsis => 'New subgroup…';

  @override
  String get structureRename => 'Rename';

  @override
  String get structureRenameEllipsis => 'Rename…';

  @override
  String get structureRenameGroup => 'Rename group';

  @override
  String get draftTemplateLogin => 'Login';

  @override
  String get draftTemplateSecureNote => 'Secure Note';

  @override
  String get draftTemplateBankCard => 'Bank Card';

  @override
  String get draftTemplateIdentity => 'Identity';

  @override
  String get draftTemplateServer => 'Server / SSH';

  @override
  String get draftProtectField => 'Protect this field';

  @override
  String get draftUnprotectField => 'Remove protection';

  @override
  String draftProtectFieldA11y(String label) {
    return 'Protect $label (hidden by default)';
  }

  @override
  String draftFieldMoreActions(String label) {
    return 'More actions for $label';
  }

  @override
  String get draftAddField => 'Add field';

  @override
  String get draftEmptyFieldsHint =>
      'No fields yet. Click \"Add field\" to add one.';

  @override
  String draftGroupA11y(String group) {
    return 'Group, $group';
  }

  @override
  String get draftChooseTemplateTitle => 'Choose entry type';

  @override
  String get draftSaveHintCustomDirty => 'Add or cancel the custom field first';

  @override
  String get draftSaveHintCustomOpen => 'Close the custom field panel first';

  @override
  String get draftSaveHintUnsubmitted =>
      'Resolve unconfirmed input before saving';

  @override
  String get draftDiscardTitle => 'Discard changes?';

  @override
  String get draftDiscardDetail => 'Unsaved changes will be lost.';

  @override
  String get draftDiscardAction => 'Discard changes';

  @override
  String get draftReplaceAttachmentTitle => 'Replace attachment?';

  @override
  String draftReplaceAttachmentDetail(String name) {
    return '$name\nThe existing attachment will be overwritten when saved.';
  }

  @override
  String get draftReplaceAttachmentAction => 'Overwrite';

  @override
  String get draftChangeTemplateTitle => 'Change entry type?';

  @override
  String draftChangeTemplateDetail(String template, String fields) {
    return 'Changing to \"$template\" will remove filled fields: $fields';
  }

  @override
  String get draftChangeTemplateAction => 'Change';

  @override
  String get draftRemovePasskeyTitle => 'Remove passkey?';

  @override
  String get draftRemovePasskeyDetail =>
      'The previous passkey will remain in history.';

  @override
  String get draftRemoveTotpTitle => 'Remove verification code?';

  @override
  String get draftRemoveTotpDetail =>
      'The verification code will be removed when saved.';

  @override
  String get draftRemoveAttachmentTitle => 'Remove attachment?';

  @override
  String draftRemoveAttachmentDetail(String name) {
    return '“$name” will be removed when saved.';
  }

  @override
  String get draftFieldRemoved => 'Removed';

  @override
  String get draftRemovePasskeyA11y => 'Remove passkey';

  @override
  String get draftSetTotp => 'Set up';

  @override
  String get draftRemoveTotpA11y => 'Remove verification code';

  @override
  String draftAttachmentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attachments',
      one: '$count attachment',
    );
    return '$_temp0';
  }

  @override
  String get draftAddAttachment => 'Add attachment';

  @override
  String draftAttachmentPendingOverwrite(String size) {
    return '$size · Will overwrite';
  }

  @override
  String draftTagsA11y(String tags) {
    return 'Tags, $tags';
  }

  @override
  String get draftNoTags => 'No tags';

  @override
  String get draftTagSeparator => ', ';

  @override
  String get draftNewTag => 'New tag';

  @override
  String get draftEmptyTagsHint =>
      'No tags yet. Click \"New tag\" above to add one.';

  @override
  String get draftSelectGroup => 'Select group';

  @override
  String get draftGroupSectionTitle => 'Group';

  @override
  String get draftLoadGroupsFailed => 'Could not load groups. Try again.';

  @override
  String listLoadError(String error) {
    return 'Failed to load entries: $error';
  }

  @override
  String get listSearchEmptyTotp => 'No matching verification codes found';

  @override
  String get listSearchEmptyPasskey => 'No matching passkeys found';

  @override
  String listSearchEmptyInScope(String scope, String query) {
    return 'No entries matching \"$query\" in \"$scope\"';
  }

  @override
  String get listEmptyFavorites => 'No favorites yet';

  @override
  String get listEmptyTotp => 'No verification codes yet';

  @override
  String get listEmptyTotpReadOnlyHint =>
      'This vault is read-only. New entries cannot be added.';

  @override
  String get listAddTotp => 'Add verification code';

  @override
  String get listEmptyPasskey => 'No passkeys yet';

  @override
  String get listEmptyRecycle => 'Recycle Bin is empty';

  @override
  String get listEmptyGroup => 'This group is empty';

  @override
  String get listEmptyEntries => 'No entries yet';

  @override
  String get listClearSearch => 'Clear search';

  @override
  String get listNewEntry => 'New entry';

  @override
  String get listOpenMenu => 'Open menu';

  @override
  String get listExpandSidebar => 'Expand sidebar';

  @override
  String get listCollapseSidebar => 'Collapse sidebar';

  @override
  String get listOfflineCacheDetail =>
      'Offline cache (read-only)\nUnable to reach remote. Editing is unavailable.';

  @override
  String get listOfflineRetryConnection => 'Retry connection';

  @override
  String get listOfflinePillA11y =>
      'Offline read-only. View details or retry connection';

  @override
  String get listRecycleBreadcrumb => 'Recycle Bin ›';

  @override
  String get listSortByTitle => 'Sort by';

  @override
  String get listSortOrderCreated => 'Created date';

  @override
  String get listSortOrderModified => 'Modified date';

  @override
  String get listSortDescending => 'Descending';

  @override
  String get listSortAscending => 'Ascending';

  @override
  String get listSortDescendingBadge => 'Descending ↓';

  @override
  String get listSortAscendingBadge => 'Ascending ↑';

  @override
  String listSortA11y(String order, String direction) {
    return 'Sort: $order, $direction';
  }

  @override
  String listTagResultCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '$count item',
    );
    return '$_temp0';
  }

  @override
  String listClearTagFilterA11y(String tag) {
    return 'Clear tag filter: $tag';
  }

  @override
  String get listSearchTotpHint => 'Search verification codes';

  @override
  String get listSearchPasskeyHint => 'Search passkeys';

  @override
  String get listSearchEntriesHint => 'Search entries';

  @override
  String get listItemHasPasskey => 'Has passkey';

  @override
  String get navNewGroup => 'New group';

  @override
  String get navCollapseGroups => 'Collapse groups';

  @override
  String get navExpandGroups => 'Expand groups';

  @override
  String get navTotpShort => '2FA';

  @override
  String get navGeneratorShort => 'Generate';

  @override
  String navItemEntryCountA11y(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label, $count entries',
      one: '$label, $count entry',
    );
    return '$_temp0';
  }

  @override
  String navCollapseItemA11y(String label) {
    return 'Collapse $label';
  }

  @override
  String navExpandItemA11y(String label) {
    return 'Expand $label';
  }

  @override
  String get navClearTagFilter => 'Clear tag filter';

  @override
  String get navTagFilterTitle => 'Filter by tag';

  @override
  String get navNoTags => 'No tags';

  @override
  String navSwitchVaultA11y(String name) {
    return 'Switch vault · $name';
  }

  @override
  String get navVaultFallback => 'Vault';

  @override
  String get navFileReadOnlyPermission => 'This file is read-only';

  @override
  String navVaultReadOnlyA11y(String name) {
    return '$name, read-only';
  }

  @override
  String get navCloseVaultInfo => 'Close vault info';

  @override
  String get navVaultInfo => 'Vault info';

  @override
  String get readerUnfavorite => 'Remove from favorites';

  @override
  String get readerFavorite => 'Add to favorites';

  @override
  String get readerTotpOnlyHint =>
      'Contains only a verification code. Click \"Edit\" anytime to add a password and URL.';

  @override
  String readerModifiedDate(String date) {
    return 'Modified · $date';
  }

  @override
  String readerLoadEntryError(String error) {
    return 'Unable to read entry: $error';
  }

  @override
  String get readerNoSelection => 'No entry selected';

  @override
  String get readerRevealUrlFirst => 'Reveal URL first';

  @override
  String get readerOpenUrl => 'Open URL';

  @override
  String get readerCollapseNotes => 'Collapse notes';

  @override
  String get readerExpandNotes => 'Expand notes';

  @override
  String get readerHiddenValueA11y => 'Hidden';

  @override
  String readerHistoryCountA11y(String count) {
    return 'History, $count';
  }

  @override
  String readerHistoryVersionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versions',
      one: '$count version',
    );
    return '$_temp0';
  }

  @override
  String get historyBackToVersions => 'Back to versions';

  @override
  String get historyVersionActionsTitle => 'Version actions';

  @override
  String get historyDeleteVersionEllipsis => 'Delete this version permanently…';

  @override
  String get historyActionsA11y => 'History version actions';

  @override
  String get historyVersionPurgedToast =>
      'The version you were viewing was pruned';

  @override
  String get historyVersionDeletedToast => 'History version deleted';

  @override
  String get historyVersionDeleteFailedToast =>
      'Failed to delete history version. Try again later.';

  @override
  String get historyEmpty => 'No history versions';

  @override
  String get historyDeleteConfirmTitle => 'Permanently delete this version?';

  @override
  String get historyDeleteConfirmDetail => 'This cannot be undone.';

  @override
  String get historyCollapseTitle => 'Collapse title';

  @override
  String get historyExpandTitle => 'Show full title';

  @override
  String historyVersionRowA11y(String date, String count) {
    return '$date, $count';
  }

  @override
  String get mediaAttachmentLoading => 'Loading attachment…';

  @override
  String get mediaImageLoading => 'Loading image…';

  @override
  String get mediaImageDecodeError =>
      'Cannot display this image. The file may be damaged or unsupported.';

  @override
  String get mediaAttachmentReadFailed =>
      'Failed to read attachment. Try again.';

  @override
  String get mediaAttachmentPreviewUnsupported =>
      'Preview is not supported for this attachment format. Save it locally to view.';

  @override
  String get mediaSaveToDevice => 'Save to device';

  @override
  String mediaPreviewAttachmentA11y(String name) {
    return 'Preview $name';
  }

  @override
  String mediaSaveAttachmentA11y(String name) {
    return 'Save \"$name\" to device';
  }

  @override
  String get mediaAttachmentExportFailed =>
      'Failed to save attachment. Try again.';

  @override
  String get credentialsCloseChangePassword => 'Close change master password';

  @override
  String get credentialsCloseKeyFile => 'Close key file settings';

  @override
  String get credentialsSaveStatusUnknown =>
      'Unable to confirm whether changes were saved right now';

  @override
  String get credentialsSectionTitle => 'Credentials';

  @override
  String get credentialsChangeEllipsis => 'Change…';

  @override
  String get credentialsSetupEllipsis => 'Set up…';

  @override
  String get credentialsInvalidationHint =>
      'After changing the master password or key file, the old credentials stop working immediately.';

  @override
  String get credentialsKeyFileGenerationUncertain =>
      'Unable to confirm whether the key file was generated. Check the destination.';

  @override
  String get credentialsKeyFileReadFailed =>
      'Could not read the key file. Choose another file.';

  @override
  String get credentialsConfirmUpdate => 'Confirm update';

  @override
  String get credentialsPolicyReplaceExisting => 'Replace';

  @override
  String get credentialsPolicyChooseExisting => 'Choose existing file';

  @override
  String get credentialsPolicyGenerateNew => 'Generate new file';

  @override
  String get credentialsChangePasswordTitle => 'Change master password';

  @override
  String get credentialsSetupKeyFileTitle => 'Set up key file';

  @override
  String get credentialsSaveChanges => 'Save changes';

  @override
  String get credentialsConfirmNewPassword => 'Confirm new master password';

  @override
  String get credentialsUpdatedToast => 'Password and key file updated';

  @override
  String get credentialsConfirmBackupNote =>
      '. Be sure to back up the new key file separately.';

  @override
  String get credentialsConfirmTitleBoth =>
      'Update master password and key file?';

  @override
  String get credentialsConfirmTitlePassword => 'Update master password?';

  @override
  String get credentialsConfirmTitleReplaceKey => 'Replace key file?';

  @override
  String get credentialsConfirmTitleAddKey => 'Add key file?';

  @override
  String get credentialsConfirmTitleUpdateKey => 'Update key file?';

  @override
  String get credentialsConfirmDetailBoth =>
      'After saving, you will need both the new master password and key file to unlock. Old credentials will stop working';

  @override
  String get credentialsConfirmDetailNewKey =>
      'After saving, you will need both your current master password and the new key file to unlock. Old credentials will stop working';

  @override
  String get credentialsConfirmTitlePasswordAndRemoveKey =>
      'Update master password and remove key file?';

  @override
  String get credentialsConfirmTitleRemoveKey => 'Remove key file?';

  @override
  String get credentialsConfirmDetailPasswordOnly =>
      'After saving, you will only need the new master password to unlock. Old credentials will stop working';

  @override
  String get credentialsConfirmDetailCurrentOnly =>
      'After saving, you will only need your current master password to unlock. Old credentials will stop working';

  @override
  String get credentialsConfirmDetailPasswordSimple =>
      'After saving, you will need the new master password to unlock. The old password will stop working.';

  @override
  String credentialsKeyFileA11y(String label) {
    return 'Key file, $label';
  }

  @override
  String credentialsRegenerateFile(String name) {
    return 'Regenerate · $name';
  }

  @override
  String credentialsReplaceFile(String name) {
    return 'Replace · $name';
  }

  @override
  String get credentialsGenerateNote =>
      'Canceling will not delete this file. Store it separately from your vault. Previously generated files are not deleted automatically.';

  @override
  String get credentialsCheckSaveResult => 'Check save result';

  @override
  String get libraryPruneTitle => 'Permanently delete old versions?';

  @override
  String libraryPruneDetail(int affectedEntries, int removedVersions) {
    String _temp0 = intl.Intl.pluralLogic(
      removedVersions,
      locale: localeName,
      other: 'This will delete $removedVersions old versions',
      one: 'This will delete $removedVersions old version',
    );
    String _temp1 = intl.Intl.pluralLogic(
      affectedEntries,
      locale: localeName,
      other: '$affectedEntries entries',
      one: '$affectedEntries entry',
    );
    return '$_temp0 across $_temp1. This cannot be undone.';
  }

  @override
  String get libraryPruneAction => 'Delete old versions';

  @override
  String get librarySettingsSavedToast => 'Vault settings saved';

  @override
  String get libraryReloadDiscardTitle => 'Discard changes and reload?';

  @override
  String get libraryReloadDiscardAction => 'Discard and reload';

  @override
  String get libraryReadOnlyNotice =>
      'This vault is read-only. Settings and password cannot be changed.';

  @override
  String get librarySaveBlockExternal =>
      'This vault was modified by another app and cannot be saved. Reload the latest version.';

  @override
  String get librarySaveBlockConflict =>
      'Vault version conflict. Reload the latest version before saving.';

  @override
  String get librarySaveBlockUncertain =>
      'Could not confirm whether the last save succeeded. Reload to verify before saving.';

  @override
  String get libraryPendingCredentialsReadback =>
      'The last master password and key file update has not been confirmed yet.';

  @override
  String get libraryGoCheck => 'Review';

  @override
  String get libraryInvalidHistoryLimitHint =>
      'Enter valid history limits (positive integer for count, positive number for size, or leave blank for unlimited).';

  @override
  String get libraryUnlimitedHint => 'Unlimited';

  @override
  String get libraryNameLabel => 'Name';

  @override
  String get libraryNameUnsetHint => 'No name set';

  @override
  String get libraryRecycleWarning =>
      'When Recycle Bin is off, deleted entries are permanently removed and cannot be recovered.';

  @override
  String get libraryKeepHistory => 'Keep history';

  @override
  String get libraryHistoryMaxCount => 'Max versions';

  @override
  String get libraryHistoryCountUnit => 'versions';

  @override
  String get libraryHistorySizeLimit => 'Max size';

  @override
  String get transferCloseCsvConfirm => 'Close CSV export confirmation';

  @override
  String get transferKeyFileOptional => 'Key file (optional)';

  @override
  String get transferHideMasterPassword => 'Hide master password';

  @override
  String get transferShowMasterPassword => 'Show master password';

  @override
  String transferReplaceKeyFileWithName(String name) {
    return 'Replace key file · $name';
  }

  @override
  String get transferChooseKeyFile => 'Choose key file';

  @override
  String get transferRemoveKeyFile => 'Remove key file';

  @override
  String get transferUnlockFile => 'Unlock file';

  @override
  String get transferSummaryFormat => 'File format';

  @override
  String get transferSummaryTargetGroup => 'Destination group';

  @override
  String get transferSummaryEntries => 'Entries';

  @override
  String get transferSummarySkippedDetail =>
      'Skipped (missing required fields or unreadable)';

  @override
  String get transferSummarySkipped => 'Skipped';

  @override
  String get transferConfirmImport => 'Import';

  @override
  String get transferExportPlainCsv => 'Export plain CSV';

  @override
  String get transferExportPlainCsvTitle => 'Export plain CSV?';

  @override
  String get transferExportPlainCsvWarning =>
      'Passwords will be saved as plain text. Recycle Bin, attachments, and history are excluded.';

  @override
  String get transferHideCurrentPassword => 'Hide current master password';

  @override
  String get transferShowCurrentPassword => 'Show current master password';

  @override
  String get transferErrorUnrecognizedFormat =>
      'Unrecognized file format. Choose a supported CSV, JSON, or KDBX file.';

  @override
  String get transferErrorEmptySource =>
      'The selected file contains no entries to import.';

  @override
  String get transferErrorEncryptedJson =>
      'Encrypted Bitwarden JSON is not supported. Export an unencrypted file and try again.';

  @override
  String get transferErrorTooLarge =>
      'The selected file exceeds the size limit. Split or reduce it and try again.';

  @override
  String get transferErrorTooManyItems =>
      'Entry or group count exceeds the limit. Import in batches.';

  @override
  String get transferErrorCorrupted =>
      'The file is corrupted and cannot be read. Try a backup file.';

  @override
  String get transferErrorNotUtf8 =>
      'Unsupported text encoding. Re-save as UTF-8 and try again.';

  @override
  String get transferErrorWrongPassword =>
      'Master password or key file is incorrect. Check and try again.';

  @override
  String get transferErrorInvalidKeyFile =>
      'Invalid key file format. Choose another file.';

  @override
  String get transferErrorUnsupportedVersion =>
      'Only KDBX 4.0 and 4.1 are supported';

  @override
  String get transferErrorResourceLimit =>
      'The file is too large or its encryption settings exceed supported limits.';

  @override
  String get transferErrorEncodeFailed =>
      'Failed to generate export file. Try again later.';

  @override
  String get transferFileErrorInvalidReference =>
      'File permission expired. Choose the file again.';

  @override
  String get transferFileErrorNotFound =>
      'The selected file could not be found. Check its location.';

  @override
  String get transferFileErrorPermissionDenied =>
      'No permission to access this file. Check permissions and try again.';

  @override
  String get transferFileErrorTooLarge =>
      'The selected file exceeds the size limit';

  @override
  String get transferFileErrorAlreadyExists =>
      'File already exists. Choose another name.';

  @override
  String get transferFileErrorOutcomeUncertain =>
      'Could not confirm whether the file was written. Check the destination.';

  @override
  String get transferFileErrorIo =>
      'Failed to read or write file. Check its status and try again.';

  @override
  String get transferFileErrorUnexpected =>
      'File operation failed. Try again later.';

  @override
  String get transferApiErrorStale => 'Vault is locked. Unlock it again.';

  @override
  String get transferApiErrorBusy =>
      'Another operation is in progress. Please wait.';

  @override
  String get transferApiErrorReadOnly => 'Cannot import into a read-only vault';

  @override
  String get transferApiErrorNotReady =>
      'Import is not ready yet. Choose the file again.';

  @override
  String get transferApiErrorWrongPassword =>
      'Master password is incorrect. Try again.';

  @override
  String get transferApiErrorUnsupported =>
      'This action is not supported at this location';

  @override
  String get transferSourceGeneric => 'Generic';

  @override
  String transferImportSuccess(int count, String group) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imported $count entries to \"$group\"',
      one: 'Imported $count entry to \"$group\"',
    );
    return '$_temp0';
  }

  @override
  String get transferExportKdbxSuccess => 'Encrypted KDBX copy exported';

  @override
  String get transferExportCsvSuccess => 'Plain CSV exported';

  @override
  String get transferImportUnavailable =>
      'Import is unavailable right now. Try again later.';

  @override
  String get transferImportingEllipsis => 'Importing…';

  @override
  String get transferLocalFile => 'Local file';

  @override
  String get transferEncryptedKdbxCopy => 'Encrypted KDBX copy';

  @override
  String get transferPlainCsv => 'Plain CSV';

  @override
  String get transferExportingEllipsis => 'Exporting…';

  @override
  String generatorExcludedInvalid(int max) {
    return 'Excluded characters must be ASCII and at most $max';
  }

  @override
  String get generatorEmptyCharacterClass =>
      'Exclusion rules removed every character from a selected set. Remove some exclusions or turn that set off.';

  @override
  String get generatorInvalidOptions =>
      'Keep at least one character set and a valid length';

  @override
  String get generatorStaleSession => 'Generator session expired. Reopen it.';

  @override
  String get generatorVaultLocked => 'Vault is locked. Unlock it again.';

  @override
  String get generatorCandidateExpired =>
      'Candidate password expired. Generate a new one.';

  @override
  String get generatorRandomUnavailable => 'Generation failed. Try again.';

  @override
  String get generatorCopyFailed => 'Copy failed. Try again.';

  @override
  String get generatorUsePassword => 'Use password';

  @override
  String get generatorModeRandom => 'Random';

  @override
  String get generatorModePhrase => 'Passphrase';

  @override
  String get generatorCopyCandidate => 'Copy candidate password';

  @override
  String get generatorCandidateTitle => 'Candidate password';

  @override
  String get generatorRegenerate => 'Regenerate';

  @override
  String get generatorClassUppercase => 'Uppercase letters';

  @override
  String get generatorClassLowercase => 'Lowercase letters';

  @override
  String get generatorClassDigits => 'Digits';

  @override
  String get generatorClassSymbols => 'Symbols';

  @override
  String generatorLengthCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count characters',
      one: '$count character',
    );
    return '$_temp0';
  }

  @override
  String generatorExcludeSimilarPlusCount(int count) {
    return 'Similar + $count';
  }

  @override
  String get generatorExcludeSimilarShort => 'Similar';

  @override
  String generatorExcludeCustomCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chars',
      one: '$count char',
    );
    return '$_temp0';
  }

  @override
  String get generatorIncludeChars => 'Characters';

  @override
  String generatorExcludeCharsA11y(String summary) {
    return 'Exclude characters, $summary';
  }

  @override
  String get generatorExcludeChars => 'Exclude';

  @override
  String get generatorPasswordLength => 'Length';

  @override
  String get generatorExcludeSimilarTitle => 'Exclude similar characters';

  @override
  String get generatorExcludeCustomLabel => 'Exclude specific characters';

  @override
  String get generatorExcludeCustomHint => 'e.g. @#%';

  @override
  String get generatorSeparatorHyphen => 'Hyphen -';

  @override
  String get generatorSeparatorDot => 'Dot .';

  @override
  String get generatorSeparatorSpace => 'Space';

  @override
  String generatorWordCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count words',
      one: '$count word',
    );
    return '$_temp0';
  }

  @override
  String get generatorWordsTitle => 'Word count';

  @override
  String get generatorSeparatorTitle => 'Separator';

  @override
  String get updateActionFailedRetry =>
      'Update action failed. Please try again later.';

  @override
  String updateDownloadingPercent(int percent) {
    return 'Downloading $percent%';
  }

  @override
  String get updateReadyShort => 'Ready';

  @override
  String get updateClickForDetails => 'Click to view details';

  @override
  String get updateDialogFallbackTitle => 'Software update';

  @override
  String get updateReleaseNotesTitle => 'What\'s new';

  @override
  String get updateReadyBody => 'Click the button below to finish installing';

  @override
  String get vaultInfoSourceLabel => 'Source';

  @override
  String get vaultInfoFileLabel => 'File';

  @override
  String get vaultInfoForgetRecent => 'Remove from recent';

  @override
  String get vaultPickerChooseVault => 'Choose vault';

  @override
  String get vaultPickerRecentTitle => 'Recent';

  @override
  String vaultPickerRecentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count vaults',
      one: '$count vault',
    );
    return '$_temp0';
  }

  @override
  String vaultPickerInfoA11y(String name) {
    return 'Vault info for $name';
  }

  @override
  String get vaultPickerRecentGroupA11y => 'Recent vaults';

  @override
  String get vaultRelocateCloseLabel => 'Close move vault';

  @override
  String get vaultRelocateFailed =>
      'Move failed. Original file was not modified.';

  @override
  String get vaultRelocateSuccess =>
      'Vault moved. The original file was kept as a backup.';

  @override
  String get vaultRelocateTitle => 'Move vault';

  @override
  String get vaultRelocateDescription =>
      'Choose a new location. The original file will be kept as a backup.';

  @override
  String get vaultRelocateAddStorage => 'Add storage';

  @override
  String get webPasskeySavedToast => 'Passkey saved';

  @override
  String get webPasskeyOperationFailed => 'Action failed. Try again.';

  @override
  String get webPasskeyCheckVault => 'Check your vault';

  @override
  String get webTotpBindTitle => 'Bind web verification code';

  @override
  String get webTotpCannotBindTitle => 'Unable to bind verification code';

  @override
  String webTotpCrossSiteBanner(String origin) {
    return 'This QR code comes from a cross-site embedded page ($origin). Confirm the source is trusted before binding.';
  }

  @override
  String get webTotpSaveAndFill => 'Save and fill';

  @override
  String get webTotpReadbackTitle => 'Save result pending';

  @override
  String get webTotpCheckLater => 'Check later';

  @override
  String get webTotpSavedAndFilled => 'Saved and filled verification code';

  @override
  String get webTotpSavedToVault => 'Saved to vault';

  @override
  String get webTotpNotAutoFilledHint =>
      'Not filled automatically. View or copy it in entry details.';

  @override
  String get webTotpViewInDetailsHint => 'View it in entry details';

  @override
  String get webTotpErrorUnsupported =>
      'Binding verification codes is not supported on this page';

  @override
  String get webTotpErrorUnavailable =>
      'Verification code service is temporarily unavailable';

  @override
  String get webTotpErrorBusy => 'Processing. Try again shortly.';

  @override
  String get webTotpErrorDenied => 'No permission to bind verification code';

  @override
  String get webTotpErrorCancelled => 'Binding cancelled';

  @override
  String get webTotpErrorTimeout => 'Request timed out. Start binding again.';

  @override
  String get webTotpErrorReadOnly => 'Vault is read-only and cannot be saved';

  @override
  String get webTotpErrorDraftActive =>
      'An unsaved draft is open. Save or discard it first.';

  @override
  String get webTotpErrorInvalidImage => 'Could not read this QR code image';

  @override
  String get webTotpErrorTooLarge =>
      'Image is too large. Resize it and try again.';

  @override
  String get webTotpErrorNoQrFound => 'No QR code detected';

  @override
  String get webTotpErrorNotOtpAuth => 'Not a verification code QR code';

  @override
  String get webTotpErrorUnsupportedHotp =>
      'Counter-based codes (HOTP) are not supported yet';

  @override
  String get webTotpErrorMultipleQrCodes =>
      'Multiple QR codes are not supported';

  @override
  String get webTotpErrorInvalidConfig =>
      'Invalid verification code configuration';

  @override
  String get webTotpErrorSaveFailed => 'Save failed. Changes were not saved.';

  @override
  String get webTotpErrorReadbackUncertain =>
      'Could not confirm save result. Verification code was not filled.';

  @override
  String get webTotpMatchHost => 'Exact match';

  @override
  String get webTotpMatchSite => 'Same domain';

  @override
  String get webTotpMatchManual => 'Manual search';

  @override
  String get webTotpFrameOriginLabel => 'Embedded page origin';

  @override
  String get webTotpNoMatchingEntries => 'No matching entries';

  @override
  String get webTotpChooseEntryToSave => 'Choose entry to save';

  @override
  String get webTotpOverwriteWarning =>
      'This entry already has a verification code. Saving will overwrite it.';

  @override
  String get webTotpOverwriteConfirm => 'Confirm overwriting existing code';

  @override
  String get webTotpCrossSiteFrameWarning =>
      'This QR code comes from an embedded page. Confirm the source is trusted.';

  @override
  String get webTotpMismatchWarning =>
      'This entry does not match the current site. Confirm the target entry.';

  @override
  String get webTotpTrustSourceConfirm => 'Confirm source is trusted';

  @override
  String get webTotpBindEntryConfirm => 'Confirm binding to this entry';

  @override
  String totpRefreshLabel(int period) {
    return 'Verification code · Refreshes every ${period}s';
  }

  @override
  String get totpCopyCode => 'Copy code';

  @override
  String totpCopiedClearInSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: 'Copied, clears in ${seconds}s',
      one: 'Copied, clears in ${seconds}s',
    );
    return '$_temp0';
  }

  @override
  String get totpCodeOnly => 'Verification code only';

  @override
  String get totpSetupErrorUnsupportedHotp =>
      'HOTP verification codes are not supported';

  @override
  String get totpSetupErrorReadClipboard =>
      'Could not read image from clipboard. Copy it again and retry.';

  @override
  String get totpSetupErrorReadScreen =>
      'Could not read captured screen image. Try again.';

  @override
  String get totpSetupErrorReadCamera =>
      'Could not read captured photo. Try again.';

  @override
  String get totpSetupErrorReadPhoto =>
      'Could not read selected album image. Try another image.';

  @override
  String get totpSetupErrorReadFile =>
      'Could not read this image. Verify the file is valid and try again.';

  @override
  String get totpSetupErrorFormat => 'Only PNG or JPEG is supported';

  @override
  String get totpSetupErrorClipboardEmpty => 'No image in clipboard';

  @override
  String get totpSetupErrorNoCamera => 'No camera available on this device';

  @override
  String get totpSetupErrorNoDisplay => 'No display available';

  @override
  String get totpSetupErrorUnsupportedPlatform =>
      'This action is not supported on this platform';

  @override
  String get totpSetupErrorCameraPermission =>
      'Camera permission not granted. Enable it in system settings.';

  @override
  String get totpSetupErrorWindowsScreen =>
      'Could not capture screen. Make sure the window is not protected against screenshots.';

  @override
  String get totpSetupErrorLinuxScreen =>
      'Could not capture screen. Make sure screen capture is allowed.';

  @override
  String get totpSetupErrorMacScreen =>
      'Screen recording permission is required. Enable it in system settings.';

  @override
  String get totpSetupErrorReadOnly =>
      'Vault is read-only. Verification code cannot be set.';

  @override
  String get totpSetupErrorDraftExpired =>
      'Draft expired. Close and try again.';

  @override
  String get totpSetupDropHint => 'Drop QR code image or click to choose';

  @override
  String get totpSetupSupportedFormats => 'PNG or JPEG';

  @override
  String get totpSetupDropA11y =>
      'Drop QR code image or click to choose, PNG or JPEG';

  @override
  String get totpSetupScanQr => 'Scan QR code';

  @override
  String get totpSetupPickAlbum => 'Choose from photos';

  @override
  String get totpSetupReadClipboard => 'Read clipboard';

  @override
  String get totpSetupManualInput => 'Enter manually';

  @override
  String get totpSetupReadClipboardMac => 'Read clipboard (⌘V)';

  @override
  String get totpSetupReadClipboardOther => 'Read clipboard (Ctrl+V)';

  @override
  String get totpSetupScanScreen => 'Scan screen';

  @override
  String get totpSetupPreview => 'Preview';

  @override
  String get totpSetupOverwriteNotice =>
      'Confirming will overwrite the current verification code when saved.';

  @override
  String get totpSetupManualLabel => 'Secret or setup URL';

  @override
  String get totpSetupManualHint => 'Paste a Base32 secret or otpauth:// URL';

  @override
  String get totpSetupHideSecret => 'Hide secret';

  @override
  String get totpSetupShowSecret => 'Show secret';

  @override
  String get totpSetupReadingClipboard => 'Reading clipboard…';

  @override
  String get totpSetupScanningScreen => 'Scanning screen…';

  @override
  String get totpSetupScanningQr => 'Scanning QR code…';

  @override
  String get totpSetupReadingImage => 'Reading image…';

  @override
  String get totpSetupCancelScan => 'Cancel scan';

  @override
  String get totpSetupReselect => 'Choose again';

  @override
  String get totpSetupReplaceTitle => 'Replace verification code';

  @override
  String get totpSetupTitle => 'Set up verification code';
}
