import 'package:flutter/widgets.dart' show Locale;

import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace_transfer.dart';

String targetSlotLabel(TargetSlotView slot, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (slot) {
    TargetSlotView.title => l.transferSlotTitle,
    TargetSlotView.username => l.transferSlotUsername,
    TargetSlotView.password => l.transferSlotPassword,
    TargetSlotView.url => l.transferSlotUrl,
    TargetSlotView.totp => l.transferSlotTotp,
    TargetSlotView.groupPath => l.transferSlotGroupPath,
    TargetSlotView.notes => l.transferSlotNotes,
    TargetSlotView.tags => l.transferSlotTags,
    TargetSlotView.bankCardFields => l.transferSlotBankCardFields,
    TargetSlotView.identityFields => l.transferSlotIdentityFields,
    TargetSlotView.serverFields => l.transferSlotServerFields,
    TargetSlotView.passkeyBundle => l.transferSlotPasskeyBundle,
    TargetSlotView.attachmentBundle => l.transferSlotAttachmentBundle,
    TargetSlotView.customPlain => l.transferSlotCustomPlain,
    TargetSlotView.customProtected => l.transferSlotCustomProtected,
    TargetSlotView.ignore => l.transferSlotIgnore,
  };
}

String transferErrorText(TransferErrorView error, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    TransferErrorView.kdbxFileUseVaultOpen => l.transferErrorKdbxUseOpen,
    TransferErrorView.encryptedExportUnsupported =>
      l.transferErrorEncryptedUnsupported,
    TransferErrorView.emptySource => l.transferErrorEmptySource,
    TransferErrorView.unrecognizedFormat => l.transferErrorUnrecognizedFormat,
    TransferErrorView.tooLarge => l.transferErrorTooLarge,
    TransferErrorView.tooManyItems => l.transferErrorTooManyItems,
    TransferErrorView.resourceLimit => l.transferErrorResourceLimit,
    TransferErrorView.corrupted => l.transferErrorCorrupted,
    TransferErrorView.notUtf8 => l.transferErrorNotUtf8,
    TransferErrorView.wrongPassword => l.transferErrorWrongPassword,
    TransferErrorView.invalidKeyFile => l.transferErrorInvalidKeyFile,
    TransferErrorView.unsupportedVersion => l.transferErrorUnsupportedVersion,
    TransferErrorView.encodeFailed => l.transferErrorEncodeFailed,
  };
}

String fileTransferErrorText(FileErrorView error, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    FileErrorView.invalidReference => l.transferFileInvalidReference,
    FileErrorView.notFound => l.transferFileNotFound,
    FileErrorView.permissionDenied => l.transferFilePermissionDenied,
    FileErrorView.tooLarge => l.transferErrorTooLarge,
    FileErrorView.alreadyExists => l.transferFileAlreadyExists,
    FileErrorView.outcomeUncertain => l.transferFileOutcomeUncertain,
    FileErrorView.unsupported => l.transferFileUnsupported,
    FileErrorView.io => l.transferFileIo,
    FileErrorView.unexpected => l.transferFileUnexpected,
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
  TransferFailureView_File(:final field0) => fileTransferErrorText(
    field0,
    l10n: l10n,
  ),
};

String transferApiErrorText(
  TransferApiErrorView error, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    TransferApiErrorView.stale => l.transferApiStale,
    TransferApiErrorView.busy => l.transferApiBusy,
    TransferApiErrorView.readOnly => l.transferApiReadOnly,
    TransferApiErrorView.saveBlocked => l.transferApiSaveBlocked,
    TransferApiErrorView.unsavedDraft => l.transferApiUnsavedDraft,
    TransferApiErrorView.notReady => l.transferApiNotReady,
    TransferApiErrorView.wrongPassword => l.transferErrorWrongPassword,
    TransferApiErrorView.invalidSlot => l.transferApiInvalidSlot,
    TransferApiErrorView.unsupported => l.transferApiUnsupported,
  };
}

String importFooterSummaryText(
  ImportPreviewView preview, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  if (preview.noFieldsSelected) return l.transferFooterNoFields;
  if (preview.importableAttachments > BigInt.zero) {
    return l.transferFooterEntriesAndAttachments(
      '${preview.importableEntries}',
      '${preview.importableAttachments}',
    );
  }
  return l.transferFooterEntriesOnly('${preview.importableEntries}');
}

String importSlotLabel(
  ImportSlotView slot, {
  required bool isCsv,
  AppLocalizations? l10n,
}) {
  if (isCsv) return slot.label;
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (slot.label) {
    'vault' || 'folder' || 'folders' => l.transferSlotGroupPath,
    'title' || 'name' => l.fieldTitle,
    'subtitle' => l.transferSlotSubtitle,
    'username' || 'login.username' => l.fieldUsername,
    'email' => l.transferSlotEmail,
    'password' || 'login.password' => l.fieldPassword,
    'url' || 'login.uris[0]' => l.fieldUrl,
    'urls' || 'login.uris[2..]' => l.transferSlotExtraUrls,
    'totp' || 'login.totp' => l.commonTotp,
    'creditCard' || 'creditcard' || 'card' => l.transferSlotBankCardFields,
    'identity' => l.transferSlotIdentityFields,
    'server' => l.transferSlotServerFields,
    'notes' || 'note' => l.fieldNotes,
    'tags' => l.commonTags,
    'archived' => l.transferSlotArchived,
    'reprompt' => l.transferSlotReprompt,
    'sections.fields' || 'fields' => l.transferSlotCustomPlain,
    'sections.concealed' ||
    'fields.hidden' ||
    'fields.sensitive' => l.transferSlotCustomProtected,
    'files/*' || 'files' || 'attachments' => l.commonAttachments,
    'passkey' || 'fido2Credentials' => l.commonPasskey,
    _ => slot.label,
  };
}

String? slotSampleText(ImportSlotView slot, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  if (slot.unimportable case final reason?) {
    return switch (reason) {
      UnimportableReasonView_PasskeyMissingPrivateKey(:final count) =>
        l.transferUnimportablePasskey('$count'),
      UnimportableReasonView_AttachmentNotBundled(:final count) =>
        l.transferUnimportableAttachment('$count'),
    };
  }
  if (slot.target == TargetSlotView.ignore) {
    return null;
  }
  final sample = slot.sample?.trim();
  if (sample != null && sample.isNotEmpty) return sample;
  return null;
}

String csvExportWarningText(ExportAuditView audit, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  final parts = <String>[
    if (audit.omittedPasskeys > BigInt.zero)
      l.transferOmittedPasskeys(audit.omittedPasskeys.toInt()),
    if (audit.omittedAttachments > BigInt.zero)
      l.transferOmittedAttachments(audit.omittedAttachments.toInt()),
    if (audit.omittedExtendedEntries > BigInt.zero)
      l.transferOmittedExtendedFields(audit.omittedExtendedEntries.toInt()),
  ];
  return switch (parts) {
    [] => l.transferCsvWarningNone,
    [final only] => l.transferCsvWarningOne(only),
    [final first, final second] => l.transferCsvWarningTwo(first, second),
    [final first, final second, final third] => l.transferCsvWarningThree(
      first,
      second,
      third,
    ),
    _ => audit.warningText,
  };
}

void tryCancelWorkspaceImport(String session) {
  try {
    workspaceImportCancel(session: session);
  } on Object {
    return;
  }
}
