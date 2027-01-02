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
import 'draft_save_feedback.dart';
import 'shared/totp_preview_card.dart';
import 'web_totp_bind_presenter.dart';
import 'web_totp_bind_views.dart';

export 'web_totp_bind_presenter.dart' show WebTotpBindPresenter;

class WebTotpBindDialog extends StatefulWidget {
  const WebTotpBindDialog({
    super.key,
    required this.initial,
    required this.host,
    required this.onClose,
    this.readBind,
    this.now,
  });

  final WebTotpBindView initial;
  final EffectHost host;
  final VoidCallback onClose;
  final WebTotpBindView? Function()? readBind;
  final DateTime Function()? now;

  @override
  State<WebTotpBindDialog> createState() => _WebTotpBindDialogState();
}

class _WebTotpBindDialogState extends State<WebTotpBindDialog>
    with WidgetsBindingObserver {
  final _title = TextEditingController();
  final _username = TextEditingController();
  final _url = TextEditingController();
  late final TotpCountdownController _countdown;
  late WebTotpBindView _view;
  late final StreamSubscription<void> _updates;
  String? _targetId;
  String? _inlineError;
  bool _createNew = false;
  bool _overwrite = false;
  bool _crossSite = false;
  bool _busy = false;
  bool _saving = false;
  bool _closed = false;

  WebTotpBindEntryView? get _entry {
    for (final entry in _view.entries) {
      if (entry.entryId == _targetId) return entry;
    }
    return null;
  }

  bool get _pending => _view.phase is WebTotpBindPhaseView_PendingConfirm;

  WebTotpBindConfirmInput? _confirmInput() {
    if (_createNew) {
      return WebTotpBindConfirmInput(
        bindId: _view.bindId,
        target: WebTotpBindTargetInput.newLogin(
          title: _title.text.trim(),
          username: _username.text.trim(),
          url: _view.prefillUrl,
        ),
        overwriteConfirmed: false,
        crossSiteConfirmed: _crossSite,
      );
    }
    final entry = _entry;
    if (entry == null) return null;
    return WebTotpBindConfirmInput(
      bindId: _view.bindId,
      target: WebTotpBindTargetInput.existing(entryId: entry.entryId),
      overwriteConfirmed: _overwrite,
      crossSiteConfirmed: _crossSite,
    );
  }

  bool _canSaveFor(WebTotpBindConfirmInput? input) {
    if (_busy || !_pending || !_view.canSave || input == null) return false;
    return autofillCanSaveWebTotpBind(input: input);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _view = widget.initial;
    _title.text = _view.prefillTitle;
    _username.text = _view.prefillUsername;
    _url.text = _view.prefillUrl;
    _targetId = null;
    _createNew = _view.entries.isEmpty;
    _countdown = TotpCountdownController(now: widget.now, onExpired: _reload);
    if (_pending) {
      _countdown.update(_view.validUntilMs?.toInt(), notify: false);
    }
    _updates = widget.host.autofillChanges.listen((_) {
      if (!mounted || _closed || _busy) return;
      _reload();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updates.cancel();
    _countdown.dispose();
    _title.dispose();
    _username.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closed) return;
    if (state == AppLifecycleState.resumed) {
      _countdown.handleLifecycleState(state, refreshOnResume: false);
      if (!_busy) _reload();
    } else {
      _countdown.handleLifecycleState(state, refreshOnResume: false);
    }
  }

  void _leave() {
    if (_closed) return;
    _closed = true;
    _countdown.stop();
    widget.onClose();
  }

  void _reload() {
    if (_closed || !mounted) return;
    final next = (widget.readBind ?? WebTotpBindPresenter.defaultRead)();
    if (next == null || next.bindId != _view.bindId) {
      _leave();
      return;
    }
    setState(() => _view = next);
    if (_pending) {
      _countdown.update(_view.validUntilMs?.toInt(), notify: false);
    } else {
      _countdown.stop();
    }
  }

  void _showInlineError(String message) {
    if (mounted) setState(() => _inlineError = message);
  }

  Future<void> _act(
    FutureOr<WebTotpBindOutcomeView?> Function() action, {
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
    try {
      final outcome = await action();
      if (!mounted) return;
      if (outcome case WebTotpBindOutcomeView_Failed(:final issue)) {
        failed = true;
        _showInlineError(draftSaveIssueText(issue));
      }
    } on DraftSaveIssueView catch (issue) {
      failed = true;
      if (mounted) _showInlineError(draftSaveIssueText(issue));
    } on OpenErrorView {
      // Rust revoked this bind. The reload below closes the dialog.
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
    if (!mounted || _closed) return;
    if (leave) {
      if (!failed) _leave();
    } else {
      _reload();
    }
  }

  void _cancel() => _act(() {
    autofillCancelWebTotpBind(bindId: _view.bindId);
    return null;
  }, leave: true);

  void _dismiss() => _act(() {
    autofillDismissWebTotpBind(bindId: _view.bindId);
    return null;
  }, leave: true);

  void _recheck() => _act(
    () => workspaceRetryWebTotpReadback(
      session: _view.session,
      bindId: _view.bindId,
    ),
  );

  void _confirm() {
    final input = _confirmInput();
    if (!_canSaveFor(input)) return;
    _act(() => autofillConfirmWebTotpBind(input: input!), save: true);
  }

  void _selectExisting(String entryId) {
    if (_busy || (!_createNew && entryId == _targetId)) return;
    setState(() {
      _targetId = entryId;
      _createNew = false;
      _overwrite = false;
      _crossSite = false;
    });
  }

  void _selectNew() {
    if (_busy || _createNew) return;
    setState(() {
      _targetId = null;
      _createNew = true;
      _overwrite = false;
      _crossSite = false;
    });
  }

  void _escape() {
    if (_busy) return;
    switch (_view.phase) {
      case WebTotpBindPhaseView_PendingConfirm():
        _cancel();
      case WebTotpBindPhaseView_Completed() || WebTotpBindPhaseView_Failed():
        _dismiss();
      case WebTotpBindPhaseView_Saving() ||
          WebTotpBindPhaseView_ReadbackUncertain():
        break;
    }
  }

  (String, List<Widget>, List<Widget>) _layout(AppLocalizations l) {
    if (_busy && _saving) {
      return (l.webTotpBindTitle, const [WebTotpSavingStatus()], const []);
    }
    switch (_view.phase) {
      case WebTotpBindPhaseView_PendingConfirm():
        return _pendingLayout(l);
      case WebTotpBindPhaseView_Saving():
        return (l.webTotpBindTitle, const [WebTotpSavingStatus()], const []);
      case WebTotpBindPhaseView_ReadbackUncertain():
        return _readbackUncertainLayout(l);
      case WebTotpBindPhaseView_Completed(:final filled):
        return _completedLayout(l, filled);
      case WebTotpBindPhaseView_Failed(:final error):
        return (
          l.webTotpCannotBindTitle,
          [WebTotpNoteBox(text: webTotpErrorText(error, l10n: l), error: true)],
          [
            KButton(
              l.commonClose,
              key: const Key('workspace-web-totp-dismiss'),
              kind: KButtonKind.primary,
              capsule: true,
              autofocus: true,
              onPressed: _busy ? null : _dismiss,
            ),
          ],
        );
    }
  }

  (String, List<Widget>, List<Widget>) _pendingLayout(AppLocalizations l) {
    final canSave = _canSaveFor(_confirmInput());
    return (
      l.webTotpBindTitle,
      [
        WebTotpSourceCard(view: _view),
        if (_view.crossSiteIframe)
          KNotice(
            key: const Key('workspace-web-totp-cross-site-notice'),
            tone: KNoticeTone.warning,
            body: l.webTotpCrossSiteBanner(_view.frameOrigin),
          ),
        WebTotpCountdownPreview(view: _view, countdown: _countdown),
        WebTotpTargetSelector(
          entries: _view.entries,
          createNew: _createNew,
          busy: _busy,
          targetId: _targetId,
          onSelectExisting: _selectExisting,
          onSelectNew: _selectNew,
        ),
        WebTotpTargetDetails(
          view: _view,
          entry: _entry,
          createNew: _createNew,
          busy: _busy,
          overwrite: _overwrite,
          crossSite: _crossSite,
          titleController: _title,
          usernameController: _username,
          urlController: _url,
          onFieldChanged: () => setState(() {}),
          onOverwriteChanged: (v) => setState(() => _overwrite = v),
          onCrossSiteChanged: (v) => setState(() => _crossSite = v),
        ),
      ],
      [
        KButton(
          l.commonCancel,
          key: const Key('workspace-web-totp-cancel'),
          capsule: true,
          autofocus: true,
          onPressed: _busy ? null : _cancel,
        ),
        KButton(
          l.webTotpSaveAndFill,
          key: const Key('workspace-web-totp-save'),
          kind: KButtonKind.primary,
          capsule: true,
          onPressed: canSave ? _confirm : null,
        ),
      ],
    );
  }

  (String, List<Widget>, List<Widget>) _readbackUncertainLayout(
    AppLocalizations l,
  ) => (
    l.webTotpReadbackTitle,
    [
      KNotice(
        tone: KNoticeTone.warning,
        body: webTotpErrorText(WebTotpBindErrorView.readbackUncertain, l10n: l),
      ),
    ],
    [
      KButton(
        l.webTotpCheckLater,
        key: const Key('workspace-web-totp-dismiss'),
        capsule: true,
        onPressed: _busy ? null : _dismiss,
      ),
      KButton(
        l.credentialsCheckSaveResult,
        key: const Key('workspace-web-totp-retry-readback'),
        kind: KButtonKind.primary,
        capsule: true,
        autofocus: true,
        busy: _busy,
        onPressed: _busy ? null : _recheck,
      ),
    ],
  );

  (String, List<Widget>, List<Widget>) _completedLayout(
    AppLocalizations l,
    bool? filled,
  ) => (
    filled == true ? l.webTotpSavedAndFilled : l.webTotpSavedToVault,
    [
      Builder(
        builder: (context) {
          final c = KUi.of(context).colors;
          return Center(
            child: Container(
              key: const Key('workspace-web-totp-done-icon'),
              width: KControlShared.vaultBadgeLarge,
              height: KControlShared.vaultBadgeLarge,
              decoration: BoxDecoration(color: c.tealC, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: GlyphIcon(
                Glyph.check,
                size: KIconSize.md,
                color: c.onTealC,
              ),
            ),
          );
        },
      ),
      if (filled == false)
        WebTotpStatusText(l.webTotpNotAutoFilledHint)
      else if (filled == null)
        WebTotpStatusText(l.webTotpViewInDetailsHint),
    ],
    [
      KButton(
        l.commonDone,
        key: const Key('workspace-web-totp-finish'),
        kind: KButtonKind.primary,
        capsule: true,
        autofocus: true,
        onPressed: _busy ? null : _dismiss,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final (title, body, actions) = _layout(context.l10n);
    final canDismiss =
        !_busy &&
        (_view.phase is WebTotpBindPhaseView_PendingConfirm ||
            _view.phase is WebTotpBindPhaseView_Completed ||
            _view.phase is WebTotpBindPhaseView_Failed);
    final panel = Center(
      child: KDialogShell(
        key: const Key('workspace-web-totp-bind'),
        title: title,
        showClose: canDismiss && actions.isEmpty,
        onClose: canDismiss ? _escape : null,
        footer: actions.isEmpty
            ? null
            : Wrap(
                alignment: WrapAlignment.end,
                spacing: KSpace.sm,
                runSpacing: KSpace.sm,
                children: actions,
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.md,
          children: [
            if (_inlineError case final message?)
              KNotice(
                key: const Key('workspace-web-totp-inline-error'),
                tone: KNoticeTone.error,
                body: message,
              ),
            ...body,
          ],
        ),
      ),
    );
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _escape();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
        // Without actions nothing else holds focus. Keep Esc inside this dialog.
        child: actions.isEmpty ? Focus(autofocus: true, child: panel) : panel,
      ),
    );
  }
}
