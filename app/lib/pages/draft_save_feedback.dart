import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace_draft.dart';
import '../src/rust/api/workspace_save.dart';

AppLocalizations _l10n(AppLocalizations? l10n) =>
    l10n ?? lookupAppLocalizations(const Locale('zh'));

String draftIssueText(DraftIssueKindView issue, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (issue) {
    DraftIssueKindView.stale => l.draftIssueStale,
    DraftIssueKindView.busy => l.draftIssueBusy,
    DraftIssueKindView.unavailable => l.draftIssueUnavailable,
    DraftIssueKindView.alreadyOpen => l.draftIssueAlreadyOpen,
    DraftIssueKindView.invalidField => l.draftIssueInvalidField,
    DraftIssueKindView.duplicateField => l.draftIssueDuplicateField,
    DraftIssueKindView.invalidGroup => l.draftIssueInvalidGroup,
    DraftIssueKindView.invalidTag => l.draftIssueInvalidTag,
    DraftIssueKindView.invalidTotp => l.draftIssueInvalidTotp,
    DraftIssueKindView.replaceAttachment => l.draftIssueReplaceAttachment,
    DraftIssueKindView.attachmentExpired => l.draftIssueAttachmentExpired,
    DraftIssueKindView.titleRequired => l.draftIssueTitleRequired,
    DraftIssueKindView.templateWouldRemoveFields =>
      l.draftIssueTemplateWouldRemoveFields,
    DraftIssueKindView.limit => l.draftIssueLimit,
    DraftIssueKindView.protectionFailed => l.draftIssueProtectionFailed,
  };
}

String draftSaveIssueText(DraftSaveIssueView issue, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (issue) {
    DraftSaveIssueView.busy => l.draftSaveIssueBusy,
    DraftSaveIssueView.unavailable => l.draftSaveIssueUnavailable,
    DraftSaveIssueView.unsupported => l.commonSaveUnsupportedLocation,
    DraftSaveIssueView.expired => l.draftSaveIssueExpired,
    DraftSaveIssueView.noChanges => l.draftSaveIssueNoChanges,
    DraftSaveIssueView.titleRequired => l.draftIssueTitleRequired,
    DraftSaveIssueView.conflict => l.draftSaveIssueConflict,
    DraftSaveIssueView.externalModification =>
      l.draftSaveIssueExternalModification,
    DraftSaveIssueView.notFound => l.draftSaveIssueNotFound,
    DraftSaveIssueView.alreadyExists => l.draftSaveIssueAlreadyExists,
    DraftSaveIssueView.permissionDenied => l.draftSaveIssuePermissionDenied,
    DraftSaveIssueView.limit => l.draftSaveIssueLimit,
    DraftSaveIssueView.candidate => l.draftSaveIssueCandidate,
    DraftSaveIssueView.writeFailed => l.draftSaveIssueWriteFailed,
    DraftSaveIssueView.readFailed => l.draftSaveIssueReadFailed,
    DraftSaveIssueView.readbackUnavailable =>
      l.draftSaveIssueReadbackUnavailable,
    DraftSaveIssueView.outcomeUncertain => l.draftSaveIssueOutcomeUncertain,
    DraftSaveIssueView.invalidLibraryName => l.draftSaveIssueInvalidLibraryName,
    DraftSaveIssueView.invalidHistoryLimit =>
      l.draftSaveIssueInvalidHistoryLimit,
    DraftSaveIssueView.confirmationRequired =>
      l.draftSaveIssueConfirmationRequired,
    DraftSaveIssueView.emptyCredential => l.draftSaveIssueEmptyCredential,
    DraftSaveIssueView.currentCredentialRequired =>
      l.draftSaveIssueCurrentCredentialRequired,
    DraftSaveIssueView.credentialTooLong => l.draftSaveIssueCredentialTooLong,
    DraftSaveIssueView.credentialConfirmationMismatch =>
      l.draftSaveIssueCredentialConfirmationMismatch,
    DraftSaveIssueView.currentCredentialRejected =>
      l.draftSaveIssueCurrentCredentialRejected,
    DraftSaveIssueView.credentialKeyFileFailed =>
      l.draftSaveIssueCredentialKeyFileFailed,
    DraftSaveIssueView.credentialSameFile => l.draftSaveIssueCredentialSameFile,
    DraftSaveIssueView.policyInvalidName => l.fillPolicyErrorInvalidName,
    DraftSaveIssueView.policyDuplicateName => l.fillPolicyErrorDuplicateName,
    DraftSaveIssueView.policyInvalidSequence =>
      l.fillPolicyErrorInvalidSequence,
    DraftSaveIssueView.policyNotFound => l.fillPolicyErrorNotFound,
    DraftSaveIssueView.policyBuiltinImmutable =>
      l.fillPolicyErrorBuiltinImmutable,
  };
}

String? draftAttachmentErrorText(
  DraftAttachmentStatusView? status, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (status) {
    DraftAttachmentStatusView_ReadFailed(:final error) => switch (error) {
      FileErrorView.notFound => l.draftAttachmentErrorNotFound,
      FileErrorView.permissionDenied => l.draftAttachmentErrorPermissionDenied,
      FileErrorView.tooLarge => l.draftAttachmentErrorTooLarge,
      _ => l.draftAttachmentErrorGeneric,
    },
    _ => null,
  };
}
