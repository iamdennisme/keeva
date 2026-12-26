import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../pages/draft_save_feedback.dart';
import '../src/rust/api/close.dart';
import '../src/rust/api/ui.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'effect_host.dart';

Future<bool> handleCloseRequest(
  EffectHost host,
  GlobalKey<NavigatorState> navigator,
  String id,
  CloseScopeView scope, {
  required bool Function() canRequestClose,
  required bool Function() hasUnsubmittedInput,
  bool Function({required String requestId})? isRequestActive,
  Future<void> Function()? onBeforePrompt,
}) => _CloseFlowRunner(
  host: host,
  resolveNavigator: () => navigator.currentState,
  id: id,
  scope: scope,
  canRequestClose: canRequestClose,
  hasUnsubmittedInput: hasUnsubmittedInput,
  isRequestActive: isRequestActive ?? closeRequestActive,
  onBeforePrompt: onBeforePrompt,
).run();

Future<bool> handleCloseRequestWithNavigator(
  EffectHost host,
  NavigatorState? nav,
  String id,
  CloseScopeView scope, {
  required bool Function() canRequestClose,
  required bool Function() hasUnsubmittedInput,
  bool Function({required String requestId})? isRequestActive,
  Future<void> Function()? onBeforePrompt,
}) => _CloseFlowRunner(
  host: host,
  resolveNavigator: () => nav,
  id: id,
  scope: scope,
  canRequestClose: canRequestClose,
  hasUnsubmittedInput: hasUnsubmittedInput,
  isRequestActive: isRequestActive ?? closeRequestActive,
  onBeforePrompt: onBeforePrompt,
).run();

class _CloseFlowRunner {
  _CloseFlowRunner({
    required this.host,
    required this.resolveNavigator,
    required this.id,
    required this.scope,
    required this.canRequestClose,
    required this.hasUnsubmittedInput,
    required this.isRequestActive,
    this.onBeforePrompt,
  });

  final EffectHost host;
  final NavigatorState? Function() resolveNavigator;
  final String id;
  final CloseScopeView scope;
  final bool Function() canRequestClose;
  final bool Function() hasUnsubmittedInput;
  final bool Function({required String requestId}) isRequestActive;
  final Future<void> Function()? onBeforePrompt;
  bool _promptActivated = false;

  Future<void>? _activateBeforePrompt() {
    if (_promptActivated) return null;
    _promptActivated = true;
    return onBeforePrompt?.call();
  }

  KModalRoute<CloseDecisionView>? _dialog;
  KModalRoute<void>? _savingDialog;
  Completer<void>? _waiter;
  int _wakeSeq = 0;
  int _requestSeq = 0;
  bool _cancelledByCore = false;
  bool _settled = false;
  String? _lastSaveError;

  NavigatorState? _liveNav() {
    final current = resolveNavigator();
    return current != null && current.mounted ? current : null;
  }

  bool _isRequestActiveSafe(String requestId) {
    try {
      return isRequestActive(requestId: requestId);
    } on Object {
      return false;
    }
  }

