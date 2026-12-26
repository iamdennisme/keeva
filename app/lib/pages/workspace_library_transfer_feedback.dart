import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:material_ui/material_ui.dart' show Locale;

import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace_transfer.dart';
import 'draft_save_feedback.dart';

AppLocalizations _l10n(AppLocalizations? l10n) =>
    l10n ?? lookupAppLocalizations(const Locale('zh'));

String transferGenericErrorText({AppLocalizations? l10n}) =>
    _l10n(l10n).commonOperationFailedRetry;

String transferErrorText(TransferErrorView error, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (error) {
    TransferErrorView.unrecognizedFormat => l.transferErrorUnrecognizedFormat,
    TransferErrorView.emptySource => l.transferErrorEmptySource,
    TransferErrorView.encryptedJsonUnsupported => l.transferErrorEncryptedJson,
    TransferErrorView.tooLarge => l.transferErrorTooLarge,
    TransferErrorView.tooManyItems => l.transferErrorTooManyItems,
    TransferErrorView.corrupted => l.transferErrorCorrupted,
    TransferErrorView.notUtf8 => l.transferErrorNotUtf8,
    TransferErrorView.wrongPassword => l.transferErrorWrongPassword,
    TransferErrorView.invalidKeyFile => l.transferErrorInvalidKeyFile,
    TransferErrorView.unsupportedVersion => l.transferErrorUnsupportedVersion,
    TransferErrorView.resourceLimit => l.transferErrorResourceLimit,
    TransferErrorView.encodeFailed => l.transferErrorEncodeFailed,
  };
}

String transferFileErrorText(FileErrorView error, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (error) {
    FileErrorView.invalidReference => l.transferFileErrorInvalidReference,
    FileErrorView.notFound => l.transferFileErrorNotFound,
    FileErrorView.permissionDenied => l.transferFileErrorPermissionDenied,
    FileErrorView.tooLarge => l.transferFileErrorTooLarge,
    FileErrorView.alreadyExists => l.transferFileErrorAlreadyExists,
    FileErrorView.outcomeUncertain => l.transferFileErrorOutcomeUncertain,
    FileErrorView.unsupported => l.commonSaveUnsupportedLocation,
    FileErrorView.io => l.transferFileErrorIo,
    FileErrorView.unexpected => l.transferFileErrorUnexpected,
  };
}

String transferFailureText(
  TransferFailureView failure, {
  AppLocalizations? l10n,
}) => switch (failure) {
  TransferFailureView_Transfer(:final field0) => transferErrorText(
    field0,
    l10n: l10n,
  ),
  TransferFailureView_File(:final field0) => transferFileErrorText(
    field0,
    l10n: l10n,
  ),
};

String transferApiErrorText(
  TransferApiErrorView error, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (error) {
    TransferApiErrorView.stale => l.transferApiErrorStale,
    TransferApiErrorView.busy => l.transferApiErrorBusy,
    TransferApiErrorView.readOnly => l.transferApiErrorReadOnly,
    TransferApiErrorView.saveBlocked => l.commonSaveBlockedReload,
    TransferApiErrorView.notReady => l.transferApiErrorNotReady,
    TransferApiErrorView.wrongPassword => l.transferApiErrorWrongPassword,
    TransferApiErrorView.unsupported => l.transferApiErrorUnsupported,
  };
}

String importFormatSourceLabel(
  ImportPreviewView preview, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  final formatLabel = switch (preview.format) {
    ImportFormatView.csv => 'CSV',
    ImportFormatView.bitwardenJson => 'Bitwarden JSON',
    ImportFormatView.kdbx => 'KDBX',
  };
  final hintLabel = switch (preview.hint) {
    ImportSourceHintView.generic => l.transferSourceGeneric,
    ImportSourceHintView.keePassXc => 'KeePassXC',
    ImportSourceHintView.bitwarden => 'Bitwarden',
    ImportSourceHintView.onePassword => '1Password',
    ImportSourceHintView.safari => 'Safari',
    ImportSourceHintView.chrome => 'Chrome',
    ImportSourceHintView.firefox => 'Firefox',
    ImportSourceHintView.kdbx => 'KDBX',
  };
  if (preview.format == ImportFormatView.bitwardenJson &&
      preview.hint == ImportSourceHintView.bitwarden) {
    return formatLabel;
  }
  if (preview.format == ImportFormatView.kdbx &&
      preview.hint == ImportSourceHintView.kdbx) {
    return formatLabel;
  }
  return '$formatLabel · $hintLabel';
}

void bestEffortCancelImport(String session, ImportPhaseView? phase) {
  final hasPending = switch (phase) {
    ImportPhaseView_NeedsCredentials() ||
    ImportPhaseView_Ready() ||
    ImportPhaseView_Choosing() ||
    ImportPhaseView_Reading() => true,
    _ => false,
  };
  if (!hasPending) return;
  try {
    workspaceImportCancel(session: session);
  } on Object {
    // Teardown must stay silent when session is already locked or busy.
  }
}

Future<void> runGuardedTransferOp({
  required bool Function() isActive,
  required Future<void> Function() run,
  required VoidCallback refreshStatus,
  required void Function(TransferApiErrorView error) onApiError,
  required void Function(String message) onUnexpectedError,
  VoidCallback? onFinally,
  AppLocalizations? l10n,
}) async {
  try {
    await run();
  } on TransferApiErrorView catch (error) {
    if (!isActive()) return;
    refreshStatus();
    onApiError(error);
  } on Object {
    if (!isActive()) return;
    refreshStatus();
    onUnexpectedError(transferGenericErrorText(l10n: l10n));
  } finally {
    if (isActive()) onFinally?.call();
  }
}

Future<({bool saved, String? successToast, String? errorToast})>
commitVaultImport({required String session, AppLocalizations? l10n}) async {
  final l = _l10n(l10n);
  final outcome = await workspaceCommitImport(session: session);
  return switch (outcome) {
    ImportCommitOutcomeView_Saved(
      :final importedEntries,
      :final targetGroupName,
    ) =>
      (
        saved: true,
        successToast: l.transferImportSuccess(
          importedEntries.toInt(),
          targetGroupName,
        ),
        errorToast: null,
      ),
    ImportCommitOutcomeView_Failed(:final issue) => (
      saved: false,
      successToast: null,
      errorToast: draftSaveIssueText(issue, l10n: l),
    ),
  };
}

/// Extracts toast feedback from vault export outcome; returns nulls when cancelled.
({String? successToast, String? errorToast}) resolveExportOutcome(
  VaultExportOutcomeView outcome, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (outcome) {
    VaultExportOutcomeView_Exported(:final format) => (
      successToast: format == ExportFormatView.kdbx
          ? l.transferExportKdbxSuccess
          : l.transferExportCsvSuccess,
      errorToast: null,
    ),
    VaultExportOutcomeView_Cancelled() => (
      successToast: null,
      errorToast: null,
    ),
    VaultExportOutcomeView_Failed(:final error) => (
      successToast: null,
      errorToast: transferFailureText(error, l10n: l),
    ),
  };
}
