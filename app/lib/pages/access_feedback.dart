import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/backup.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/vault.dart';
import '../ui/ui.dart';
import 'shared/core_labels.dart';

AppLocalizations _l10n(AppLocalizations? l10n) =>
    l10n ?? lookupAppLocalizations(const Locale('zh'));

void showToast(
  BuildContext context,
  String text, {
  KToastTone tone = KToastTone.info,
  double extraBottomInset = 0,
}) => KStatusToast.show(
  context,
  text,
  tone: tone,
  extraBottomInset: extraBottomInset,
);

String clipboardCopyText(
  ClipboardSourceView source,
  ClipboardFieldView field, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  final label = switch (field) {
    ClipboardFieldView_Username() => l.fieldUsername,
    ClipboardFieldView_Password() => l.fieldPassword,
    ClipboardFieldView_Url() => l.fieldUrl,
    ClipboardFieldView_Notes() => l.fieldNotes,
    ClipboardFieldView_Totp() => l.accessClipboardTotp,
    ClipboardFieldView_GeneratedPassword() =>
      l.accessClipboardGeneratedPassword,
    ClipboardFieldView_Custom(:final field0) => l.accessClipboardCustomField(
      field0,
    ),
  };
  return source == ClipboardSourceView.history
      ? l.accessClipboardCopiedHistory(label)
      : l.accessClipboardCopied(label);
}

String errorText(OpenErrorView? e, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (e) {
    OpenErrorView.wrongPassword => l.accessErrorWrongPassword,
    OpenErrorView.notKdbx => l.accessErrorNotKdbx,
    OpenErrorView.unsupportedVersion => l.accessErrorUnsupportedVersion,
    OpenErrorView.tooLarge => l.accessErrorTooLarge,
    OpenErrorView.passwordTooLong => l.accessErrorPasswordTooLong,
    OpenErrorView.resourceLimit => l.accessErrorResourceLimit,
    OpenErrorView.corrupted => l.accessErrorCorrupted,
    OpenErrorView.notFound => l.accessErrorNotFound,
    OpenErrorView.permissionDenied => l.accessErrorPermissionDenied,
    OpenErrorView.busy => l.accessErrorBusy,
    OpenErrorView.staleSession => l.accessErrorStaleSession,
    OpenErrorView.noSuchItem => l.accessErrorNoSuchItem,
    OpenErrorView.invalidWebsite => l.accessErrorInvalidWebsite,
    OpenErrorView.invalidKeyFile => l.accessErrorInvalidKeyFile,
    OpenErrorView.emptyPassword => l.accessErrorEmptyPassword,
    OpenErrorView.alreadyExists => l.accessErrorAlreadyExists,
    OpenErrorView.unsupported => l.accessErrorUnsupported,
    OpenErrorView.outcomeUncertain => l.accessErrorOutcomeUncertain,
    OpenErrorView.networkUnavailable => l.accessErrorNetworkUnavailable,
    OpenErrorView.tlsFailed => l.accessErrorTlsFailed,
    OpenErrorView.invalidResponse => l.accessErrorInvalidResponse,
    OpenErrorView.io || null => l.accessErrorIo,
  };
}

String keyFileOpenErrorText(OpenErrorView? e, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (e) {
    OpenErrorView.invalidKeyFile => l.accessErrorInvalidKeyFile,
    OpenErrorView.notFound => l.accessKeyFileErrorNotFound,
    OpenErrorView.permissionDenied => l.accessKeyFileErrorPermissionDenied,
    OpenErrorView.tooLarge ||
    OpenErrorView.resourceLimit => l.accessKeyFileErrorTooLarge,
    OpenErrorView.busy => l.accessErrorBusy,
    _ => l.accessKeyFileErrorReadFailed,
  };
}

