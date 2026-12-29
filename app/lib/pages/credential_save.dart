import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/autofill.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'credential_save_views.dart';
import 'draft_save_feedback.dart';

class CredentialSavePresenter {
  CredentialSavePresenter({
    required this._host,
    required this._contextGetter,
    required this._canPresent,
    CredentialSaveView? Function()? readSave,
    this._canSave,
    this._confirmSave,
    this._cancelSave,
    this._dismissSave,
    this._retryReadback,
  }) : _readSave = readSave ?? defaultRead;

  final EffectHost _host;
  final BuildContext? Function() _contextGetter;
  final bool Function() _canPresent;
  final CredentialSaveView? Function() _readSave;
  final bool Function(CredentialSaveConfirmInput input)? _canSave;
  final Future<CredentialSaveOutcomeView> Function(
    CredentialSaveConfirmInput input,
  )?
  _confirmSave;
  final void Function(String saveId)? _cancelSave;
  final void Function(String saveId)? _dismissSave;
  final Future<CredentialSaveOutcomeView> Function(
    String session,
    String saveId,
  )?
  _retryReadback;

  CredentialSaveView? _pending;
  PopupRoute<void>? _route;
  String? _displayedId;
  bool _queued = false;
  bool _disposed = false;

  static CredentialSaveView? defaultRead({String? saveId}) {
    try {
      return credentialSaveView(saveId: saveId);
    } on OpenErrorView {
      return null;
    }
  }

  void refresh(CredentialSaveView? pending) {
    if (_disposed) return;
    _pending = pending;
    schedule();
  }

  void schedule() {
    if (_disposed || _queued || (_pending == null && _route == null)) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      if (_disposed) return;
      final context = _contextGetter();
      if (context != null && context.mounted) unawaited(_present());
    });
  }

  Future<void> _present() async {
    if (_disposed) return;
    final view = _pending;
    final route = _route;
    if (route != null) {
      if (view?.saveId != _displayedId) removeRouteSafely(route);
      return;
    }
    if (view == null || !_canPresent()) return;
    final context = _contextGetter();
    if (context == null || !context.mounted) return;
    final dialog = _buildDialogRoute(context, view);
    final id = view.saveId;
    _displayedId = id;
    _route = dialog;
    try {
      await Navigator.of(context).push(dialog);
    } finally {
      if (identical(_route, dialog)) {
        _route = null;
        _displayedId = null;
      }
      if (!_disposed && (_contextGetter()?.mounted ?? false)) {
        final next = _readSave();
        if (next?.saveId != id) {
          refresh(next);
        } else {
          _pending = next;
        }
      }
    }
  }

  KModalRoute<void> _buildDialogRoute(
    BuildContext context,
    CredentialSaveView view,
  ) => KModalRoute<void>(
    context: context,
    barrierDismissible: false,
    sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
    builder: (routeContext) => CredentialSaveDialog(
      initial: view,
      host: _host,
      readSave: _readSave,
      canSave: _canSave,
      confirmSave: _confirmSave,
      cancelSave: _cancelSave,
      dismissSave: _dismissSave,
      retryReadback: _retryReadback,
      onClose: () {
        if (routeContext.mounted) Navigator.of(routeContext).pop();
      },
      onCompleted: (updated) {
        final parent = _contextGetter();
        if (parent != null && parent.mounted) {
          KStatusToast.show(
            parent,
            updated
                ? parent.l10n.webCredentialUpdatedToast
                : parent.l10n.webCredentialSavedToast,
            tone: KToastTone.success,
          );
        }
      },
    ),
  );

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pending = null;
    final route = _route;
    _route = null;
    _displayedId = null;
    scheduleSafeRouteRemoval(route);
  }
}

class CredentialSaveDialog extends StatelessWidget {
  const CredentialSaveDialog({
    super.key,
    required this.initial,
    required this.host,
    required this.onClose,
    this.onCompleted,
    this.readSave,
    this.canSave,
    this.confirmSave,
    this.cancelSave,
    this.dismissSave,
    this.retryReadback,
  });

