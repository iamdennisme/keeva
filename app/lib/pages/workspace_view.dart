import 'dart:async';

import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/workspace.dart' show ScopeKindView;
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'native_menu.dart';
import 'shared/entry_visuals.dart';
import 'shared/workspace_menu_port.dart';
import 'workspace_controller.dart';
import 'workspace_draft_editor.dart';
import 'workspace_reader_media.dart';
import 'workspace_structure.dart';
import 'workspace_text_layout.dart';
import 'workspace_view_overlays.dart';
import 'workspace_view_panes.dart';

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.host,
    required this.onLock,
    this.target,
    this.recent = const [],
    this.accessActions = const [],
    this.onSelectVault,
    this.onOpenVaultSource,
    this.onCreateVault,
    this.onSettings,
    this.onEditMenuChanged,
    this.listTopBanner,
  });

  final EffectHost host;
  final VoidCallback onLock;
  final VaultSummary? target;
  final List<VaultSummary> recent;
  final List<AccessAction> accessActions;
  final ValueChanged<String>? onSelectVault;
  final VoidCallback? onOpenVaultSource;
  final VoidCallback? onCreateVault;
  final VoidCallback? onSettings;
  final VoidCallback? onEditMenuChanged;
  final Widget? listTopBanner;

  @override
  State<Workspace> createState() => WorkspaceState();
}

class WorkspaceState extends State<Workspace> implements WorkspaceMenuPort {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _historyPanelKey = GlobalKey<WorkspaceHistoryPanelState>();
  final _structureKey = GlobalKey<WorkspaceStructureTaskState>();
  final _editorKey = GlobalKey<WorkspaceDraftEditorState>();
  final _lockConfirm = KConfirmationController();
  late final WorkspaceController _controller;
  bool _editMenuQueued = false;

  @override
  bool get suppressesCopyToast => _controller.generatorOpen;

  @override
  bool get hasUnsubmittedInput =>
      _editorKey.currentState?.hasUnsubmittedInput ?? false;

  @override
  bool get isMenuModal => _controller.isMenuModal(
    hasEditorModalPrompt: _editorKey.currentState?.hasModalPrompt == true,
  );

  @override
  bool get isMenuBusy =>
      _controller.undoBusy || (_editorKey.currentState?.isBusy ?? false);

  @override
  String? get activeSession => _controller.activeSession;

  @override
  String? get selectedEntryId => _controller.selected?.id;

  @override
  String? get activeGroupId => _controller.activeGroupId;

  @override
  bool get isInRecycle => _controller.inRecycle;

  @override
  void beginNewEntry() => unawaited(_controller.beginDraft());

  @override
  void editSelectedEntry() {
    if (_controller.selected?.id case final id?) {
      unawaited(_controller.beginDraft(entryId: id));
    }
  }

  @override
  void recycleSelectedEntry() => _controller.recycleSelectedEntry();

  @override
  Future<void> saveActiveDraft() =>
      _editorKey.currentState?.saveDraft() ?? Future.value();

  @override
  void findInEntries() => unawaited(_controller.find());

  @override
  void toggleSidebar() => _controller.toggleSidebar(
    width: MediaQuery.sizeOf(context).width,
    isDrawerOpen: _scaffold.currentState?.isDrawerOpen == true,
  );

  @override
  void runEditHistory({required bool redo}) => _runEditHistory(redo: redo);

  @override
  void dismissTransientPanels() => _controller.dismissTransientPanels();

