import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../platform/platform_channel.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/autofill.dart';
import '../src/rust/api/menu.dart' show MenuItemActionView;
import '../src/rust/api/migration.dart';
import '../src/rust/api/passkey.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/session.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/ui.dart'
    show GlobalNoticeView, GlobalNoticeView_Locked, UiLaunchIntentView;
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'app_settings.dart';
import 'app_shell_coordinator.dart';
import 'app_shell_feedback.dart';
import 'autofill_pairing.dart';
import 'autofill_settings.dart' show AndroidAutofillBanner, AndroidFillStatus;
import 'autotype_picker.dart';
import 'create_vault.dart';
import 'native_menu.dart';
import 'remote_sources.dart';
import 'shared/entry_visuals.dart';
import 'shared/workspace_menu_port.dart';
import 'unlock_page.dart';
import 'update_banner.dart';
import 'vault_migration_dialog.dart';
import 'credential_save.dart';
import 'web_passkey_create.dart';
import 'web_totp_bind.dart';
import 'workspace_view.dart';

export 'access_feedback.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.host,
    required this.platform,
    this.dismissOverlays,
    this.onOpenSettingsView,
    this.onCloseSettingsView,
  });
  final EffectHost host;
  final PlatformChannel platform;
  final VoidCallback? dismissOverlays;
  final Future<bool> Function(String? argument)? onOpenSettingsView;
  final Future<void> Function()? onCloseSettingsView;

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with WidgetsBindingObserver {
  late final AppShellCoordinator _coordinator;
  late final StreamSubscription<void> _accessUpdates;
  StreamSubscription<void>? _autofillUpdates;
  late final StreamSubscription<GlobalNoticeView> _notices;
  late final StreamSubscription<UiLaunchIntentView> _intents;
  late final StreamSubscription<void> _reattachments;
  GlobalKey<WorkspaceState> _workspaceKey = GlobalKey<WorkspaceState>();
  (String?, Key)? _workspaceIdentity;
  final _nativeMenu = GlobalKey<NativeMenuHostState>();
  final _touchGeneratorFocus = FocusNode();
  PairingConfirmationPresenter? _pairing;
  WebTotpBindPresenter? _bind;
  WebPasskeyCreatePresenter? _passkey;
  CredentialSavePresenter? _credentialSave;
  AutoTypePresenter? _autotype;
  TargetPlatform? _browserAutofillPlatform;
  MaterialPageRoute<void>? _settingsRoute;
  GlobalKey<AppSettingsPageState>? _settingsPageKey;
  KModalRoute<MigrationOutcomeView_Exported?>? _migrationDialogRoute;
  final ValueNotifier<MigrationOfferView?> _pendingMigrationOffer =
      ValueNotifier(null);
  BigInt? _presentedMigrationOfferId;
  bool? _isCurrentRoute;
  bool _introPlayed = false;
  bool _reportedLifecycleVisibility = false;
  int _pendingMenuSwitchLocks = 0;
  int _androidFillRefreshVersion = 0;
  bool _androidAutofillBannerDismissed = false;
  bool _workspaceDrawerOpen = false;
  AndroidFillStatus? _androidFillStatus;
  VoidCallback? _unregisterUpdateInstallPreparer;

  @visibleForTesting
  bool get hasBrowserPresenters =>
      _pairing != null ||
      _bind != null ||
      _passkey != null ||
      _credentialSave != null ||
      _autotype != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _coordinator = AppShellCoordinator()..addListener(_onCoordinatorChanged);
    _unregisterUpdateInstallPreparer = widget.host
        .registerUpdateInstallPreparer(_prepareForUpdateInstall);
    _accessUpdates = widget.host.accessChanges.listen((_) {
      if (!mounted) return;
      _syncLockedTransition();
      _nativeMenu.currentState?.queueRefresh();
    });
    _notices = widget.host.notices.listen(_onNotice);
    _intents = widget.host.intents.listen(_onLaunchIntent);
    _reattachments = widget.host.reattachments.listen((_) => _onReattach());
    _coordinator.refreshAccess();
    final initialIntent = widget.host.takeInitialIntent();
    final pendingNotices = widget.host.takePendingNotices();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_reportedLifecycleVisibility) {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle != null) {
          _reportLifecycleVisibility(lifecycle);
        } else if (widget.host.isReattach) {
          _reportedLifecycleVisibility = true;
          _reportVisibility(WindowVisibilityView.foreground);
        }
      }
      if (initialIntent != null || pendingNotices.isNotEmpty) {
        for (final notice in pendingNotices) {
          _onNotice(notice);
        }
        if (initialIntent != null) _onLaunchIntent(initialIntent);
      }
    });
  }

  void _onReattach() {
    if (!mounted) return;
    if (!_reportedLifecycleVisibility &&
        WidgetsBinding.instance.lifecycleState == null) {
      _reportedLifecycleVisibility = true;
      _reportVisibility(WindowVisibilityView.foreground);
    }
    setState(() {});
  }

  void _onLaunchIntent(UiLaunchIntentView intent) {
    if (!mounted) return;
    switch (intent) {
      case UiLaunchIntentView.openGenerator:
        _coordinator.openGenerator();
      case UiLaunchIntentView.openSettings:
        unawaited(_settings());
      case UiLaunchIntentView.openMain:
        break;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _reportLifecycleVisibility(state);
  }

  void _reportLifecycleVisibility(AppLifecycleState state) {
    _reportedLifecycleVisibility = true;
    final visibility = switch (state) {
      AppLifecycleState.resumed => WindowVisibilityView.foreground,
      AppLifecycleState.inactive => WindowVisibilityView.inactive,
      AppLifecycleState.hidden ||
      AppLifecycleState.paused => WindowVisibilityView.hidden,
      AppLifecycleState.detached => WindowVisibilityView.detached,
    };
    _reportVisibility(visibility);
  }

  void _reportVisibility(WindowVisibilityView visibility) {
    reportWindowVisibility(
      visibility: visibility,
      pageUnobstructed: _isUnlockPageUnobstructed(),
    );
  }

  void _syncBrowserAutofill(TargetPlatform platform) {
    final supported = supportsBrowserAutofill(platform);
    final wasSupported =
        _browserAutofillPlatform != null &&
        supportsBrowserAutofill(_browserAutofillPlatform!);
    _browserAutofillPlatform = platform;
    if (supported && !wasSupported) {
      final pairing = PairingConfirmationPresenter(
        contextGetter: () => mounted ? context : null,
        canPresent: () => canRequestClose,
        readPending: () => autofillView().pairing,
      );
      final bind = WebTotpBindPresenter(
        host: widget.host,
        contextGetter: () => mounted ? context : null,
        canPresent: () => canRequestClose,
      );
      final passkey = WebPasskeyCreatePresenter(
        host: widget.host,
        contextGetter: () => mounted ? context : null,
        canPresent: () => canRequestClose,
      );
      final credentialSave = CredentialSavePresenter(
        host: widget.host,
        contextGetter: () => mounted ? context : null,
        canPresent: () => canRequestClose,
      );
      final autotype = AutoTypePresenter(
        host: widget.host,
        contextGetter: () => mounted ? context : null,
        canPresent: () => canRequestClose,
      );
      _pairing = pairing;
      _bind = bind;
      _passkey = passkey;
      _credentialSave = credentialSave;
      _autotype = autotype;
      _autofillUpdates = widget.host.autofillChanges.listen((_) {
        if (!mounted) return;
        _pairing?.refresh(autofillView().pairing);
        _bind?.refresh(WebTotpBindPresenter.defaultRead());
        _passkey?.refresh(autofillWebPasskeyCreateView());
        _credentialSave?.refresh(CredentialSavePresenter.defaultRead());
        _autotype?.refresh(autotypeView());
      });
      FocusManager.instance.addListener(pairing.schedule);
      FocusManager.instance.addListener(bind.schedule);
      FocusManager.instance.addListener(passkey.schedule);
      FocusManager.instance.addListener(credentialSave.schedule);
      FocusManager.instance.addListener(autotype.schedule);
      pairing.refresh(autofillView().pairing);
      bind.refresh(WebTotpBindPresenter.defaultRead());
      passkey.refresh(autofillWebPasskeyCreateView());
      credentialSave.refresh(CredentialSavePresenter.defaultRead());
      autotype.refresh(autotypeView());
    } else if (!supported && _pairing != null) {
      _disposeBrowserAutofill();
    }
  }

  void _disposeBrowserAutofill() {
    final pairing = _pairing;
    final bind = _bind;
    final passkey = _passkey;
    final credentialSave = _credentialSave;
    final autotype = _autotype;
    final autofillUpdates = _autofillUpdates;
    _pairing = null;
    _bind = null;
    _passkey = null;
    _credentialSave = null;
    _autotype = null;
    _autofillUpdates = null;
    if (pairing != null) {
      FocusManager.instance.removeListener(pairing.schedule);
      pairing.dispose();
    }
    if (bind != null) {
      FocusManager.instance.removeListener(bind.schedule);
      bind.dispose();
    }
    if (passkey != null) {
      FocusManager.instance.removeListener(passkey.schedule);
      passkey.dispose();
    }
    if (credentialSave != null) {
      FocusManager.instance.removeListener(credentialSave.schedule);
      credentialSave.dispose();
    }
    if (autotype != null) {
      FocusManager.instance.removeListener(autotype.schedule);
      autotype.dispose();
    }
    unawaited(autofillUpdates?.cancel());
  }

  bool _isUnlockPageUnobstructed() {
    if (!mounted ||
        _coordinator.isUnlocked ||
        _coordinator.creating ||
        _coordinator.generatorOpen ||
        _coordinator.remoteTaskOpen ||
        _settingsRoute != null) {
      return false;
    }
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    if (supportsBrowserAutofill(Theme.of(context).platform) &&
        autofillView().pairing != null) {
      return false;
    }
    return true;
  }

  void _onCoordinatorChanged() {
    if (!mounted) return;
    setState(() {});
    _queueMenuItems();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBrowserAutofill(Theme.of(context).platform);
    final isCurrent = ModalRoute.isCurrentOf(context) == true;
    if (_isCurrentRoute != isCurrent) {
      final wasCurrent = _isCurrentRoute;
      _isCurrentRoute = isCurrent;
      if (wasCurrent != null) {
        if (isCurrent) {
          _pairing?.schedule();
          _bind?.schedule();
          _passkey?.schedule();
          _credentialSave?.schedule();
          _autotype?.schedule();
        }
        _nativeMenu.currentState?.queueRefresh();
      }
    }
  }

  WorkspaceMenuPort? get _activeWorkspace =>
      _coordinator.isUnlocked ? _workspaceKey.currentState : null;

  AppSettingsPageState? get _currentSettingsPage =>
      _settingsRoute?.isCurrent == true ? _settingsPageKey?.currentState : null;

  bool get hasUnsubmittedInput =>
      _activeWorkspace?.hasUnsubmittedInput == true ||
      _currentSettingsPage?.hasUnsubmittedInput == true;

  bool get _composing =>
      _coordinator.isComposing(_activeWorkspace, focusedEditField);

  NativeMenuContext _menuContext() {
    final settings = _currentSettingsPage;
    if (settings != null && settings.mounted) {
      return NativeMenuContext(
        window: 'settings',
        modal: settings.isModal,
        busy:
            settings.isBusy ||
            _activeWorkspace?.isMenuBusy == true ||
            _coordinator.creatingBusy,
        unsubmitted: hasUnsubmittedInput,
        session: _activeWorkspace?.activeSession,
      );
    }
    return _coordinator.buildMenuContext(
      _activeWorkspace,
      isComposing: _composing,
    );
  }

  bool get canRequestClose {
    final settings = _currentSettingsPage;
    if (settings != null && settings.mounted) {
      return mounted &&
          settings.canRequestClose &&
          _activeWorkspace?.isMenuBusy != true &&
          !_coordinator.creatingBusy;
    }
    return _coordinator.canRequestCloseFor(
      mounted: mounted,
      isCurrentRoute: ModalRoute.of(context)?.isCurrent == true,
      workspace: _activeWorkspace,
      isComposing: _composing,
    );
  }

  Future<bool> runCloseRequest(Future<bool> Function() request) =>
      _currentSettingsPage?.runCloseRequest(request) ?? request();

  void _queueMenuItems() {
    _nativeMenu.currentState?.queueRefresh();
    _pairing?.schedule();
    _bind?.schedule();
    _passkey?.schedule();
    _credentialSave?.schedule();
    _autotype?.schedule();
  }

  Future<void> _onMenuCommand(MenuItemActionView command) async {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null) {
      final menu = MenuController.maybeOf(focus);
      if (menu?.isOpen == true) menu!.close();
    }
    final workspace = _activeWorkspace;
    switch (command) {
      case MenuItemActionView.appSettings:
        await _settings();
      case MenuItemActionView.vaultSettings:
        await _settings('vault-general');
      case MenuItemActionView.importVault || MenuItemActionView.exportVault:
        await _settings('vault-transfer');
      case MenuItemActionView.closeWindow:
        if (_currentSettingsPage case final settings?) {
          await settings.leaveRoute();
        } else {
          await widget.platform.closeWindow();
        }
      case MenuItemActionView.newVault:
        _openCreateFromShell();
      case MenuItemActionView.openVault:
        if (_syncLockedTransition()) _pendingMenuSwitchLocks++;
        _coordinator.prepareOpenVault();
        await _remoteSources();
      case MenuItemActionView.generator:
        _coordinator.openGenerator();
      case MenuItemActionView.newEntry:
        workspace?.beginNewEntry();
      case MenuItemActionView.editEntry:
        workspace?.editSelectedEntry();
      case MenuItemActionView.recycleEntry:
        workspace?.recycleSelectedEntry();
      case MenuItemActionView.save:
        await workspace?.saveActiveDraft();
      case MenuItemActionView.search:
        workspace?.findInEntries();
      case MenuItemActionView.toggleSidebar:
        workspace?.toggleSidebar();
      case MenuItemActionView.undo:
        workspace?.runEditHistory(redo: false);
      case MenuItemActionView.redo:
        workspace?.runEditHistory(redo: true);
      case MenuItemActionView.openMain ||
          MenuItemActionView.lock ||
          MenuItemActionView.quit ||
          MenuItemActionView.cut ||
          MenuItemActionView.copy ||
          MenuItemActionView.paste ||
          MenuItemActionView.delete ||
          MenuItemActionView.selectAll:
        break;
    }
  }

  void _openCreateFromShell({RemoteFolderPick? initialDestination}) {
    if (_coordinator.isUnlocked) lockForSwitch();
    if (_syncLockedTransition()) _pendingMenuSwitchLocks++;
    if (!_coordinator.isUnlocked) {
      _coordinator.openCreate(initialDestination: initialDestination);
    }
  }

  bool _syncLockedTransition() {
    final lockedFromUnlocked = _coordinator.refreshAccess();
    if (lockedFromUnlocked) {
      _introPlayed = true;
      _dismissLockedUi();
      _paintWhileHidden();
    }
    _syncUnlockedPendingMigration();
    return lockedFromUnlocked;
  }

  void _syncUnlockedPendingMigration() {
    final offer = _coordinator.access.pendingMigration;
    _pendingMigrationOffer.value = offer;
    if (offer == null) {
      _presentedMigrationOfferId = null;
      return;
    }
    if (!_coordinator.isUnlocked || _settingsRoute != null) return;
    if (_migrationDialogRoute != null ||
        _presentedMigrationOfferId == offer.id) {
      return;
    }
    _presentedMigrationOfferId = offer.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_coordinator.isUnlocked ||
          _settingsRoute != null ||
          _migrationDialogRoute != null ||
          _coordinator.access.pendingMigration?.id != offer.id) {
        return;
      }
      final route = buildLegacyMigrationModalRoute(
        context: context,
        offerListenable: _pendingMigrationOffer,
      );
      _migrationDialogRoute = route;
      unawaited(
        Navigator.of(context, rootNavigator: true).push(route).then((result) {
          if (identical(_migrationDialogRoute, route)) {
            _migrationDialogRoute = null;
          }
          if (!mounted) return;
          if (result case final MigrationOutcomeView_Exported exported) {
            final l10n = context.l10n;
            KStatusToast.show(
              context,
              l10n.vaultUpgradeSuccessToast(
                formatKdbxVersion(exported.report.to),
                exported.report.entries.toInt(),
              ),
              tone: KToastTone.success,
            );
          }
        }),
      );
    });
  }

  // A hidden macOS window keeps its last frame. Repaint the locked state now.
  void _paintWhileHidden() {
    final binding = SchedulerBinding.instance;
    if (!binding.framesEnabled) binding.scheduleForcedFrame();
  }

  Future<void> _remoteSources({String? reauthorizeConnectionId}) async {
    if (_coordinator.remoteTaskOpen) return;
    _coordinator.setRemoteTaskOpen(true);
    _nativeMenu.currentState?.queueRefresh();
    RemoteFolderPick? pick;
    try {
      pick = await showRemoteSources(
        context,
        host: widget.host,
        reauthorizeConnectionId: reauthorizeConnectionId,
        onPickLocalFile: reauthorizeConnectionId == null
            ? () => widget.host.submitAccessIntent(
                const AccessIntent(kind: AccessIntentKind.openFile),
              )
            : null,
      );
    } finally {
      if (mounted) {
        _coordinator.finishRemoteTask();
        if (pick != null) _openCreateFromShell(initialDestination: pick);
        _nativeMenu.currentState?.queueRefresh();
      }
    }
  }

  Future<RemoteFolderPick?> _pickRemoteCreateFolder(
    ConnectionSummaryView? initialConnection,
  ) async {
    if (_coordinator.remoteTaskOpen) return null;
    _coordinator.setRemoteTaskOpen(true);
    _nativeMenu.currentState?.queueRefresh();
    try {
      return await showRemoteSources(
        context,
        host: widget.host,
        pickFolderMode: true,
        initialConnection: initialConnection,
      );
    } finally {
      if (mounted) {
        _coordinator.finishRemoteTask();
        _nativeMenu.currentState?.queueRefresh();
      }
    }
  }

  void _onNotice(GlobalNoticeView notice) {
    if (!mounted) return;
    switch (notice) {
      case GlobalNoticeView_Locked(:final reason):
        final preserveSwitchForm =
            reason == LockReasonView.switched && _pendingMenuSwitchLocks > 0;
        if (preserveSwitchForm) {
          _pendingMenuSwitchLocks--;
        } else {
          _pendingMenuSwitchLocks = 0;
        }
        KStatusToast.dismiss(context);
        _workspaceDrawerOpen = false;
        _coordinator.handleLockedEvent(preserveSwitchForm: preserveSwitchForm);
        if (!preserveSwitchForm) _dismissLockedUi();
        _paintWhileHidden();
        _nativeMenu.currentState?.queueRefresh();
        final message = lockReasonText(reason, l10n: context.l10n);
        if (message != null) KStatusToast.show(context, message);
      default:
        showShellNoticeToast(
          context,
          notice,
          remoteTaskOpen: _coordinator.remoteTaskOpen,
          showCopyToast: _coordinator.shouldShowCopyToast(_activeWorkspace),
          showingRecovery:
              !_coordinator.isUnlocked &&
              (_coordinator.access.recovery != null ||
                  _coordinator.access.target?.unavailableReason != null),
        );
    }
  }

  Future<void> _settings([String? argument]) async {
    if (usesDesktopWindows(Theme.of(context).platform) &&
        widget.onOpenSettingsView != null) {
      final opened = await widget.onOpenSettingsView!(argument);
      if (opened) return;
      if (!mounted) return;
    }
    if (_settingsRoute != null) {
      _settingsPageKey?.currentState?.openArgument(argument);
      return;
    }
    if (ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final pageKey = GlobalKey<AppSettingsPageState>();
    final route = MaterialPageRoute<void>(
      builder: (_) => AppSettingsPage(
        key: pageKey,
        host: widget.host,
        platform: widget.platform,
        initialArgument: argument,
      ),
    );
    _settingsRoute = route;
    _settingsPageKey = pageKey;
    _coordinator.setSettingsOpen(true);
    _queueMenuItems();
    try {
      await Navigator.of(context).push(route);
    } finally {
      if (identical(_settingsRoute, route)) {
        _settingsRoute = null;
        _settingsPageKey = null;
      }
      _coordinator.setSettingsOpen(false);
      if (mounted) {
        setState(() => _androidFillRefreshVersion++);
        _queueMenuItems();
      }
    }
  }

  void _prepareForUpdateInstall() {
    if (!mounted) return;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null) {
      final menu = MenuController.maybeOf(focus);
      if (menu?.isOpen == true) menu!.close();
    }
    if (_coordinator.generatorOpen) _coordinator.closeGenerator();
    if (_coordinator.remoteTaskOpen) _coordinator.finishRemoteTask();
    if (_settingsRoute != null) {
      _dismissSettings();
      _coordinator.setSettingsOpen(false);
    }
    if (widget.onCloseSettingsView case final closeSettingsView?) {
      unawaited(closeSettingsView());
    }
    _activeWorkspace?.dismissTransientPanels();
    widget.dismissOverlays?.call();
  }

  void _dismissLockedUi() {
    _dismissSettings();
    if (widget.onCloseSettingsView case final closeSettingsView?) {
      unawaited(closeSettingsView());
    }
    widget.dismissOverlays?.call();
  }

  void _dismissSettings() {
    final route = _settingsRoute;
    _settingsRoute = null;
    _settingsPageKey = null;
    removeRouteSafely(route);
  }

  Future<void> _runCreate(
    Future<CreateVaultOutcomeView> Function() submit,
  ) async {
    _coordinator.beginCreating();
    try {
      final outcome = await submit();
      if (!mounted) return;
      switch (outcome) {
        case CreateVaultOutcomeView_Created():
          _coordinator.handleCreatedEvent();
        case CreateVaultOutcomeView_Failed(:final error, :final keyFile):
          _coordinator.handleCreateFailedEvent(
            error,
            keyFile,
            l10n: mounted ? context.l10n : null,
          );
        case CreateVaultOutcomeView_Cancelled():
          break;
      }
    } finally {
      if (mounted) _coordinator.finishCreatingIfBusy();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final settingsRoute = _settingsRoute;
    _settingsRoute = null;
    _settingsPageKey = null;
    if (settingsRoute != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        removeRouteSafely(settingsRoute);
      });
    }
    _disposeBrowserAutofill();
    _pendingMigrationOffer.value = null;
    _pendingMigrationOffer.dispose();
    _unregisterUpdateInstallPreparer?.call();
    _unregisterUpdateInstallPreparer = null;
    _touchGeneratorFocus.dispose();
    _accessUpdates.cancel();
    _notices.cancel();
    _intents.cancel();
    _reattachments.cancel();
    _coordinator.removeListener(_onCoordinatorChanged);
    _coordinator.dispose();
    super.dispose();
  }

  Widget _buildBodyPage(KUi ui, AccessView view) {
    if (_coordinator.isUnlocked) {
      _introPlayed = true;
      final identity = (view.target?.id, _coordinator.unlockFormKey);
      if (identity != _workspaceIdentity) {
        _workspaceIdentity = identity;
        _workspaceKey = GlobalKey<WorkspaceState>();
        _workspaceDrawerOpen = false;
      }
      return Workspace(
        key: _workspaceKey,
        target: view.target,
        recent: view.recent,
        accessActions: view.actions,
        onSelectVault: (id) => unawaited(
          widget.host.submitAccessIntent(
            AccessIntent(kind: AccessIntentKind.selectRecent, id: id),
          ),
        ),
        onOpenVaultSource: () => unawaited(_remoteSources()),
        onCreateVault: _openCreateFromShell,
        onSettings: _settings,
        onEditMenuChanged: _queueMenuItems,
        onDrawerChanged: (open) {
          if (mounted && _workspaceDrawerOpen != open) {
            setState(() => _workspaceDrawerOpen = open);
          }
        },
        host: widget.host,
        onLock: () => unawaited(lock()),
        listTopBanner:
            Theme.of(context).platform == TargetPlatform.android &&
                !_androidAutofillBannerDismissed
            ? AndroidAutofillBanner(
                initialStatus: _androidFillStatus,
                onStatusChanged: (status) => _androidFillStatus = status,
                refreshVersion: _androidFillRefreshVersion,
                onOpenSettings: () => unawaited(_settings('autofill')),
                onDismiss: () =>
                    setState(() => _androidAutofillBannerDismissed = true),
              )
            : null,
      );
    }
    if (_coordinator.creating) {
      return CreateVaultForm(
        key: _coordinator.unlockFormKey,
        host: widget.host,
        busy: _coordinator.creatingBusy,
        error: _coordinator.createError,
        errorCode: _coordinator.createErrorCode,
        errorSeq: _coordinator.createErrorSeq,
        remoteConnections: _coordinator.connections,
        initialDestination: _coordinator.createInitialDestination,
        onPickRemoteFolder: _pickRemoteCreateFolder,
        onSubmit: _runCreate,
        onCancel: _coordinator.cancelCreate,
      );
    }
    return UnlockPage(
      key: _coordinator.unlockFormKey,
      view: view,
      onTryAutoQuickUnlock: (presentation) =>
          tryAutoQuickUnlock(presentation: presentation),
      onAutoQuickUnlockInput: reportAutoQuickUnlockInput,
      isAutoQuickUnlockUnobstructed: _isUnlockPageUnobstructed,
      onIntent: widget.host.submitAccessIntent,
      onRemoteSources: _remoteSources,
      onReauthorizeWebdav: (id) => _remoteSources(reauthorizeConnectionId: id),
      onCreate: _openCreateFromShell,
      topActions: _buildUnlockTopActions(),
      skipSplashHold: widget.host.isReattach || _introPlayed,
    );
  }

  Widget _buildUnlockTopActions() {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.xs,
      children: [
        KIconAction(
          key: const Key('app-generator'),
          focusNode: _touchGeneratorFocus,
          label: l10n.menuGenerator,
          glyph: Glyph.passwordGenerate,
          style: KIconActionStyle.standard,
          onPressed: _coordinator.openGenerator,
        ),
        KIconAction(
          key: const Key('app-settings'),
          label: l10n.settingsWindowTitle,
          glyph: Glyph.settings,
          style: KIconActionStyle.standard,
          onPressed: _settings,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final unlocked = _coordinator.isUnlocked;
    final generatorOpen = _coordinator.generatorOpen;
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final hideUpdateBanner =
        generatorOpen ||
        _coordinator.creating ||
        (unlocked && compact && _workspaceDrawerOpen);
    final chrome = KWindowChrome.directionalPaddingOf(context);
    final updateBottom =
        KSpace.lg +
        chrome.bottom +
        (unlocked && compact ? KSpace.fabClearance - KSpace.lg : 0);
    final content = _buildBodyPage(ui, _coordinator.access);
    final scaffold = KWindowChrome.systemOverlay(
      brightness: Theme.of(context).brightness,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: unlocked
            ? KAmbientCanvas.workspace(child: content)
            : KAmbientCanvas(child: content),
      ),
    );
    return NativeMenuHost(
      key: _nativeMenu,
      platform: widget.platform,
      host: widget.host,
      contextForMenu: _menuContext,
      onCommand: _onMenuCommand,
      child: PopScope<Object?>(
        canPop: !generatorOpen,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && generatorOpen) _closeGenerator();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: generatorOpen,
              child: ExcludeSemantics(
                excluding: generatorOpen,
                child: scaffold,
              ),
            ),
            PositionedDirectional(
              start: KSpace.lg + chrome.start,
              end: KSpace.lg + chrome.end,
              bottom: updateBottom,
              child: Offstage(
                offstage: hideUpdateBanner,
                child: ExcludeFocus(
                  excluding: hideUpdateBanner,
                  child: ExcludeSemantics(
                    excluding: hideUpdateBanner,
                    child: Align(
                      alignment: AlignmentDirectional.bottomEnd,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: KLayout.toastMax,
                        ),
                        child: UpdateBanner(host: widget.host),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (generatorOpen)
              ...buildShellGeneratorOverlay(
                context: context,
                host: widget.host,
                onClose: _closeGenerator,
              ),
          ],
        ),
      ),
    );
  }

  void _closeGenerator() {
    _coordinator.closeGenerator();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _coordinator.isUnlocked) return;
      if (_touchGeneratorFocus.context != null) {
        _touchGeneratorFocus.requestFocus();
      }
    });
  }
}
