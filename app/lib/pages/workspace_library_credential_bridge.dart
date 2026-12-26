import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/workspace_save.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'draft_save_feedback.dart';
import 'shared/core_labels.dart';
import 'shared/settings_feedback.dart';
import 'workspace_library_credentials_views.dart';

class LibraryCredentialBridge {
  const LibraryCredentialBridge({
    required this.host,
    required this.session,
    required this.isMounted,
    required this.onRefresh,
    required this.toastContext,
  });

  final EffectHost host;
  final String session;
  final bool Function() isMounted;
  final VoidCallback onRefresh;
  final BuildContext Function() toastContext;

  Future<LibraryKeyFile?> selectKeyFile(
    Future<CredentialKeyFileSelectionView?> reply,
  ) async {
    final selection = await reply;
    if (selection == null) return null;
    return (
      name: fallbackFileName(selection.displayName),
      reference: selection.reference,
    );
  }

  Future<void> releaseKeyFile(BigInt reference) async {
    try {
      workspaceClearCredentialKeyFile(session: session, reference: reference);
    } on DraftSaveIssueView catch (issue) {
      if (isMounted() && issue != DraftSaveIssueView.expired) {
        showToast(
          toastContext(),
          draftSaveIssueText(issue, l10n: toastContext().l10n),
          tone: KToastTone.error,
        );
      }
    }
  }

  Future<CredentialSaveResult> finishSave(
    Future<void> Function() request, {
    bool retry = false,
  }) async {
    try {
      await request();
      return (issue: null, verify: false);
    } on DraftSaveIssueView catch (issue) {
      final verify =
          issue == DraftSaveIssueView.readbackUnavailable ||
          (retry && issue == DraftSaveIssueView.busy);
      return (
        issue: verify ? DraftSaveIssueView.readbackUnavailable : issue,
        verify: verify,
      );
    } finally {
      if (isMounted()) onRefresh();
    }
  }

  LibraryCredentialsCallbacks buildCallbacks({
    required void Function({required bool busy, required String? issue})
    onStateChanged,
    required BigInt? Function() pendingCredentialsReadback,
  }) => buildLibraryCredentialsCallbacks(
    onStateChanged: onStateChanged,
    onSaved: () => showToast(
      toastContext(),
      toastContext().l10n.credentialsUpdatedToast,
      tone: KToastTone.success,
    ),
    onPickKeyFile: () =>
        selectKeyFile(workspacePickCredentialKeyFile(session: session)),
    onGenerateKeyFile: () =>
        selectKeyFile(workspaceGenerateCredentialKeyFile(session: session)),
    onReleaseKeyFile: releaseKeyFile,
    validate: (change) {
      try {
        workspaceValidateCredentialsDetail(session: session, change: change);
        return null;
      } on CredentialValidationErrorView catch (error) {
        return error;
      }
    },
    submit: (change) => finishSave(
      () => workspaceChangeCredentials(session: session, change: change),
    ),
    verify: () {
      final reference = pendingCredentialsReadback();
      if (reference == null) {
        return Future.value((issue: DraftSaveIssueView.expired, verify: false));
      }
      return finishSave(
        () => workspaceRetryCredentialsReadback(
          session: session,
          reference: reference,
        ),
        retry: true,
      );
    },
  );
}