  final CredentialSaveView initial;
  final EffectHost host;
  final VoidCallback onClose;
  final ValueChanged<bool>? onCompleted;
  final CredentialSaveView? Function()? readSave;
  final bool Function(CredentialSaveConfirmInput input)? canSave;
  final Future<CredentialSaveOutcomeView> Function(
    CredentialSaveConfirmInput input,
  )?
  confirmSave;
  final void Function(String saveId)? cancelSave;
  final void Function(String saveId)? dismissSave;
  final Future<CredentialSaveOutcomeView> Function(
    String session,
    String saveId,
  )?
  retryReadback;

  @override
  Widget build(BuildContext context) => CredentialSaveContent(
    initial: initial,
    host: host,
    onClose: onClose,
    onCompleted: onCompleted,
    readSave: readSave,
    canSave: canSave,
    confirmSave: confirmSave,
    cancelSave: cancelSave,
    dismissSave: dismissSave,
    retryReadback: retryReadback,
    asPage: false,
    dismissOnComplete: true,
  );
}

class CredentialSaveContent extends StatefulWidget {
  const CredentialSaveContent({
    super.key,
    required this.initial,
    required this.host,
    required this.onClose,
    this.onCompleted,
    this.readSave,
    this.canSave,
    this.confirmSave,
    this.cancelSave,
    this.dismissSave,
    this.retryReadback,
    this.asPage = false,
    this.dismissOnComplete = true,
  });

  final CredentialSaveView initial;
  final EffectHost host;
  final VoidCallback onClose;
  final ValueChanged<bool>? onCompleted;
  final CredentialSaveView? Function()? readSave;
  final bool Function(CredentialSaveConfirmInput input)? canSave;
  final Future<CredentialSaveOutcomeView> Function(
    CredentialSaveConfirmInput input,
  )?
  confirmSave;
  final void Function(String saveId)? cancelSave;
  final void Function(String saveId)? dismissSave;
  final Future<CredentialSaveOutcomeView> Function(
    String session,
    String saveId,
  )?
  retryReadback;
  final bool asPage;
  final bool dismissOnComplete;

  @override
  State<CredentialSaveContent> createState() => _CredentialSaveContentState();
}