String createFailureText(
  OpenErrorView error,
  CreatedKeyFileStateView? keyFile, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  final detail = switch (keyFile) {
    CreatedKeyFileStateView_Saved(:final displayName) =>
      l.accessCreateKeyFileSaved(fallbackFileName(displayName, l10n: l)),
    CreatedKeyFileStateView_Uncertain(:final displayName) =>
      l.accessCreateKeyFileUncertain(fallbackFileName(displayName, l10n: l)),
    null => null,
  };
  final base = switch (error) {
    OpenErrorView.permissionDenied => l.accessCreateErrorPermissionDenied,
    OpenErrorView.io => l.accessCreateErrorIo,
    OpenErrorView.unsupported => l.accessCreateErrorUnsupported,
    _ => errorText(error, l10n: l),
  };
  return detail == null ? base : '$base\n$detail';
}

String? lockReasonText(LockReasonView? r, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (r) {
    LockReasonView.idle => l.accessLockReasonIdle,
    LockReasonView.screenLocked => l.accessLockReasonScreenLocked,
    LockReasonView.sleep => l.accessLockReasonSleep,
    LockReasonView.manual || LockReasonView.switched || null => null,
  };
}

({String heading, String description}) unavailableCopy(
  UnavailableReasonView? reason, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (reason) {
    UnavailableReasonView.permissionDenied => (
      heading: l.accessUnavailablePermissionHeading,
      description: l.accessUnavailablePermissionDesc,
    ),
    UnavailableReasonView.notFound => (
      heading: l.accessUnavailableNotFoundHeading,
      description: l.accessUnavailableNotFoundDesc,
    ),
    UnavailableReasonView.authExpired => (
      heading: l.accessUnavailableAuthExpiredHeading,
      description: l.accessUnavailableAuthExpiredDesc,
    ),
    UnavailableReasonView.networkUnavailable => (
      heading: l.accessUnavailableNetworkHeading,
      description: l.accessUnavailableNetworkDesc,
    ),
    UnavailableReasonView.unreadable || null => (
      heading: l.accessUnavailableUnreadableHeading,
      description: l.accessUnavailableUnreadableDesc,
    ),
  };
}

bool _hasAsciiLetter(String value) => RegExp(r'[A-Za-z]').hasMatch(value);

String _spacedNameSuffix(String name) =>
    _hasAsciiLetter(name) ? '$name ' : name;

bool _openErrorMatchesUnavailable(
  OpenErrorView? error,
  UnavailableReasonView? reason,
) => switch ((error, reason)) {
  (
    OpenErrorView.networkUnavailable ||
        OpenErrorView.tlsFailed ||
        OpenErrorView.invalidResponse,
    UnavailableReasonView.networkUnavailable,
  ) =>
    true,
  (OpenErrorView.notFound, UnavailableReasonView.notFound) => true,
  (OpenErrorView.permissionDenied, UnavailableReasonView.permissionDenied) =>
    true,
  _ => false,
};

