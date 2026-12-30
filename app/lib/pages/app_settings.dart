import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../platform/android_fill_bridge.dart';
import '../platform/platform_channel.dart';
import '../src/rust/api/access.dart' show AccessIntent, AccessIntentKind;
import '../src/rust/api/remote.dart' show ConnectionSummaryView;
import '../src/rust/api/session.dart'
    show
        CreateVaultOutcomeView_Cancelled,
        CreateVaultOutcomeView_Created,
        CreateVaultOutcomeView_Failed;
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'app_settings_close_guard.dart';
import 'app_settings_coordinator.dart';
import 'app_settings_detail_pane.dart';
import 'app_settings_navigation.dart';
import 'app_settings_sections.dart';
import 'create_vault.dart';
import 'remote_sources.dart';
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
  bool? _isAndroid;
  AndroidFillStatus? _androidFillStatus;
  int _androidStatusGeneration = 0;
  ModalRoute<dynamic>? _route;
  final _focus = SettingsFocusNodes();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    if (_isAndroid != isAndroid) {
      _isAndroid = isAndroid;
      if (isAndroid) {
        unawaited(_refreshAndroidFillStatus());
      } else {
        _androidFillStatus = null;
      }
    }
  }

  Future<void> _refreshAndroidFillStatus() async {
    if (_isAndroid != true) return;
    final gen = ++_androidStatusGeneration;
    final status = await widget.androidFillBridge.getSystemFillStatus();
    if (!mounted || gen != _androidStatusGeneration) return;
    setState(() => _androidFillStatus = status);
  }

  void _onAndroidFillStatusChanged(AndroidFillStatus? status) {
    if (!mounted) return;
    _androidStatusGeneration++;
    setState(() => _androidFillStatus = status);
  }

  @override
  void initState() {
    super.initState();
    _coordinator = AppSettingsCoordinator(
      host: widget.host,
      onSessionChanged: _onSessionChanged,
      onQuickUnlockNotice: _toast,
      l10nProvider: () => _l10n,
    )..addListener(_onCoordinatorChanged);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _coordinator.refresh();
        if (_isAndroid == true) unawaited(_refreshAndroidFillStatus());
      },
      onShow: () {
        _coordinator.refresh();
        if (_isAndroid == true) unawaited(_refreshAndroidFillStatus());
      },
    );
    final initialCategory = _categoryForArgument(widget.initialArgument);
    if (initialCategory != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openInitialOrArgumentCategory(initialCategory);
      });
    }
  }

  SettingsCategory? _categoryForArgument(String? argument) =>
      switch (argument) {
        'autofill' => SettingsCategory.autofill,
        'vault-general' => SettingsCategory.general,
        'vault-transfer' => SettingsCategory.transfer,
        _ => null,
      };

  void openArgument(String? argument) {
    if (!mounted) return;
    final category = _categoryForArgument(argument);
    if (category == null) return;
    _openInitialOrArgumentCategory(category);
  }

  void _openInitialOrArgumentCategory(SettingsCategory category) {
    if (category.section != null) {
      _openVaultCategory(category);
      return;
    }
    if (!_isCategoryAllowed(category)) {
      _selected = SettingsCategory.appearance;
      _librarySection = null;
      _compactDetail = false;
      _toast(_l10n.settingsOpenVaultFirst);
      return;
    }
    _openCategory(category);
  }

  void _onCoordinatorChanged() {
    if (!mounted) return;
    _syncControlsBusy();
    if (!_isCategoryAllowed(_selected)) {
      _selected = SettingsCategory.appearance;
      _librarySection = null;
      _compactDetail = false;
    }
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

  AppLocalizations get _l10n =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));

  void _toast(String text, {KToastTone tone = KToastTone.error}) {
    if (mounted) showToast(context, text, tone: tone);
  }

  void _preferenceFailed() => _toast(_l10n.settingsPreferenceSaveFailed);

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

  bool get _routeCanPop => _route != null && !_route!.isFirst;

  bool get canRequestClose =>
      mounted && !_settingsBusy && !_modal && !_composing;

  bool get hasUnsubmittedInput =>
      _libraryKey.currentState?.hasUnsubmittedInput ?? false;

  bool _isCategoryAllowed(
    SettingsCategory category, [
    AppSettingsSnapshot? snapshot,
  ]) {
    final snap = snapshot ?? _coordinator.snapshot;
    return isSettingsCategoryAllowed(
      category,
      access: snap.access,
      library: snap.library,
    );
  }

  void _openVaultCategory(SettingsCategory category) {
    if (!canRequestClose) return;
    _coordinator.refresh();
    if (_coordinator.snapshot.library != null) {
      _openCategory(category);
    } else {
      _toast(_l10n.settingsOpenVaultFirst);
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
      routeCanPop: _routeCanPop,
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
                title: _l10n.settingsLeaveTitle,
                detail: _l10n.settingsLeaveDetail,
                cancel: _l10n.settingsLeaveCancel,
                onCancel: () => choose(false),
                action: _l10n.settingsLeaveDiscard,
                onAction: () => choose(true),
                danger: true,
              ),
            ),
          );
          approved = confirmed == true;
        }
        if (approved && mounted && _routeCanPop && nav.canPop()) nav.pop();
        return approved;
      }),
    );
  }

  void _focusAfterLayout(FocusNode target) =>
      _focus.focusAfterLayout(target, isMounted: () => mounted);

  Future<void> _openVaultPicker() async {
    if (_settingsBusy) return;
    await showRemoteSources(
      context,
      host: widget.host,
      onPickLocalFile: () => unawaited(
        widget.host.submitAccessIntent(
          const AccessIntent(kind: AccessIntentKind.openFile),
        ),
      ),
    );
    if (mounted) _coordinator.refresh();
  }

  Future<void> _openCreateVault() async {
    if (_settingsBusy) return;
    final nav = Navigator.of(context);
    await nav.push(
      MaterialPageRoute<void>(
        builder: (routeContext) {
          String? createError;
          return StatefulBuilder(
            builder: (ctx, setModalState) => Scaffold(
              resizeToAvoidBottomInset: false,
              backgroundColor: KUi.of(ctx).colors.surface,
              body: KAmbientCanvas.settings(
                child: CreateVaultForm(
                  host: widget.host,
                  remoteConnections: _coordinator.snapshot.connections,
                  error: createError,
                  onPickRemoteFolder: (ConnectionSummaryView? conn) =>
                      showRemoteSources(
                        ctx,
                        host: widget.host,
                        pickFolderMode: true,
                        initialConnection: conn,
                      ),
                  onSubmit: (submit) async {
                    final outcome = await submit();
                    if (!ctx.mounted) return;
                    switch (outcome) {
                      case CreateVaultOutcomeView_Created():
                        Navigator.of(ctx).pop();
                      case CreateVaultOutcomeView_Failed(
                        :final error,
                        :final keyFile,
                      ):
                        setModalState(
                          () => createError = createFailureText(
                            error,
                            keyFile,
                            l10n: AppLocalizations.of(ctx),
                          ),
                        );
                      case CreateVaultOutcomeView_Cancelled():
                        break;
                    }
                  },
                  onCancel: () => Navigator.of(ctx).pop(),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) _coordinator.refresh();
  }

  Future<void> _openAddStorage() async {
    if (_settingsBusy) return;
    await showRemoteSources(context, host: widget.host, addStorageOnly: true);
    if (mounted) _coordinator.refresh();
  }

  List<Widget> _headerActionsFor(
    SettingsCategory category,
  ) => switch (category) {
    SettingsCategory.vaults => [
      KButton(
        _l10n.commonOpen,
        key: const Key('settings-vaults-open'),
        kind: KButtonKind.neutral,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _controlsBusy ? null : () => unawaited(_openVaultPicker()),
      ),
      KButton(
        _l10n.commonNew,
        key: const Key('settings-vaults-create'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _controlsBusy ? null : () => unawaited(_openCreateVault()),
      ),
    ],
    SettingsCategory.storage => [
      KButton(
        _l10n.commonAdd,
        key: const Key('settings-storage-add'),
        glyph: Glyph.plus,
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _controlsBusy ? null : () => unawaited(_openAddStorage()),
      ),
    ],
    _ => const [],
  };

  void _openCategory(SettingsCategory category) {
    if (!_isCategoryAllowed(category) ||
        _settingsBusy ||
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
    final routeCanPop = _routeCanPop;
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
    final lockedRestricted = isSettingsLockedRestricted(snapshot.access);
    final effectiveSelected = _isCategoryAllowed(_selected, snapshot)
        ? _selected
        : SettingsCategory.appearance;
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
              selected: effectiveSelected,
              busy: _controlsBusy,
              canLeaveRoute: routeCanPop,
              projection: snapshot.projection,
              diagnostics: snapshot.diagnostics,
              updateState: snapshot.updateState,
              accessTarget: snapshot.access.target,
              vaultCount: snapshot.access.recent.length,
              storageCount: snapshot.connections.length,
              androidAutofillNeedsAttention:
                  _isAndroid == true &&
                  _androidFillStatus?.needsAttention == true,
              lockedRestricted: lockedRestricted,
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
            selected: effectiveSelected,
            titleFocusNode: _focus.detailHeading,
            backFocusNode: _focus.backFocus,
            onBack: _returnToCategories,
            onLeaveRoute: () => unawaited(_leaveRoute()),
            headerActions: _headerActionsFor(effectiveSelected),
            onPrepareLeaveRoute: _prepareLeaveRoute,
            onCancelLeavePointer: _cancelLeavePointer,
            contentPadding: contentPadding,
            applicationChild: effectiveSelected.section == null
                ? buildApplicationSettingsSection(
                    category: effectiveSelected,
                    compact: compact,
                    snapshot: snapshot,
                    coordinator: _coordinator,
                    host: widget.host,
                    androidBridge: widget.androidFillBridge,
                    busy: _controlsBusy,
                    onPreferenceFailure: _preferenceFailed,
                    onRefresh: _coordinator.refresh,
                    onApplicationBusyChanged: _applicationBusyChanged,
                    onAndroidFillStatusChanged: _onAndroidFillStatusChanged,
                  )
                : null,
            libraryChild: buildLibrarySettingsPane(
              context: context,
              libraryKey: _libraryKey,
              section: _librarySection,
              selected: effectiveSelected,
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
