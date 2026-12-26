import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_draft.dart';
import '../src/rust/api/workspace_save.dart';
import '../src/rust/api/workspace_structure.dart';
import 'access_feedback.dart';
import 'draft_save_feedback.dart';
import 'workspace_save_resolution.dart';

/// KDBX limits group nesting to 256 levels. The sidebar lists them all.
const int kWorkspaceNavigationDepth = 255;

String? workspaceOperationErrorText(
  Object error, {
  bool suppressBlockedSave = false,
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    DraftSaveIssueView issue =>
      suppressBlockedSave && draftSaveIssueBlocksSave(issue: issue)
          ? null
          : draftSaveIssueText(issue, l10n: l),
    OpenErrorView openError => errorText(openError, l10n: l),
    _ => l.commonOperationFailedRetry,
  };
}

class WorkspaceStartOutcome {
  const WorkspaceStartOutcome({
    this.start,
    this.publishedSettings,
    this.draft,
    this.draftResumeFailed = false,
    this.error,
  });

  final WorkspaceStartView? start;
  final LibrarySettingsView? publishedSettings;
  final DraftView? draft;
  final bool draftResumeFailed;
  final OpenErrorView? error;
}

class WorkspaceBrowseOutcome {
  const WorkspaceBrowseOutcome({
    this.page,
    this.selectedEntry,
    this.clearSelection = false,
    this.error,
  });

  final BrowsePageView? page;
  final BrowseEntryView? selectedEntry;
  final bool clearSelection;
  final OpenErrorView? error;
}

class WorkspaceHostPollResult {
  const WorkspaceHostPollResult({
    this.saveBlock,
    this.saveBlockChanged = false,
    this.settings,
    this.settingsChanged = false,
    this.errorMessage,
  });

  final SaveBlockKindView? saveBlock;
  final bool saveBlockChanged;
  final LibrarySettingsView? settings;
  final bool settingsChanged;
  final String? errorMessage;
}

WorkspaceStartOutcome loadWorkspaceStart() {
  try {
    final start = workspaceStart(navigationDepth: kWorkspaceNavigationDepth);
    final settings = workspaceLibrarySettings(session: start.session);
    DraftView? draft;
    var draftResumeFailed = false;
    if (start.writeRestriction == null) {
      try {
        draft = workspaceResumeDraft(session: start.session);
      } on DraftIssueView {
        draftResumeFailed = true;
      }
    }
    return WorkspaceStartOutcome(
      start: start,
      publishedSettings: settings,
      draft: draft,
      draftResumeFailed: draftResumeFailed,
    );
  } on OpenErrorView catch (error) {
    return WorkspaceStartOutcome(error: error);
  } on DraftSaveIssueView {
    return const WorkspaceStartOutcome(error: OpenErrorView.staleSession);
  }
}

WorkspaceBrowseOutcome queryWorkspaceBrowse({
  required String session,
  required BrowseScopeView scope,
  required String query,
  required BrowseOrderView order,
  required bool descending,
  required String? selectedId,
}) {
  try {
    final result = workspaceBrowse(
      session: session,
      scope: scope,
      query: query,
      order: order,
      descending: descending,
      selectedId: selectedId,
    );
    final selected = result.selectedMatches
        ? result.entries.where((e) => e.id == selectedId).firstOrNull
        : null;
    return WorkspaceBrowseOutcome(
      page: result,
      selectedEntry: selected,
      clearSelection: !result.selectedMatches,
    );
  } on OpenErrorView catch (error) {
    return WorkspaceBrowseOutcome(
      clearSelection: error == OpenErrorView.staleSession,
      error: error,
    );
  }
}

WorkspaceHostPollResult pollWorkspaceHostChanges({
  required WorkspaceStartView? start,
  required SaveBlockKindView? currentBlock,
  required LibrarySettingsView? publishedSettings,
}) {
  final block = saveBlockKind();
  final blockChanged = block != currentBlock;
  if (start == null) {
    return WorkspaceHostPollResult(
      saveBlock: block,
      saveBlockChanged: blockChanged,
    );
  }
  try {
    final settings = workspaceLibrarySettings(session: start.session);
    return WorkspaceHostPollResult(
      saveBlock: block,
      saveBlockChanged: blockChanged,
      settings: settings,
      settingsChanged: settings != publishedSettings,
    );
  } on DraftSaveIssueView catch (issue) {
    return WorkspaceHostPollResult(
      saveBlock: block,
      saveBlockChanged: blockChanged,
      errorMessage: issue == DraftSaveIssueView.expired
          ? null
          : draftSaveIssueText(issue),
    );
  }
}

/// Persists browse scope best-effort, suppressing stale/superseded errors.
Future<void> rememberWorkspaceScope({
  required String session,
  required BrowseScopeView scope,
  required bool Function() isActive,
  required void Function(String message) onError,
  AppLocalizations? l10n,
}) async {
  try {
    await workspaceRemember(session: session, scope: scope);
  } on OpenErrorView catch (error) {
    if (!isActive() || error == OpenErrorView.staleSession) return;
    final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
    onError(l.workspaceRememberScopeFailed);
  }
}

Future<bool> commitWorkspaceFavorite({
  required String session,
  required String entryId,
  required bool targetFavorite,
  required bool Function() isActive,
  required void Function(String message) onError,
  AppLocalizations? l10n,
}) async {
  try {
    await workspaceFavorite(
      session: session,
      id: entryId,
      favorite: targetFavorite,
    );
    return isActive();
  } on OpenErrorView catch (error) {
    if (isActive() && error != OpenErrorView.staleSession) {
      onError(errorText(error, l10n: l10n));
    }
    return false;
  }
}

Future<StructureActionView?> commitWorkspaceStructureUndo({
  required EffectHost host,
  required String session,
  required BigInt reference,
  required StructureUndoDirectionView direction,
  required bool Function() isDisposed,
  required void Function(String message) onError,
  AppLocalizations? l10n,
}) async {
  try {
    final receipt = await workspaceUndoStructure(
      session: session,
      reference: reference,
      direction: direction,
    );
    if (isDisposed()) return null;
    return receipt.action;
  } on Object catch (error) {
    if (!isDisposed()) {
      final message = workspaceOperationErrorText(
        error,
        suppressBlockedSave: true,
        l10n: l10n,
      );
      if (message != null) onError(message);
    }
    return null;
  }
}

Future<void> reloadWorkspaceAfterBlock({
  required EffectHost host,
  required String session,
  required bool Function() isDisposed,
  required void Function(String message) onError,
  AppLocalizations? l10n,
}) async {
  try {
    await workspaceReloadAfterSaveBlock(session: session);
  } on Object catch (error) {
    if (!isDisposed()) {
      onError(workspaceOperationErrorText(error, l10n: l10n)!);
    }
  }
}

Future<PostSaveResolution?> commitWorkspaceDraftSave({
  required EffectHost host,
  required String session,
  required DraftView draft,
  required BrowseScopeView currentScope,
  required bool Function() isSameSession,
}) async {
  final saved = await workspaceSaveDraft(
    session: session,
    revision: draft.revision,
  );
  if (!isSameSession()) return null;
  return resolvePostSave(saved: saved, currentScope: currentScope);
}