String? accessToastText(
  AccessIssue issue,
  String? biometricName, {
  UnavailableReasonView? unavailableReason,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (issue.kind) {
    AccessIssueKind.requiresPassword => l.accessIssueRequiresPassword,
    AccessIssueKind.differentFile => l.accessIssueDifferentFile,
    AccessIssueKind.open =>
      _openErrorMatchesUnavailable(issue.openError, unavailableReason)
          ? null
          : errorText(issue.openError, l10n: l),
    AccessIssueKind.unavailable =>
      unavailableReason != null ? null : l.accessLost,
    AccessIssueKind.saveFailed => l.accessIssueSaveFailed,
    AccessIssueKind.quick => switch (issue.quickError) {
      QuickUnlockErrorView.cancelled => null,
      QuickUnlockErrorView.invalidated => l.accessQuickUnlockInvalidated,
      _ => l.accessQuickUnlockUnavailableNamed(
        l.localeName.startsWith('zh')
            ? _spacedNameSuffix(
                biometricName ?? l.accessQuickUnlockLabelDefault,
              )
            : (biometricName ?? l.accessQuickUnlockLabelDefault),
      ),
    },
    AccessIssueKind.password || AccessIssueKind.keyFile => null,
  };
}

String? biometricName(
  BiometricMethod? method, {
  TargetPlatform? platform,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (method) {
    BiometricMethod.touchId => 'Touch ID',
    BiometricMethod.faceId =>
      (platform ?? defaultTargetPlatform) == TargetPlatform.android
          ? l.accessBiometricFaceIdAndroid
          : 'Face ID',
    BiometricMethod.windowsHello => 'Windows Hello',
    BiometricMethod.fingerprint => l.accessBiometricFingerprint,
    BiometricMethod.device => l.accessBiometricDevice,
    null => null,
  };
}

String quickUnlockActionLabel(
  BiometricMethod? method, {
  TargetPlatform? platform,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  final name =
      biometricName(method, platform: platform, l10n: l) ??
      l.accessBiometricDevice;
  return l.accessQuickUnlockAction(name);
}

String quickUnlockSwitchTitle(
  BiometricMethod? method, {
  TargetPlatform? platform,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  final name = biometricName(method, platform: platform, l10n: l);
  return name == null
      ? l.accessQuickUnlockLabelDefault
      : l.accessQuickUnlockSwitchNamed(name);
}

String quickUnlockUnavailableNotice(
  BiometricMethod? method, {
  TargetPlatform? platform,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  final name = biometricName(method, platform: platform, l10n: l);
  return name == null
      ? l.accessQuickUnlockUnavailableGeneric
      : l.accessQuickUnlockUnavailableBiometric(
          l.localeName.startsWith('zh') ? _spacedNameSuffix(name) : name,
        );
}

String? quickUnlockEnableNotice(
  QuickUnlockErrorView error,
  BiometricMethod? method, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (error) {
    QuickUnlockErrorView.cancelled => null,
    QuickUnlockErrorView.unavailable => quickUnlockUnavailableNotice(
      method,
      l10n: l,
    ),
    QuickUnlockErrorView.notAvailable => l.accessQuickUnlockEnableNotAvailable,
    QuickUnlockErrorView.busy => l.accessQuickUnlockEnableBusy,
    QuickUnlockErrorView.invalidated => l.accessQuickUnlockEnableInvalidated,
    QuickUnlockErrorView.failed => l.accessQuickUnlockEnableFailed,
  };
}

extension VaultLabel on VaultSummary {
  String get label => fallbackVaultName(displayName, fileName);
  String localizedLabel(AppLocalizations l10n) =>
      fallbackVaultName(displayName, fileName, l10n: l10n);
}

String remoteErrorText(RemoteErrorView error, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (error) {
    RemoteErrorView.invalidUrl => l.remoteErrorInvalidUrl,
    RemoteErrorView.insecureTransport => l.remoteErrorInsecureTransport,
    RemoteErrorView.authExpired => l.remoteErrorAuthExpired,
    RemoteErrorView.networkUnavailable => l.remoteErrorNetworkUnavailable,
    RemoteErrorView.dropboxNotConfigured => l.remoteErrorDropboxNotConfigured,
    RemoteErrorView.oneDriveNotConfigured => l.remoteErrorOnedriveNotConfigured,
    RemoteErrorView.busy => l.remoteErrorBusy,
    RemoteErrorView.tlsFailed => l.remoteErrorTlsFailed,
    RemoteErrorView.invalidPath => l.remoteErrorInvalidPath,
    RemoteErrorView.invalidResponse => l.remoteErrorInvalidResponse,
    RemoteErrorView.tooLarge => l.remoteErrorTooLarge,
    RemoteErrorView.invalidConnection => l.remoteErrorInvalidConnection,
    RemoteErrorView.notStarted => l.remoteErrorNotStarted,
    RemoteErrorView.keychain => l.remoteErrorKeychain,
    RemoteErrorView.storage => l.remoteErrorStorage,
    RemoteErrorView.notFound => l.remoteErrorNotFound,
    RemoteErrorView.unsupported => l.remoteErrorUnsupported,
  };
}

String relocateErrorText(RelocateErrorView error, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (error) {
    RelocateErrorView.notFound => l.relocateErrorNotFound,
    RelocateErrorView.busy => l.relocateErrorBusy,
    RelocateErrorView.installDirectory => l.relocateErrorInstallDirectory,
    RelocateErrorView.notWritable => l.relocateErrorNotWritable,
    RelocateErrorView.sameLocation => l.relocateErrorSameLocation,
    RelocateErrorView.backupConflict => l.vaultRelocateBackupConflict,
    RelocateErrorView.invalidPath => l.relocateErrorInvalidPath,
    RelocateErrorView.writeFailed => l.relocateErrorWriteFailed,
    RelocateErrorView.verifyFailed => l.relocateErrorVerifyFailed,
    RelocateErrorView.headerInvalid => l.relocateErrorHeaderInvalid,
    RelocateErrorView.storageFailed => l.relocateErrorStorageFailed,
    RelocateErrorView.remote => l.relocateErrorRemote,
  };
}

String backupFailureText(
  BackupFailureReasonView reason, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (reason) {
    BackupFailureReasonView.notFound => l.vaultBackupErrNotFound,
    BackupFailureReasonView.permissionDenied =>
      l.vaultBackupErrPermissionDenied,
    BackupFailureReasonView.authExpired => l.vaultBackupErrAuthExpired,
    BackupFailureReasonView.networkUnavailable =>
      l.vaultBackupErrNetworkUnavailable,
    BackupFailureReasonView.tooLarge => l.vaultBackupErrTooLarge,
    BackupFailureReasonView.targetConflict => l.vaultBackupErrTargetConflict,
    BackupFailureReasonView.invalidPath => l.vaultBackupErrInvalidPath,
    BackupFailureReasonView.writeFailed => l.vaultBackupErrWriteFailed,
    BackupFailureReasonView.remoteUnavailable =>
      l.vaultBackupErrRemoteUnavailable,
  };
}

String backupErrorText(BackupErrorView error, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (error) {
    BackupErrorView.notStarted ||
    BackupErrorView.notFound => l.vaultBackupErrNotFound,
    BackupErrorView.vaultUnavailable => l.vaultBackupErrVaultUnavailable,
    BackupErrorView.busy => l.vaultBackupErrBusy,
    BackupErrorView.installDirectory => l.vaultBackupErrInstallDirectory,
    BackupErrorView.sameLocation => l.vaultBackupErrSameLocation,
    BackupErrorView.invalidPath => l.vaultBackupErrInvalidPath,
    BackupErrorView.notWritable => l.vaultBackupErrPermissionDenied,
    BackupErrorView.storageFailed => l.vaultBackupErrStorageFailed,
    BackupErrorView.writeFailed => l.vaultBackupErrWriteFailed,
    BackupErrorView.readFailed => l.vaultBackupErrReadFailed,
    BackupErrorView.remote => l.vaultBackupErrRemoteUnavailable,
  };
}

String backupFullPath(VaultBackupSummaryView backup) {
  final dir = backup.displayDirectory.trim();
  if (dir.isEmpty) return backup.fileName;
  final sep = dir.endsWith('/') ? '' : '/';
  return '$dir$sep${backup.fileName}';
}

String formatBackupTimestamp(BigInt epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs.toInt()).toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}

String backupStatusText(
  VaultBackupSummaryView backup, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (backup.status) {
    BackupStatusKindView.running => l.vaultBackupStatusRunning,
    BackupStatusKindView.pending => l.vaultBackupStatusPending,
    BackupStatusKindView.failed =>
      backup.failureReason != null
          ? l.vaultBackupStatusFailedDetail(
              backupFailureText(backup.failureReason!, l10n: l),
            )
          : l.vaultBackupStatusFailed,
    BackupStatusKindView.synced =>
      backup.lastBackedUpMs != null
          ? l.vaultBackupStatusSyncedAt(
              formatBackupTimestamp(backup.lastBackedUpMs!),
            )
          : l.vaultBackupStatusSynced,
  };
}