  AppLocalizations? _l10n;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _l10n = context.l10n;
  }

  @override
  void initState() {
    super.initState();
    _controller = WorkspaceController(
      host: widget.host,
      onToast: _showToast,
      onActionToast: _showActionToast,
      onEditMenuChanged: widget.onEditMenuChanged,
      onCloseDrawer: () => _scaffold.currentState?.closeDrawer(),
      onOpenDrawer: () => _scaffold.currentState?.openDrawer(),
      onHistorySettingsChanged: () =>
          _historyPanelKey.currentState?.reloadAfterSettingsChange(),
      onConfirmLeaveDraft: () =>
          _editorKey.currentState?.confirmLeave() ?? Future.value(false),
      isDraftDirty: () => _editorKey.currentState?.hasDirtyOrUnaccepted == true,
      l10n: () => _l10n ?? lookupAppLocalizations(const Locale('zh')),
    )..initialize();
    _controller.addListener(_notifyEditMenuChanged);
    _notifyEditMenuChanged();
  }

  @override
  void didUpdateWidget(Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.onEditMenuChanged == null) !=
            (widget.onEditMenuChanged == null) ||
        oldWidget.target != widget.target) {
      _notifyEditMenuChanged();
    }
  }

  void _notifyEditMenuChanged() {
    if (!mounted || widget.onEditMenuChanged == null || _editMenuQueued) return;
    _editMenuQueued = true;
    scheduleMicrotask(() {
      _editMenuQueued = false;
      if (mounted) widget.onEditMenuChanged?.call();
    });
  }

  double _toastExtraBottomInset() {
    if (MediaQuery.sizeOf(context).width >= KBreakpoint.medium) return 0;
    final scope = _controller.scope;
    final showsFab =
        _controller.draft == null &&
        !_controller.showDetail &&
        _controller.canWrite &&
        !_controller.inRecycle &&
        scope.kind != ScopeKindView.totp &&
        scope.kind != ScopeKindView.passkey;
    return showsFab ? KSpace.fabClearance - KSpace.lg : 0;
  }

  void _showToast(String message, {bool isError = false, KToastTone? tone}) {
    if (!mounted) return;
    showToast(
      context,
      message,
      tone: tone ?? (isError ? KToastTone.error : KToastTone.success),
      extraBottomInset: _toastExtraBottomInset(),
    );
  }

  void _showActionToast(
    String message, {
    bool isError = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    KStatusToast.show(
      context,
      message,
      tone: isError ? KToastTone.error : KToastTone.success,
      extraBottomInset: _toastExtraBottomInset(),
      action: actionLabel != null && onAction != null
          ? (label: actionLabel, onPressed: onAction)
          : null,
    );
  }

  KeyEventResult _historyShortcut(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (NativeMenuHost.handlesShortcutsOf(context) ||
        event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.keyZ &&
            event.logicalKey != LogicalKeyboardKey.keyY) ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        !keyboard.isControlPressed ||
        (event.logicalKey == LogicalKeyboardKey.keyY &&
            keyboard.isShiftPressed) ||
        focusedEditField != null) {
      return KeyEventResult.ignored;
    }
    return _runEditHistory(
          redo:
              keyboard.isShiftPressed ||
              event.logicalKey == LogicalKeyboardKey.keyY,
        )
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  ({VoidCallback? undo, VoidCallback? redo})? get _activeDraftHistory =>
      _controller.hasPanel ? null : _editorKey.currentState?.historyActions;

  bool _runEditHistory({required bool redo}) {
    if (_controller.draft != null) {
      final history = _activeDraftHistory;
      (redo ? history?.redo : history?.undo)?.call();
      return true;
    }
    return _controller.runStructureHistory(redo: redo);
  }

  void _closeReaderMedia() {
    if (_historyPanelKey.currentState?.dismissDelete() == true) return;
    _controller.closeReaderMedia();
  }

  void _cancelDraft() => unawaited(_editorKey.currentState?.cancel());

  Future<void> _guardUnsavedAndRun(VoidCallback action) async {
    final editor = _editorKey.currentState;
    if (editor != null && editor.isBusy) return;
    if (editor != null && editor.hasDirtyOrUnaccepted) {
      final confirmed = await editor.confirmLeave();
      if (!confirmed || !mounted) return;
    }
    action();
  }

  Future<void> _requestManualLock() async {
    final editor = _editorKey.currentState;
    if (editor != null && editor.isBusy) return;
    if (editor == null || !editor.hasDirtyOrUnaccepted) {
      widget.onLock();
      return;
    }
    final l = context.l10n;
    final confirmed = await _lockConfirm.ask(
      context,
      title: l.workspaceLockConfirmTitle,
      detail: l.workspaceLockConfirmDetail,
      cancel: l.commonKeepEditing,
      action: l.workspaceLockConfirmAction,
      danger: true,
    );
    if (confirmed && mounted) widget.onLock();
  }

  @override
  void dispose() {
    _lockConfirm.dispose();
    _controller.removeListener(_notifyEditMenuChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final compact = width < KBreakpoint.medium;
      final single = width < KBreakpoint.expanded;
      final ui = KUi.of(context);
      final scaffold = buildWorkspaceScaffold(
        context: context,
        scaffoldKey: _scaffold,
        editorKey: _editorKey,
        controller: _controller,
        host: widget.host,
        target: widget.target,
        recent: widget.recent,
        accessActions: widget.accessActions,
        onSelectVault: widget.onSelectVault == null
            ? null
            : (id) => unawaited(
                _guardUnsavedAndRun(() => widget.onSelectVault!(id)),
              ),
        onOpenVaultSource: widget.onOpenVaultSource == null
            ? null
            : () => unawaited(_guardUnsavedAndRun(widget.onOpenVaultSource!)),
        onCreateVault: widget.onCreateVault == null
            ? null
            : () => unawaited(_guardUnsavedAndRun(widget.onCreateVault!)),
        onLock: () => unawaited(_requestManualLock()),
        onSettings: widget.onSettings,
        onEditMenuChanged: widget.onEditMenuChanged,
        listTopBanner: widget.listTopBanner,
        ui: ui,
        width: width,
        compact: compact,
        single: single,
      );
      final workspaceStack = ListenableBuilder(
        listenable: _controller.overlayListenable,
        child: scaffold,
        builder: (context, child) => buildWorkspaceOverlayStack(
          l10n: context.l10n,
          ui: ui,
          controller: _controller,
          host: widget.host,
          compact: compact,
          historyPanelKey: _historyPanelKey,
          structureKey: _structureKey,
          editorKey: _editorKey,
          onCloseReaderMedia: _closeReaderMedia,
          scaffoldChild: child!,
        ),
      );
      final bannerBody = ListenableBuilder(
        listenable: _controller.bannerListenable,
        child: workspaceStack,
        builder: (context, child) => buildWorkspaceBannerColumn(
          context: context,
          controller: _controller,
          workspaceStack: child!,
        ),
      );
      final focusableBody = Focus(
        autofocus: true,
        onKeyEvent: _historyShortcut,
        child: bannerBody,
      );
      return WorkspaceTextLayoutScope(
        cache: _controller.textLayoutCache,
        child: ListenableBuilder(
          listenable: _controller.overlayListenable,
          child: focusableBody,
          builder: (context, child) => buildWorkspaceShortcutsAndPopScope(
            controller: _controller,
            scaffoldKey: _scaffold,
            historyPanelKey: _historyPanelKey,
            structureKey: _structureKey,
            compact: compact,
            single: single,
            menuShortcutsHandled: NativeMenuHost.handlesShortcutsOf(context),
            onCloseReaderMedia: _closeReaderMedia,
            onCancelDraft: _cancelDraft,
            child: child!,
          ),
        ),
      );
    },
  );
}