class _CredentialSaveContentState extends State<CredentialSaveContent>
    with WidgetsBindingObserver {
  final _title = TextEditingController();
  final _username = TextEditingController();
  final _url = TextEditingController();
  late CredentialSaveView _view;
  late final StreamSubscription<void> _updates;
  String? _targetId;
  String? _inlineError;
  bool _createNew = false;
  bool _crossSite = false;
  bool _busy = false;
  bool _saving = false;
  bool _closed = false;
  bool _completedNotified = false;

  String? _defaultEntryId(CredentialSaveView view) {
    if (view.entries.isEmpty) return null;
    final suggested = view.suggestedEntryId;
    if (suggested != null) {
      for (final entry in view.entries) {
        if (entry.entryId == suggested) return entry.entryId;
      }
    }
    // Require explicit user tap when multiple accounts match ambiguously.
    return view.entries.length == 1 ? view.entries.first.entryId : null;
  }

  CredentialSaveEntryView? get _entry {
    for (final entry in _view.entries) {
      if (entry.entryId == _targetId) return entry;
    }
    return null;
  }

  bool get _pending => _view.phase is CredentialSavePhaseView_PendingConfirm;

  bool get _requiresCrossSiteConfirm {
    if (_view.crossSiteIframe) return true;
    if (_createNew) return false;
    return _entry?.requiresCrossSiteConfirm == true;
  }

  CredentialSaveConfirmInput? _confirmInput() {
    if (_createNew) {
      return CredentialSaveConfirmInput(
        saveId: _view.saveId,
        target: CredentialSaveTargetInput.newLogin(
          title: _title.text.trim(),
          username: _username.text.trim(),
          url: _url.text.trim(),
        ),
        crossSiteConfirmed: _crossSite,
      );
    }
    final entry = _entry;
    if (entry == null) return null;
    return CredentialSaveConfirmInput(
      saveId: _view.saveId,
      target: CredentialSaveTargetInput.existing(entryId: entry.entryId),
      crossSiteConfirmed: _crossSite,
    );
  }

  bool _canSaveFor(CredentialSaveConfirmInput? input) {
    if (_busy || !_pending || !_view.canSave || input == null) return false;
    final check = widget.canSave ?? (value) => canSaveCredential(input: value);
    return check(input);
  }

  void _notifyCompleted(bool updated) {
    if (_completedNotified || _closed) return;
    _completedNotified = true;
    widget.onCompleted?.call(updated);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _view = widget.initial;
    _title.text = _view.prefillTitle;
    _username.text = _view.prefillUsername;
    _url.text = _view.prefillUrl;
    _targetId = _defaultEntryId(_view);
    _createNew =
        _view.mode == CredentialSaveModeView.saveNew || _view.entries.isEmpty;
    _updates = widget.host.autofillChanges.listen((_) {
      if (!mounted || _closed || _busy) return;
      _reload();
    });
    if (_view.phase case CredentialSavePhaseView_Completed(:final updated)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_closed) _notifyCompleted(updated);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updates.cancel();
    _title.dispose();
    _username.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closed) return;
    if (state == AppLifecycleState.resumed && !_busy) {
      _reload();
    }
  }

  void _leave() {
    if (_closed) return;
    _closed = true;
    widget.onClose();
  }

  void _reload() {
    if (_closed || !mounted) return;
    final next = (widget.readSave ?? CredentialSavePresenter.defaultRead)();
    if (next == null || next.saveId != _view.saveId) {
      _leave();
      return;
    }
    setState(() {
      _view = next;
      if (_view.entries.isEmpty) {
        _createNew = true;
        _targetId = null;
      } else if (!_createNew && _entry == null) {
        _targetId = _defaultEntryId(_view);
      }
    });
    if (next.phase case CredentialSavePhaseView_Completed(:final updated)) {
      _notifyCompleted(updated);
      if (widget.dismissOnComplete) _dismiss();
    }
  }

  void _showInlineError(String message) {
    if (mounted) setState(() => _inlineError = message);
  }

  Future<void> _act(
    FutureOr<CredentialSaveOutcomeView?> Function() action, {
    bool save = false,
    bool leave = false,
  }) async {
    if (_busy || _closed) return;
    setState(() {
      _busy = true;
      _saving = save;
      _inlineError = null;
    });
    var failed = false;
    var completed = false;
    try {
      final outcome = await action();
      if (!mounted) return;
      switch (outcome) {
        case CredentialSaveOutcomeView_Saved(:final updated):
          completed = true;
          _notifyCompleted(updated);
        case CredentialSaveOutcomeView_Failed(:final issue):
          failed = true;
          _showInlineError(draftSaveIssueText(issue, l10n: context.l10n));
        case CredentialSaveOutcomeView_Unchanged() || null:
          break;
      }
    } on DraftSaveIssueView catch (issue) {
      failed = true;
      if (mounted) {
        _showInlineError(draftSaveIssueText(issue, l10n: context.l10n));
      }
    } on OpenErrorView {
      // Rust revoked this save. The reload below closes the dialog.
    } finally {
      if (mounted && !(completed && !widget.dismissOnComplete)) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
    if (!mounted || _closed) return;
    if (completed && !widget.dismissOnComplete) return;
    if (leave) {
      if (!failed) _leave();
    } else {
      _reload();
    }
  }

  void _cancel() => _act(() {
    final cancel =
        widget.cancelSave ?? (saveId) => cancelCredentialSave(saveId: saveId);
    cancel(_view.saveId);
    return null;
  }, leave: true);

  void _dismiss() => _act(() {
    final dismiss =
        widget.dismissSave ?? (saveId) => dismissCredentialSave(saveId: saveId);
    dismiss(_view.saveId);
    return null;
  }, leave: true);

  void _recheck() => _act(() {
    final retry =
        widget.retryReadback ??
        (session, saveId) =>
            retryCredentialSaveReadback(session: session, saveId: saveId);
    return retry(_view.session, _view.saveId);
  });

  void _confirm() {
    final input = _confirmInput();
    if (!_canSaveFor(input)) return;
    final confirm =
        widget.confirmSave ?? (value) => confirmCredentialSave(input: value);
    _act(() => confirm(input!), save: true);
  }

  void _switchMode(CredentialTargetMode mode) {
    if (_busy) return;
    final nextCreateNew = mode == CredentialTargetMode.createNew;
    if (nextCreateNew == _createNew) return;
    if (!nextCreateNew && _view.entries.isEmpty) return;
    setState(() {
      _createNew = nextCreateNew;
      if (!nextCreateNew && _entry == null) {
        _targetId = _defaultEntryId(_view);
      }
      _crossSite = false;
      _inlineError = null;
    });
  }

  void _selectExisting(String entryId) {
    if (_busy || (!_createNew && entryId == _targetId)) return;
    setState(() {
      _targetId = entryId;
      _createNew = false;
      _crossSite = false;
    });
  }

  void _escape() {
    if (_busy) return;
    switch (_view.phase) {
      case CredentialSavePhaseView_PendingConfirm():
        _cancel();
      case CredentialSavePhaseView_Completed() ||
          CredentialSavePhaseView_Failed():
        _dismiss();
      case CredentialSavePhaseView_Saving() ||
          CredentialSavePhaseView_ReadbackUncertain():
        break;
    }
  }

  String _pendingTitle(AppLocalizations l10n) => _createNew
      ? l10n.webCredentialSaveNewTitle
      : l10n.webCredentialUpdateTitle;

  (String, List<Widget>, List<Widget>) _layout(AppLocalizations l10n) {
    final pendingTitle = _pendingTitle(l10n);
    if (_busy && _saving) {
      return (pendingTitle, const [CredentialSavingStatus()], const []);
    }
    switch (_view.phase) {
      case CredentialSavePhaseView_PendingConfirm():
        return _pendingLayout(l10n);
      case CredentialSavePhaseView_Saving():
        return (pendingTitle, const [CredentialSavingStatus()], const []);
      case CredentialSavePhaseView_ReadbackUncertain():
        return _readbackUncertainLayout(l10n);
      case CredentialSavePhaseView_Completed(:final updated):
        return _completedLayout(l10n, updated);
      case CredentialSavePhaseView_Failed(:final error):
        return (
          l10n.webCredentialFailedTitle,
          [
            KNotice(
              key: const Key('credential-save-failed-notice'),
              tone: KNoticeTone.error,
              body: credentialSaveErrorText(error, l10n: l10n),
            ),
          ],
          [
            KButton(
              l10n.commonClose,
              key: const Key('credential-save-dismiss'),
              kind: KButtonKind.primary,
              capsule: true,
              autofocus: true,
              onPressed: _busy ? null : _dismiss,
            ),
          ],
        );
    }
  }

  (String, List<Widget>, List<Widget>) _pendingLayout(AppLocalizations l10n) {
    final canSave = _canSaveFor(_confirmInput());
    return (
      _pendingTitle(l10n),
      [
        CredentialSourceCard(view: _view),
        if (_view.crossSiteIframe)
          KNotice(
            key: const Key('credential-save-cross-site-notice'),
            tone: KNoticeTone.warning,
            body: l10n.webCredentialCrossSiteNotice(_view.originLabel),
          ),
        if (!_createNew)
          KNotice(
            key: const Key('credential-save-history-hint'),
            tone: KNoticeTone.info,
            body: l10n.webCredentialHistoryHint,
          ),
        if (_view.entries.isNotEmpty)
          CredentialModeToggle(
            createNew: _createNew,
            busy: _busy,
            onChanged: _switchMode,
          ),
        if (!_createNew && _view.entries.isNotEmpty)
          CredentialEntrySelector(
            entries: _view.entries,
            targetId: _targetId,
            busy: _busy,
            onSelectExisting: _selectExisting,
          )
        else
          CredentialNewLoginFields(
            busy: _busy,
            titleController: _title,
            usernameController: _username,
            urlController: _url,
            onFieldChanged: () => setState(() {}),
          ),
        if (_requiresCrossSiteConfirm)
          CredentialCrossSiteConfirm(
            crossSiteIframe: _view.crossSiteIframe,
            value: _crossSite,
            busy: _busy,
            onChanged: (v) => setState(() => _crossSite = v),
          ),
      ],
      [
        KButton(
          l10n.commonCancel,
          key: const Key('credential-save-cancel'),
          capsule: true,
          autofocus: true,
          onPressed: _busy ? null : _cancel,
        ),
        KButton(
          _createNew
              ? l10n.webCredentialConfirmSave
              : l10n.webCredentialConfirmUpdate,
          key: const Key('credential-save-confirm'),
          kind: KButtonKind.primary,
          capsule: true,
          onPressed: canSave ? _confirm : null,
        ),
      ],
    );
  }

  (String, List<Widget>, List<Widget>) _readbackUncertainLayout(
    AppLocalizations l10n,
  ) => (
    l10n.webCredentialReadbackTitle,
    [
      KNotice(
        key: const Key('credential-save-readback-notice'),
        tone: KNoticeTone.warning,
        body: credentialSaveErrorText(
          CredentialSaveErrorView.readbackUncertain,
          l10n: l10n,
        ),
      ),
    ],
    [
      KButton(
        l10n.commonClose,
        key: const Key('credential-save-dismiss'),
        capsule: true,
        onPressed: _busy ? null : _dismiss,
      ),
      KButton(
        l10n.webCredentialRetryReadback,
        key: const Key('credential-save-retry-readback'),
        kind: KButtonKind.primary,
        capsule: true,
        autofocus: true,
        busy: _busy,
        onPressed: _busy ? null : _recheck,
      ),
    ],
  );

  (String, List<Widget>, List<Widget>) _completedLayout(
    AppLocalizations l10n,
    bool updated,
  ) => (
    updated
        ? l10n.webCredentialCompletedUpdatedTitle
        : l10n.webCredentialCompletedSavedTitle,
    [
      CredentialStatusText(
        updated
            ? l10n.webCredentialCompletedUpdatedBody
            : l10n.webCredentialCompletedSavedBody,
      ),
    ],
    [
      KButton(
        l10n.commonClose,
        key: const Key('credential-save-dismiss'),
        kind: KButtonKind.primary,
        capsule: true,
        autofocus: true,
        onPressed: _busy ? null : _dismiss,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (title, body, actions) = _layout(l10n);
    final canDismiss =
        !_busy &&
        (_view.phase is CredentialSavePhaseView_PendingConfirm ||
            _view.phase is CredentialSavePhaseView_Completed ||
            _view.phase is CredentialSavePhaseView_Failed);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        if (_inlineError case final message?)
          KNotice(
            key: const Key('credential-save-inline-error'),
            tone: KNoticeTone.error,
            body: message,
          ),
        ...body,
      ],
    );
    final footer = actions.isEmpty
        ? null
        : Wrap(
            alignment: WrapAlignment.end,
            spacing: KSpace.sm,
            runSpacing: KSpace.sm,
            children: actions,
          );
    final Widget panel;
    if (widget.asPage) {
      final chrome = KWindowChrome.directionalPaddingOf(context);
      panel = Align(
        alignment: AlignmentDirectional.topCenter,
        child: ConstrainedBox(
          key: const Key('credential-save-panel'),
          constraints: const BoxConstraints(maxWidth: KLayout.editorMax),
          child: KScrollUnderBar(
            headerPadding: EdgeInsetsDirectional.fromSTEB(
              KSpace.compactSettingsInset + chrome.start,
              KWindowChrome.topBarSpacing(context, fallback: KSpace.sm),
              KSpace.compactSettingsInset + chrome.end,
              KSpace.sm,
            ),
            header: KPageHeader(
              compact: true,
              title: title,
              leading: KIconAction(
                key: const Key('autofill-cancel'),
                label: l10n.commonCancel,
                glyph: Glyph.close,
                style: KIconActionStyle.liquidToolbar,
                onPressed: canDismiss ? _escape : null,
              ),
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      KSpace.compactSettingsInset + chrome.start,
                      KSpace.sm,
                      KSpace.compactSettingsInset + chrome.end,
                      KSpace.lg,
                    ),
                    child: content,
                  ),
                ),
                if (footer != null)
                  Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      KSpace.compactSettingsInset + chrome.start,
                      KSpace.sm,
                      KSpace.compactSettingsInset + chrome.end,
                      KSpace.lg + chrome.bottom,
                    ),
                    child: footer,
                  ),
              ],
            ),
          ),
        ),
      );
    } else {
      final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
      panel = Center(
        child: KDialogShell(
          key: const Key('credential-save-panel'),
          title: title,
          compact: compact,
          showClose: !compact && canDismiss,
          maxWidth: KLayout.dialogMax,
          onClose: canDismiss ? _escape : null,
          footer: footer,
          child: content,
        ),
      );
    }
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _escape();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
        child: actions.isEmpty ? Focus(autofocus: true, child: panel) : panel,
      ),
    );
  }
}