  void _wake() {
    _wakeSeq++;
    final pending = _waiter;
    _waiter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }
  }

  void _onHostChanged() {
    if (_settled || _cancelledByCore) return;
    if (_isRequestActiveSafe(id)) {
      _wake();
      return;
    }
    _cancelledByCore = true;
    final activeDialog = _dialog;
    _dialog = null;
    removeRouteSafely(activeDialog);
    final activeSaving = _savingDialog;
    _savingDialog = null;
    removeRouteSafely(activeSaving);
    _wake();
  }

  CloseReplyView _request() {
    _requestSeq = _wakeSeq;
    return requestClose(
      requestId: id,
      scope: scope,
      unsubmitted: hasUnsubmittedInput(),
    );
  }

  CloseReplyView _decide(CloseDecisionView decision) {
    _requestSeq = _wakeSeq;
    return decideClose(requestId: id, decision: decision);
  }

  Future<bool> run() async {
    if (!canRequestClose()) return false;
    final noticeSubscription = host.notices.listen((notice) {
      if (notice case GlobalNoticeView_CloseSaveSettled(:final requestId)
          when requestId == id) {
        _wake();
      }
    });
    final accessSub = host.accessChanges.listen((_) => _onHostChanged());
    final workspaceSub = host.workspaceChanges.listen((_) => _onHostChanged());
    try {
      var result = _request();
      while (!_cancelledByCore) {
        switch (result) {
          case CloseReplyView_Allow():
            _settled = true;
            return true;
          case CloseReplyView_Cancel():
            return false;
          case CloseReplyView_Confirm(:final canSave):
            result = await _confirm(canSave);
          case CloseReplyView_StartSave(:final immediateIssue):
            result = await _startSave(immediateIssue);
          case CloseReplyView_WaitForSave():
            result = await _waitForSave();
        }
      }
      return false;
    } on Object {
      if (!_settled && !_cancelledByCore && _isRequestActiveSafe(id)) {
        _decide(CloseDecisionView.continueEditing);
      }
      return false;
    } finally {
      _waiter = null;
      final activeDialog = _dialog;
      _dialog = null;
      removeRouteSafely(activeDialog);
      final activeSaving = _savingDialog;
      _savingDialog = null;
      removeRouteSafely(activeSaving);
      unawaited(noticeSubscription.cancel());
      unawaited(accessSub.cancel());
      unawaited(workspaceSub.cancel());
    }
  }

  Future<CloseReplyView> _confirm(bool canSave) async {
    if (_cancelledByCore || !_isRequestActiveSafe(id)) {
      _cancelledByCore = true;
      return const CloseReplyView.cancel();
    }
    if (_activateBeforePrompt() case final activation?) {
      try {
        await activation;
      } on Object {
        // Window activation failure must not abort the close confirmation prompt.
      }
    }
    if (_cancelledByCore || !_isRequestActiveSafe(id)) {
      _cancelledByCore = true;
      return const CloseReplyView.cancel();
    }
    final nav = _liveNav();
    final context = nav?.overlay?.context;
    if (nav == null || context == null || !context.mounted) {
      _decide(CloseDecisionView.continueEditing);
      return const CloseReplyView.cancel();
    }
    final route = closeConfirmationRoute(
      context,
      scope: scope,
      canSave: canSave,
      error: _lastSaveError,
    );
    _dialog = route;
    final choice = await nav.push(route);
    if (identical(_dialog, route)) _dialog = null;
    if (_cancelledByCore || !_isRequestActiveSafe(id)) {
      _cancelledByCore = true;
      return const CloseReplyView.cancel();
    }
    return _decide(
      canRequestClose() && choice != null
          ? choice
          : CloseDecisionView.continueEditing,
    );
  }

  Future<CloseReplyView> _startSave(DraftSaveIssueView? immediateIssue) async {
    if (_activateBeforePrompt() case final activation?) {
      try {
        await activation;
      } on Object {
        // Window activation failure must not abort the close confirmation prompt.
      }
    }
    _lastSaveError = null;
    if (_cancelledByCore || !_isRequestActiveSafe(id)) {
      _cancelledByCore = true;
      return const CloseReplyView.cancel();
    }
    if (immediateIssue != null &&
        !draftSaveIssueBlocksSave(issue: immediateIssue)) {
      _lastSaveError = draftSaveIssueText(immediateIssue);
    }
    final next = _request();
    if (next is! CloseReplyView_Confirm && _lastSaveError != null) {
      final overlay = _liveNav()?.overlay;
      if (overlay != null && overlay.mounted) {
        KStatusToast.showIn(overlay, _lastSaveError!, tone: KToastTone.error);
      }
      _lastSaveError = null;
    }
    return next;
  }

  Future<CloseReplyView> _waitForSave() async {
    if (_cancelledByCore || !_isRequestActiveSafe(id)) {
      _cancelledByCore = true;
      return const CloseReplyView.cancel();
    }
    if (_activateBeforePrompt() case final activation?) {
      try {
        await activation;
      } on Object {
        // Window activation failure must not abort the close confirmation prompt.
      }
    }
    if (_cancelledByCore || !_isRequestActiveSafe(id)) {
      _cancelledByCore = true;
      return const CloseReplyView.cancel();
    }
    if (_wakeSeq == _requestSeq) {
      final nextWake = Completer<void>();
      _waiter = nextWake;
      await _withCloseSavingDialog(
        _liveNav(),
        () => nextWake.future,
        onRouteCreated: (route) => _savingDialog = route,
        onRouteCleared: (route) {
          if (identical(_savingDialog, route)) _savingDialog = null;
        },
      );
      if (identical(_waiter, nextWake)) _waiter = null;
    }
    if (_cancelledByCore || !_isRequestActiveSafe(id)) {
      _cancelledByCore = true;
      return const CloseReplyView.cancel();
    }
    return _request();
  }
}

