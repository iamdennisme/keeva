import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/autofill.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';

String autoTypeErrorText(AutoTypeErrorView error, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    AutoTypeErrorView.permissionDenied => l.autotypeErrPermissionDenied,
    AutoTypeErrorView.focusChanged => l.autotypeErrFocusChanged,
    AutoTypeErrorView.hotkeyConflict => l.autotypeErrHotkeyConflict,
    AutoTypeErrorView.cancelled => l.autotypeErrCancelled,
    AutoTypeErrorView.unsupported => l.autotypeErrUnsupported,
    AutoTypeErrorView.failed => l.autotypeErrFailed,
  };
}

String autoTypeMatchLabel(
  AutoTypeMatchLevelView level, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (level) {
    AutoTypeMatchLevelView.association => l.autotypeMatchAssociation,
    AutoTypeMatchLevelView.title => l.autotypeMatchTitle,
    AutoTypeMatchLevelView.manual => l.autotypeMatchManual,
  };
}

KStatusTone _matchTone(AutoTypeMatchLevelView level) => switch (level) {
  AutoTypeMatchLevelView.association => KStatusTone.success,
  AutoTypeMatchLevelView.title => KStatusTone.accent,
  AutoTypeMatchLevelView.manual => KStatusTone.neutral,
};

class AutoTypePresenter {
  AutoTypePresenter({
    required this._host,
    required this._contextGetter,
    required this._canPresent,
    AutoTypeView? Function({String? search})? readView,
    Future<void> Function({
      required String sessionId,
      required String entryId,
      required bool rememberWindow,
    })?
    confirm,
    void Function({required String sessionId})? cancel,
    void Function({required String sessionId})? dismiss,
  }) : _readView = readView ?? autotypeView,
       _confirm = confirm ?? autotypeConfirm,
       _cancel = cancel ?? autotypeCancel,
       _dismiss = dismiss ?? autotypeDismiss;

  final EffectHost _host;
  final BuildContext? Function() _contextGetter;
  final bool Function() _canPresent;
  final AutoTypeView? Function({String? search}) _readView;
  final Future<void> Function({
    required String sessionId,
    required String entryId,
    required bool rememberWindow,
  })
  _confirm;
  final void Function({required String sessionId}) _cancel;
  final void Function({required String sessionId}) _dismiss;

  AutoTypeView? _pending;
  PopupRoute<void>? _route;
  String? _displayedId;
  bool _queued = false;
  bool _disposed = false;

