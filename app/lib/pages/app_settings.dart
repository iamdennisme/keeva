import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../platform/android_fill_bridge.dart';
import '../platform/platform_channel.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'app_settings_close_guard.dart';
import 'app_settings_coordinator.dart';
import 'app_settings_detail_pane.dart';
import 'app_settings_navigation.dart';
import 'app_settings_sections.dart';
import 'remote_settings.dart';
import 'shared/entry_visuals.dart';
import 'workspace_library_settings.dart';

class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({
    super.key,
    required this.host,
    this.initialArgument,
    this.platform = const PlatformChannel(),
    this.androidFillBridge = const AndroidFillBridge(),
  });

  final EffectHost host;
  final String? initialArgument;
  final PlatformChannel platform;
  final AndroidFillBridge androidFillBridge;

  @override
  State<AppSettingsPage> createState() => AppSettingsPageState();
}

class AppSettingsPageState extends State<AppSettingsPage> {
  late final AppSettingsCoordinator _coordinator;
  late final AppLifecycleListener _lifecycle;
  final _leaveGuard = SettingsRouteLeaveGuard();
  bool _libraryBusy = false,
      _applicationBusy = false,
      _controlsBusy = false,
      _compactDetail = false,
      _pointerLeaveSuppressed = false;
  Timer? _controlsBusyTimer;
  LibrarySettingsSection? _librarySection;
  GlobalKey<LibrarySettingsDetailState> _libraryKey = GlobalKey();
  SettingsCategory _selected = SettingsCategory.appearance;
  bool? _wasCompact, _scheduledCompact;
  ModalRoute<dynamic>? _route;
  final _focus = SettingsFocusNodes();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void initState() {
    super.initState();
    _coordinator = AppSettingsCoordinator(
      host: widget.host,
      onSessionChanged: _onSessionChanged,
      onQuickUnlockNotice: _toast,
    )..addListener(_onCoordinatorChanged);
    _lifecycle = AppLifecycleListener(
      onResume: _coordinator.refresh,
      onShow: _coordinator.refresh,
    );
    final initialCategory = _categoryForArgument(widget.initialArgument);
    if (initialCategory != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openVaultCategory(initialCategory);
      });
    }
  }

  SettingsCategory? _categoryForArgument(String? argument) =>
      switch (argument) {
        'vault-general' => SettingsCategory.general,
        'vault-transfer' => SettingsCategory.transfer,
        _ => null,
      };

  void openArgument(String? argument) {
    if (!mounted) return;
    final category = _categoryForArgument(argument);
    if (category != null) {
      _openVaultCategory(category);
    }
  }

  void _onCoordinatorChanged() {
    if (!mounted) return;
    _syncControlsBusy();
    setState(() {});
  }

  void _onSessionChanged() {
    _selected = SettingsCategory.appearance;
    _librarySection = null;
    _libraryKey = GlobalKey();
    _libraryBusy = false;
    _pointerLeaveSuppressed = false;
    if ((_wasCompact ?? _scheduledCompact) != true || _compactDetail) {
      _focusAfterLayout(_focus.detailHeading);
    }
  }

  @override
  void dispose() {
    _controlsBusyTimer?.cancel();
    _controlsBusyTimer = null;
    _coordinator
      ..removeListener(_onCoordinatorChanged)
      ..dispose();
    _lifecycle.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toast(String text, {KToastTone tone = KToastTone.error}) {
    if (mounted) showToast(context, text, tone: tone);
  }

  void _preferenceFailed() => _toast('无法保存此设置，已恢复原值，请稍后重试');

  void _applicationBusyChanged(bool value) {
    if (!mounted) return;
    _applicationBusy = value;
    _syncControlsBusy();
    setState(() {});
  }

  void _syncControlsBusy() {
    if (!_busyForControls) {
      _controlsBusyTimer?.cancel();
      _controlsBusyTimer = null;
      _controlsBusy = false;
      return;
    }
    if (_controlsBusy || _controlsBusyTimer != null) return;
    _controlsBusyTimer = Timer(KDurations.feedback, () {
      _controlsBusyTimer = null;
      if (mounted && _busyForControls && !_controlsBusy) {
        setState(() => _controlsBusy = true);
      }
    });
  }

  bool get _settingsBusy =>
      _coordinator.isBusy || _libraryBusy || _applicationBusy;

  bool get _busyForControls =>
      _coordinator.isUpdatingQuickUnlock || _libraryBusy || _applicationBusy;

  bool get _modal {
    if (_route?.isCurrent != true) return true;
    final focus = FocusManager.instance.primaryFocus?.context;
    return focus != null &&
        focus.mounted &&
        MenuController.maybeOf(focus)?.isOpen == true;
  }

  bool get _composing =>
      hasUnsubmittedInput &&
      focusedEditField?.controller.value.composing.isCollapsed == false;

  bool get isBusy => mounted && _settingsBusy;

  bool get isModal => mounted && _modal;

  bool get canRequestClose =>
      mounted && !_settingsBusy && !_modal && !_composing;

  bool get hasUnsubmittedInput =>
      _libraryKey.currentState?.hasUnsubmittedInput ?? false;

  void _openVaultCategory(SettingsCategory category) {
    if (!canRequestClose) return;
    _coordinator.refresh();
    if (_coordinator.snapshot.library != null) {
      _openCategory(category);
    } else {
      _toast('请先打开并解锁密码库');
    }
  }

  void _setLibraryBlurSuppressed(bool suppressed) =>
      _libraryKey.currentState?.setBlurCommitSuppressed(suppressed);

  void _prepareLeaveRoute() {
    if (_pointerLeaveSuppressed) return;
    _pointerLeaveSuppressed = true;
    _setLibraryBlurSuppressed(true);
  }

  void _cancelLeavePointer() {
    scheduleMicrotask(() {
      if (!_pointerLeaveSuppressed) return;
      _pointerLeaveSuppressed = false;
      if (mounted) _setLibraryBlurSuppressed(false);
    });
  }

  Future<bool> runCloseRequest(Future<bool> Function() request) async {
    _setLibraryBlurSuppressed(true);
    var approved = false;
    try {
      approved = await request();
      return approved;
    } finally {
      if (mounted && !approved) _setLibraryBlurSuppressed(false);
    }
  }

  Future<void> leaveRoute() => _leaveRoute();

  Future<void> _leaveRoute() async {
    if (_leaveGuard.isLeaving) return;
    final nav = Navigator.of(context);
    await _leaveGuard.leave(
      routeCanPop: nav.canPop(),
      canRequestClose: () => canRequestClose,
      requestClose: () => runCloseRequest(() async {
        var approved = true;
        if (hasUnsubmittedInput) {
          final confirmed = await nav.push(
            confirmationRoute<bool>(
              context,
              cancelled: false,
              builder: (choose) => KConfirmation(
                key: const Key('settings-leave-confirmation'),
                title: '放弃修改并关闭？',
                detail: '当前无法保存，未保存的修改将丢失',
                cancel: '继续编辑',
                onCancel: () => choose(false),
                action: '放弃并关闭',
                onAction: () => choose(true),
                danger: true,
              ),
            ),
          );
          approved = confirmed == true;
        }
        if (approved && mounted && nav.canPop()) nav.pop();
        return approved;
      }),
    );
  }

  void _focusAfterLayout(FocusNode target) =>
      _focus.focusAfterLayout(target, isMounted: () => mounted);

  Future<void> _openDropboxAppKey() async {
    if (_settingsBusy) return;
    await showDropboxAppKeyDialog(context, host: widget.host);
    if (mounted) _coordinator.refresh();
  }

  void _openCategory(SettingsCategory category) {
    if (_settingsBusy ||
        _libraryKey.currentState?.finishFieldEditing() == false) {
      return;
    }
    final compact = (_wasCompact ?? _scheduledCompact) == true;
    final next = resolveSettingsCategoryOpen(
      category: category,
      currentSection: _librarySection,
    );
    setState(() {
      _selected = next.selected;
      _librarySection = next.librarySection;
      _compactDetail = next.compactDetail;
    });
    if (compact && _compactDetail) _focusAfterLayout(_focus.detailHeading);
  }

  void _returnToCategories() {
    if (_settingsBusy ||
        _libraryKey.currentState?.finishFieldEditing() == false) {
      return;
    }
    setState(() => _compactDetail = false);
    _focusAfterLayout(_focus.navFocus[_selected]!);
  }

  void _syncLayout(bool compact) {
    if (compact == _wasCompact) return;
    final next = syncSettingsLayout(
      compact: compact,
      wasCompact: _wasCompact,
      compactDetail: _compactDetail,
      navHasFocus: _focus.navScope.hasFocus,
      backHasFocus: _focus.backFocus.hasFocus,
    );
    if (next.focusNav) _focusAfterLayout(_focus.navFocus[_selected]!);
    if (next.focusDetailHeading) _focusAfterLayout(_focus.detailHeading);
    final changed = next.compactDetail != _compactDetail;
    _wasCompact = compact;
    if (changed) {
      setState(() {
        _compactDetail = next.compactDetail;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final snapshot = _coordinator.snapshot;
    return KWindowChrome.systemOverlay(
      brightness: Theme.of(context).brightness,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: ui.colors.surface,
        body: KAmbientCanvas.settings(
          child: LayoutBuilder(
            builder: (context, box) =>
                _buildResponsive(context, ui, box, snapshot),
          ),
        ),
      ),
    );
  }

  Widget _buildResponsive(
    BuildContext context,
    KUi ui,
    BoxConstraints box,
    AppSettingsSnapshot snapshot,
  ) {
    final phone =
        ui.touch &&
        MediaQuery.sizeOf(context).shortestSide < KBreakpoint.medium;
    final compact = phone || box.maxWidth < KBreakpoint.medium;
    if (_scheduledCompact != compact) {
      _scheduledCompact = compact;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scheduledCompact == compact) _syncLayout(compact);
      });
    }
    final detailOnly = compact && _compactDetail;
    final routeCanPop = Navigator.canPop(context);
    return PopScope<Object?>(
      canPop: SettingsRouteLeaveGuard.canPopRoute(
        detailOnly: detailOnly,
        busy: _settingsBusy,
        routeCanPop: routeCanPop,
      ),
      onPopInvokedWithResult: (popped, _) {
        if (!popped) {
          detailOnly ? _returnToCategories() : unawaited(_leaveRoute());
        }
      },
      child: CallbackShortcuts(
        bindings: {
          if (!_settingsBusy && (detailOnly || routeCanPop))
            const SingleActivator(LogicalKeyboardKey.escape): detailOnly
                ? _returnToCategories
                : _leaveRoute,
          if (!_settingsBusy &&
              routeCanPop &&
              !ui.touch &&
              !hasSystemMenuBar(Theme.of(context).platform))
            const SingleActivator(LogicalKeyboardKey.keyW, control: true):
                _leaveRoute,
        },
        child: _buildPanes(
          context,
          compact: compact,
          detailOnly: detailOnly,
          showDetail: !compact || detailOnly,
          routeCanPop: routeCanPop,
          navWidth: compact ? box.maxWidth : KLayout.settingsSidebar,
          snapshot: snapshot,
        ),
      ),
    );
  }

  Widget _buildPanes(
    BuildContext context, {
    required bool compact,
    required bool detailOnly,
    required bool showDetail,
    required bool routeCanPop,
    required double navWidth,
    required AppSettingsSnapshot snapshot,
  }) {
    final contentPadding = settingsDetailContentPadding(context, compact);
    return Stack(
      fit: StackFit.expand,
      children: [
        settingsOverlayPane(
          start: 0,
          width: navWidth,
          visible: !detailOnly,
          child: FocusScope(
            node: _focus.navScope,
            autofocus: routeCanPop,
            child: SettingsNavigationPane(
              compact: compact,
              selected: _selected,
              busy: _controlsBusy,
              canLeaveRoute: routeCanPop,
              projection: snapshot.projection,
              diagnostics: snapshot.diagnostics,
              accessTarget: snapshot.access.target,
              library: snapshot.library,
              writable: snapshot.writable,
              navFocus: _focus.navFocus,
              onSelectCategory: _openCategory,
              onLeaveRoute: () => unawaited(_leaveRoute()),
              onPrepareLeaveRoute: _prepareLeaveRoute,
              onCancelLeavePointer: _cancelLeavePointer,
            ),
          ),
        ),
        settingsOverlayPane(
          start: compact ? 0 : navWidth,
          end: 0,
          visible: showDetail,
          child: SettingsDetailPane(
            compact: compact,
            showBack: detailOnly,
            canLeaveRoute: routeCanPop,
            busy: _controlsBusy,
            selected: _selected,
            titleFocusNode: _focus.detailHeading,
            backFocusNode: _focus.backFocus,
            onBack: _returnToCategories,
            onLeaveRoute: () => unawaited(_leaveRoute()),
            onPrepareLeaveRoute: _prepareLeaveRoute,
            onCancelLeavePointer: _cancelLeavePointer,
            contentPadding: contentPadding,
            applicationChild: _selected.section == null
                ? buildApplicationSettingsSection(
                    category: _selected,
                    compact: compact,
                    snapshot: snapshot,
                    coordinator: _coordinator,
                    host: widget.host,
                    androidBridge: widget.androidFillBridge,
                    busy: _controlsBusy,
                    onPreferenceFailure: _preferenceFailed,
                    onOpenDropboxAppKey: () => unawaited(_openDropboxAppKey()),
                    onApplicationBusyChanged: _applicationBusyChanged,
                  )
                : null,
            libraryChild: buildLibrarySettingsPane(
              libraryKey: _libraryKey,
              section: _librarySection,
              selected: _selected,
              compact: compact,
              showBack: detailOnly,
              contentPadding: contentPadding,
              snapshot: snapshot,
              host: widget.host,
              onRefresh: _coordinator.refresh,
              onOpenCredentials: () =>
                  _openCategory(SettingsCategory.credentials),
              onBusyChanged: (busy) {
                if (!mounted) return;
                _libraryBusy = busy;
                _syncControlsBusy();
                setState(() {});
              },
            ),
          ),
        ),
      ],
    );
  }
}