Future<T> _withCloseSavingDialog<T>(
  NavigatorState? nav,
  Future<T> Function() run, {
  void Function(KModalRoute<void>)? onRouteCreated,
  void Function(KModalRoute<void>)? onRouteCleared,
}) async {
  final activeNav = nav != null && nav.mounted ? nav : null;
  final context = activeNav?.overlay?.context;
  KModalRoute<void>? route;
  if (activeNav != null && context != null && context.mounted) {
    route = KModalRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('en'));
        final ui = KUi.of(context);
        return PopScope<void>(
          canPop: false,
          child: KDialogShell(
            key: const Key('close-flow-saving'),
            title: l10n.hostCloseSavingTitle,
            showClose: false,
            child: Row(
              spacing: KSpace.sm,
              children: [
                const KSpinner(key: Key('close-flow-saving-spinner')),
                Expanded(
                  child: Text(
                    l10n.hostCloseSavingDetail,
                    style: ui.style(
                      ui.type.caption,
                      color: ui.colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    onRouteCreated?.call(route);
    unawaited(activeNav.push(route));
  }
  try {
    return await run();
  } finally {
    if (route != null) onRouteCleared?.call(route);
    removeRouteSafely(route);
  }
}

KModalRoute<CloseDecisionView> closeConfirmationRoute(
  BuildContext context, {
  required CloseScopeView scope,
  required bool canSave,
  String? error,
}) {
  final l10n =
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));
  final (title, action, discard) = switch ((scope, canSave)) {
    (CloseScopeView.window, true) => (
      l10n.hostCloseWindowSaveTitle,
      l10n.hostCloseWindowSaveAction,
      l10n.hostCloseWindowDiscardAction,
    ),
    (CloseScopeView.window, false) => (
      l10n.hostCloseWindowDiscardTitle,
      l10n.hostCloseWindowDiscardAction,
      l10n.hostCloseWindowDiscardAction,
    ),
    (CloseScopeView.process, true) => (
      l10n.hostCloseProcessSaveTitle,
      l10n.hostCloseProcessSaveAction,
      l10n.hostCloseProcessDiscardAction,
    ),
    (CloseScopeView.process, false) => (
      l10n.hostCloseProcessDiscardTitle,
      l10n.hostCloseProcessDiscardAction,
      l10n.hostCloseProcessDiscardAction,
    ),
  };
  final detail = canSave
      ? l10n.hostCloseSaveDetail
      : l10n.hostCloseDiscardDetail;
  return confirmationRoute<CloseDecisionView>(
    context,
    cancelled: CloseDecisionView.continueEditing,
    builder: (choose) => KConfirmation(
      key: const Key('close-confirmation'),
      title: title,
      detail: detail,
      error: error,
      cancel: l10n.settingsLeaveCancel,
      onCancel: () => choose(CloseDecisionView.continueEditing),
      action: action,
      onAction: () =>
          choose(canSave ? CloseDecisionView.save : CloseDecisionView.discard),
      danger: !canSave,
      alternative: canSave
          ? (label: discard, onPressed: () => choose(CloseDecisionView.discard))
          : null,
    ),
  );
}