  void refresh(AutoTypeView? pending) {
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
      if (view == null ||
          view.sessionId != _displayedId ||
          view.phase is AutoTypePhaseView_Completed) {
        removeRouteSafely(route);
      }
      return;
    }
    if (view == null ||
        view.phase is AutoTypePhaseView_Completed ||
        !_canPresent()) {
      return;
    }
    final context = _contextGetter();
    if (context == null || !context.mounted) return;
    final dialog = _buildDialogRoute(context, view);
    final id = view.sessionId;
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
        final next = _readView();
        if (next?.sessionId != id) {
          refresh(next);
        } else {
          _pending = next;
        }
      }
    }
  }

  KModalRoute<void> _buildDialogRoute(
    BuildContext context,
    AutoTypeView view,
  ) => KModalRoute<void>(
    context: context,
    barrierDismissible: false,
    sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
    builder: (routeContext) => AutoTypeDialog(
      initial: view,
      host: _host,
      readView: _readView,
      confirm: _confirm,
      cancel: _cancel,
      dismiss: _dismiss,
      onClose: () {
        if (routeContext.mounted) Navigator.of(routeContext).pop();
      },
      onCompleted: () {
        final parent = _contextGetter();
        if (parent != null && parent.mounted) {
          KStatusToast.show(
            parent,
            parent.l10n.autotypeCompletedToast,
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

class AutoTypeDialog extends StatefulWidget {
  const AutoTypeDialog({
    super.key,
    required this.initial,
    required this.host,
    required this.onClose,
    this.onCompleted,
    this.readView,
    this.confirm,
    this.cancel,
    this.dismiss,
    this.openAccessibilitySettings,
  });

  final AutoTypeView initial;
  final EffectHost host;
  final VoidCallback onClose;
  final VoidCallback? onCompleted;
  final AutoTypeView? Function({String? search})? readView;
  final Future<void> Function({
    required String sessionId,
    required String entryId,
    required bool rememberWindow,
  })?
  confirm;
  final void Function({required String sessionId})? cancel;
  final void Function({required String sessionId})? dismiss;
  final Future<bool> Function()? openAccessibilitySettings;

  @override
  State<AutoTypeDialog> createState() => _AutoTypeDialogState();
}

class _AutoTypeDialogState extends State<AutoTypeDialog> {
  final _searchController = TextEditingController();
  late AutoTypeView _view;
  late final StreamSubscription<void> _updates;
  String? _selectedEntryId;
  bool _rememberWindow = false;
  AutoTypeErrorView? _inlineError;
  bool _busy = false;
  bool _closed = false;
  bool _completedNotified = false;

  AutoTypeView? _readCurrent() {
    final reader = widget.readView ?? autotypeView;
    final query = _searchController.text.trim();
    return reader(search: query.isEmpty ? null : query);
  }

  String? _resolveSelection(
    List<AutoTypeCandidateView> candidates,
    String? current,
  ) {
    if (candidates.isEmpty) return null;
    if (current != null) {
      for (final item in candidates) {
        if (item.entryId == current) return current;
      }
    }
    return candidates.first.entryId;
  }

  @override
  void initState() {
    super.initState();
    _view = widget.initial;
    _selectedEntryId = _resolveSelection(_view.candidates, null);
    _updates = widget.host.autofillChanges.listen((_) {
      if (!mounted || _closed || _busy) return;
      _reload();
    });
    if (_view.phase is AutoTypePhaseView_Completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_closed) {
          _notifyCompleted();
          _leave();
        }
      });
    }
  }

  @override
  void dispose() {
    _updates.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _notifyCompleted() {
    if (_completedNotified || _closed) return;
    _completedNotified = true;
    widget.onCompleted?.call();
  }

  void _leave() {
    if (_closed) return;
    _closed = true;
    widget.onClose();
  }

  void _reload() {
    if (_closed || !mounted) return;
    final next = _readCurrent();
    if (next == null || next.sessionId != _view.sessionId) {
      _leave();
      return;
    }
    if (next.phase is AutoTypePhaseView_Completed) {
      _notifyCompleted();
      _leave();
      return;
    }
    setState(() {
      _view = next;
      _selectedEntryId = _resolveSelection(next.candidates, _selectedEntryId);
    });
  }

  void _onSearchChanged(String _) {
    if (_closed || !mounted) return;
    final next = _readCurrent();
    if (next == null || next.sessionId != _view.sessionId) {
      _leave();
      return;
    }
    setState(() {
      _view = next;
      _selectedEntryId = _resolveSelection(next.candidates, _selectedEntryId);
      _inlineError = null;
    });
  }

  AutoTypeCandidateView? _selectedCandidate() {
    final id = _selectedEntryId;
    if (id == null) return null;
    for (final item in _view.candidates) {
      if (item.entryId == id) return item;
    }
    return null;
  }

  bool _canRememberSelected() {
    final pattern = _view.rememberPattern?.trim() ?? '';
    if (pattern.isEmpty) return false;
    final selected = _selectedCandidate();
    return selected != null &&
        selected.matchLevel != AutoTypeMatchLevelView.association;
  }

  Future<void> _confirm() async {
    final entryId = _selectedEntryId;
    if (_busy ||
        _closed ||
        !_view.canPerform ||
        entryId == null ||
        _view.phase is! AutoTypePhaseView_PendingConfirm) {
      return;
    }
    final rememberWindow = _canRememberSelected() && _rememberWindow;
    setState(() {
      _busy = true;
      _inlineError = null;
    });
    var failed = false;
    try {
      final action = widget.confirm ?? autotypeConfirm;
      await action(
        sessionId: _view.sessionId,
        entryId: entryId,
        rememberWindow: rememberWindow,
      );
    } on AutoTypeErrorView catch (error) {
      failed = true;
      if (mounted) {
        setState(() => _inlineError = error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || _closed || failed) return;
    final next = _readCurrent();
    if (next == null ||
        next.sessionId != _view.sessionId ||
        next.phase is AutoTypePhaseView_Completed) {
      _notifyCompleted();
      _leave();
      return;
    }
    setState(() {
      _view = next;
      _selectedEntryId = _resolveSelection(next.candidates, _selectedEntryId);
    });
  }

  void _cancel() {
    if (_busy || _closed) return;
    final action = widget.cancel ?? autotypeCancel;
    action(sessionId: _view.sessionId);
    _leave();
  }

  void _dismiss() {
    if (_busy || _closed) return;
    final action = widget.dismiss ?? autotypeDismiss;
    action(sessionId: _view.sessionId);
    _leave();
  }

  void _escape() {
    if (_busy) return;
    switch (_view.phase) {
      case AutoTypePhaseView_PendingConfirm():
        _cancel();
      case AutoTypePhaseView_Failed() || AutoTypePhaseView_Completed():
        _dismiss();
      case AutoTypePhaseView_Performing():
        break;
    }
  }

  Widget _buildTargetCard(AppLocalizations l10n, KUi ui) {
    final app = _view.targetApp.trim();
    final title = _view.targetTitle.trim();
    return Container(
      key: const Key('autotype-target-card'),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: kCornerDecoration(
        color: ui.colors.container,
        borderRadius: BorderRadius.circular(KRadius.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.xs,
        children: [
          Text(
            l10n.autotypeTargetLabel,
            style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
          ),
          if (app.isNotEmpty)
            Text(
              app,
              key: const Key('autotype-target-app'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui
                  .style(ui.type.body, color: ui.colors.onSurface)
                  .copyWith(fontWeight: KTypeTokens.medium),
            ),
          if (title.isNotEmpty)
            Text(
              title,
              key: const Key('autotype-target-title'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ui.style(
                app.isEmpty ? ui.type.body : ui.type.caption,
                color: app.isEmpty
                    ? ui.colors.onSurface
                    : ui.colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchField(AppLocalizations l10n, KUi ui) => KInputSurface(
    key: const Key('autotype-search'),
    controller: _searchController,
    autofocus: true,
    enabled: !_busy,
    hint: l10n.autotypeSearchHint,
    semanticLabel: l10n.autotypeSearchHint,
    leading: GlyphIcon(
      Glyph.search,
      size: KIconSize.sm,
      color: ui.colors.onSurfaceVariant,
    ),
    trailing: ValueListenableBuilder<TextEditingValue>(
      valueListenable: _searchController,
      builder: (context, value, _) => value.text.isEmpty
          ? const SizedBox.shrink()
          : KIconAction(
              key: const Key('autotype-clear-search'),
              label: l10n.autotypeClearSearch,
              glyph: Glyph.close,
              style: KIconActionStyle.compact,
              onPressed: _busy
                  ? null
                  : () {
                      _searchController.clear();
                      _onSearchChanged('');
                    },
            ),
    ),
    onChanged: _onSearchChanged,
    onSubmitted: (_) => unawaited(_confirm()),
  );

  Future<void> _openAccessibilitySettings() async {
    final l10n = context.l10n;
    final opener =
        widget.openAccessibilitySettings ?? autotypeOpenAccessibilitySettings;
    final opened = await opener();
    if (!opened && mounted) {
      KStatusToast.show(
        context,
        l10n.autotypeOpenAccessibilityHint,
        tone: KToastTone.error,
      );
    }
  }

  List<Widget> _errorActions(AutoTypeErrorView error, AppLocalizations l10n) {
    final isMac = Theme.of(context).platform == TargetPlatform.macOS;
    if (!isMac || error != AutoTypeErrorView.permissionDenied) {
      return const [];
    }
    return [
      KButton(
        l10n.autotypeOpenAccessibilityAction,
        key: const Key('autotype-error-open-accessibility'),
        kind: KButtonKind.tonal,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _busy ? null : () => unawaited(_openAccessibilitySettings()),
      ),
    ];
  }

  Widget _buildBody(AppLocalizations l10n, KUi ui) {
    final phase = _view.phase;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        _buildTargetCard(l10n, ui),
        if (_inlineError case final error?)
          KNotice(
            key: const Key('autotype-inline-error'),
            tone: KNoticeTone.error,
            body: autoTypeErrorText(error, l10n: l10n),
            actions: _errorActions(error, l10n),
          ),
        switch (phase) {
          AutoTypePhaseView_Performing() => Semantics(
            liveRegion: true,
            child: Row(
              spacing: KSpace.sm,
              children: [
                const KSpinner(key: Key('autotype-performing-spinner')),
                Expanded(
                  child: Text(
                    l10n.autotypePerforming,
                    style: ui.style(ui.type.body),
                  ),
                ),
              ],
            ),
          ),
          AutoTypePhaseView_Failed(:final error) => KNotice(
            key: const Key('autotype-error-notice'),
            tone: KNoticeTone.error,
            body: autoTypeErrorText(error, l10n: l10n),
            actions: _errorActions(error, l10n),
          ),
          AutoTypePhaseView_PendingConfirm() ||
          AutoTypePhaseView_Completed() => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.sm,
            children: [
              _buildSearchField(l10n, ui),
              if (_view.candidates.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: KSpace.md),
                  child: Text(
                    l10n.autotypeEmptyCandidates,
                    key: const Key('autotype-empty'),
                    textAlign: TextAlign.center,
                    style: ui.style(
                      ui.type.caption,
                      color: ui.colors.onSurfaceVariant,
                    ),
                  ),
                )
              else ...[
                for (final candidate in _view.candidates)
                  _AutoTypeCandidateRow(
                    key: ValueKey('autotype-candidate-${candidate.entryId}'),
                    candidate: candidate,
                    selected: _selectedEntryId == candidate.entryId,
                    enabled: !_busy,
                    onSelect: () =>
                        setState(() => _selectedEntryId = candidate.entryId),
                  ),
                if (_canRememberSelected())
                  KSwitchRow(
                    key: const Key('autotype-remember-window'),
                    fill: ui.colors.container,
                    compact: true,
                    title: l10n.autotypeRememberWindowTitle,
                    subtitle: l10n.autotypeRememberWindowSubtitle(
                      _view.rememberPattern!.trim(),
                    ),
                    value: _rememberWindow,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _rememberWindow = value),
                  ),
              ],
            ],
          ),
        },
      ],
    );
  }

  List<Widget> _buildActions(AppLocalizations l10n) => switch (_view.phase) {
    AutoTypePhaseView_Performing() => const [],
    AutoTypePhaseView_Failed() || AutoTypePhaseView_Completed() => [
      KButton(
        l10n.commonClose,
        key: const Key('autotype-dismiss'),
        kind: KButtonKind.primary,
        capsule: true,
        autofocus: true,
        onPressed: _busy ? null : _dismiss,
      ),
    ],
    AutoTypePhaseView_PendingConfirm() => [
      KButton(
        l10n.commonCancel,
        key: const Key('autotype-cancel'),
        capsule: true,
        onPressed: _busy ? null : _cancel,
      ),
      KButton(
        l10n.autotypeConfirmAction,
        key: const Key('autotype-confirm'),
        kind: KButtonKind.primary,
        capsule: true,
        busy: _busy,
        onPressed: !_busy && _view.canPerform && _selectedEntryId != null
            ? () => unawaited(_confirm())
            : null,
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final canDismiss =
        !_busy &&
        (_view.phase is AutoTypePhaseView_PendingConfirm ||
            _view.phase is AutoTypePhaseView_Failed ||
            _view.phase is AutoTypePhaseView_Completed);
    final actions = _buildActions(l10n);
    final footer = actions.isEmpty
        ? null
        : Wrap(
            alignment: WrapAlignment.end,
            spacing: KSpace.sm,
            runSpacing: KSpace.sm,
            children: actions,
          );
    final panel = Center(
      child: KDialogShell(
        key: const Key('autotype-dialog'),
        title: l10n.autotypeDialogTitle,
        compact: compact,
        showClose: !compact && canDismiss,
        maxWidth: KLayout.dialogMax,
        onClose: canDismiss ? _escape : null,
        footer: footer,
        child: _buildBody(l10n, ui),
      ),
    );
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _escape();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
        child: panel,
      ),
    );
  }
}

class _AutoTypeCandidateRow extends StatefulWidget {
  const _AutoTypeCandidateRow({
    super.key,
    required this.candidate,
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final AutoTypeCandidateView candidate;
  final bool selected;
  final bool enabled;
  final VoidCallback onSelect;

  @override
  State<_AutoTypeCandidateRow> createState() => _AutoTypeCandidateRowState();
}

class _AutoTypeCandidateRowState extends State<_AutoTypeCandidateRow> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final item = widget.candidate;
    final title = item.title.trim().isEmpty
        ? l10n.commonUnnamedEntry
        : item.title.trim();
    final username = item.username.trim();
    final pattern = item.matchedPattern?.trim();
    final fill = widget.selected ? c.primaryContainer : c.surface;
    final ink = widget.selected ? c.onPrimaryContainer : c.onSurface;
    final subInk = widget.selected ? c.onPrimaryContainer : c.onSurfaceVariant;
    final side = widget.selected
        ? BorderSide(color: c.primary, width: KStroke.border)
        : BorderSide(color: c.outline, width: KStroke.border);
    final showRing =
        KFocusVisibility.keyboardOf(context) && _focused && widget.enabled;

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: widget.enabled,
      child: FocusableActionDetector(
        enabled: widget.enabled,
        mouseCursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (widget.enabled) widget.onSelect();
              return null;
            },
          ),
        },
        child: MouseRegion(
          onEnter: (_) {
            if (widget.enabled && !_hovered) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: widget.enabled
                ? (_) => setState(() => _pressed = true)
                : null,
            onTapUp: widget.enabled
                ? (_) => setState(() => _pressed = false)
                : null,
            onTapCancel: widget.enabled
                ? () => setState(() => _pressed = false)
                : null,
            onTap: widget.enabled ? widget.onSelect : null,
            child: KActionSurface(
              fill: fill,
              foreground: ink,
              hovered: widget.enabled && _hovered,
              pressed: widget.enabled && _pressed,
              focusRing: showRing,
              cornerRadius: KRadius.control,
              side: side,
              child: Padding(
                padding: const EdgeInsets.all(KSpace.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: KSpace.xs,
                  children: [
                    Row(
                      spacing: KSpace.sm,
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui
                                .style(ui.type.rowTitle, color: ink)
                                .copyWith(fontWeight: KTypeTokens.medium),
                          ),
                        ),
                        KStatusChip(
                          label: autoTypeMatchLabel(
                            item.matchLevel,
                            l10n: l10n,
                          ),
                          tone: _matchTone(item.matchLevel),
                          pill: true,
                        ),
                      ],
                    ),
                    if (username.isNotEmpty)
                      Text(
                        username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(ui.type.caption, color: subInk),
                      ),
                    if (pattern != null && pattern.isNotEmpty)
                      Text(
                        l10n.autotypePatternLabel(pattern),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(ui.type.caption, color: subInk),
                      ),
                    Text(
                      l10n.autotypeSequenceLabel(item.sequencePreview),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ui
                          .monospace(ui.type.caption)
                          .copyWith(color: subInk),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
