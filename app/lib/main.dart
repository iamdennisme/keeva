import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show FlutterView;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import 'host/close_bindings.dart';
import 'host/effect_host.dart';
import 'host/window_presentation.dart';
import 'l10n/l10n.dart';
import 'pages/app_settings.dart';
import 'pages/app_shell.dart';
import 'pages/app_shell_feedback.dart';
import 'pages/autofill_picker.dart';
import 'pages/shared/access_visuals.dart';
import 'platform/android_fill_bridge.dart';
import 'platform/platform_channel.dart';
import 'src/rust/api/vault.dart' as vault;
import 'src/rust/frb_generated.dart';
import 'theme/theme.dart';
import 'ui/ui.dart';

ExternalLibrary _rustLibrary() => Platform.isAndroid || Platform.isLinux
    ? ExternalLibrary.open('libkeeva_facade.so')
    : Platform.isWindows
    ? ExternalLibrary.open('keeva_facade.dll')
    : ExternalLibrary.process(iKnowHowToUseIt: true);

Future<void> main(List<String> args) async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.deferFirstFrame();
  registerFontLicenses();
  try {
    const platform = PlatformChannel();
    final desktop = usesDesktopWindows(defaultTargetPlatform);
    final (_, _, probedMainViewId) = await (
      RustLib.init(externalLibrary: _rustLibrary()),
      precacheBrandMark(),
      desktop ? platform.probeMainViewId() : Future<int?>.value(),
    ).wait;
    final mainViewId =
        probedMainViewId ?? binding.platformDispatcher.implicitView?.viewId;
    final host = EffectHost(platform, windowId: 'main');
    if (desktop && mainViewId != null) {
      runWidget(
        MultiViewKeevaRoot(
          host: host,
          platform: platform,
          mainViewId: mainViewId,
        ),
      );
    } else {
      runApp(bindMainWindow(host, platform));
    }
  } finally {
    binding.allowFirstFrame();
  }
}

KeevaApp bindMainWindow(
  EffectHost host,
  PlatformChannel platform, {
  Future<bool> Function(String? argument)? onOpenSettingsView,
  Future<void> Function()? onCloseSettingsView,
}) {
  final navigator = GlobalKey<NavigatorState>();
  final shell = GlobalKey<AppShellState>();
  attachMainCloseHandler(
    host: host,
    platform: platform,
    navigator: navigator,
    canRequestClose: () => shell.currentState?.canRequestClose ?? false,
    hasUnsubmittedInput: () => shell.currentState?.hasUnsubmittedInput ?? false,
    runCloseRequest: (request) =>
        shell.currentState?.runCloseRequest(request) ?? request(),
  );
  return KeevaApp(
    host: host,
    platform: platform,
    navigatorKey: navigator,
    shellKey: shell,
    onOpenSettingsView: onOpenSettingsView,
    onCloseSettingsView: onCloseSettingsView,
  );
}

class MultiViewKeevaRoot extends StatefulWidget {
  const MultiViewKeevaRoot({
    super.key,
    required this.host,
    required this.platform,
    required this.mainViewId,
  });

  final EffectHost host;
  final PlatformChannel platform;
  final int mainViewId;

  @override
  State<MultiViewKeevaRoot> createState() => _MultiViewKeevaRootState();
}

class _MultiViewKeevaRootState extends State<MultiViewKeevaRoot>
    with WidgetsBindingObserver {
  late final KeevaApp _mainApp = bindMainWindow(
    widget.host,
    widget.platform,
    onOpenSettingsView: _openSettingsView,
    onCloseSettingsView: _forceCloseSettingsView,
  );
  late final StreamSubscription<Map<Object?, Object?>> _viewEvents;
  final _settingsNavigator = GlobalKey<NavigatorState>();
  final _settingsPage = GlobalKey<AppSettingsPageState>();
  int? _settingsViewId;
  String? _settingsArgument;
  bool _confirmingSettingsClose = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _viewEvents = widget.platform.settingsViewEvents().listen(
      _handleSettingsViewEvent,
    );
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_viewEvents.cancel());
    super.dispose();
  }

  Future<bool> _openSettingsView(String? argument) async {
    final viewId = await widget.platform.openSettingsView(argument: argument);
    if (viewId == null) return false;
    if (!mounted) return true;
    setState(() {
      _settingsViewId = viewId;
      _settingsArgument = argument;
    });
    if (argument != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _settingsPage.currentState?.openArgument(argument);
      });
    }
    return true;
  }

  void _handleSettingsViewEvent(Map<Object?, Object?> event) {
    if (!mounted) return;
    switch (event['event']) {
      case 'settingsViewOpened':
        final id = event['viewId'];
        if (id is int) {
          setState(() {
            _settingsViewId = id;
            _settingsArgument = event['argument'] as String?;
          });
        }
      case 'settingsViewArgument':
        final argument = event['argument'] as String?;
        if (argument != null) {
          _settingsArgument = argument;
          _settingsPage.currentState?.openArgument(argument);
        }
      case 'settingsViewClosed':
        _confirmingSettingsClose = false;
        if (_settingsViewId != null) {
          setState(() {
            _settingsViewId = null;
            _settingsArgument = null;
          });
        }
      case 'settingsViewCloseRequested':
        unawaited(_requestSettingsClose());
    }
  }

  Future<void> _forceCloseSettingsView() async {
    if (_settingsViewId == null) return;
    _confirmingSettingsClose = false;
    await widget.platform.closeSettingsView();
    if (mounted && _settingsViewId != null) {
      setState(() {
        _settingsViewId = null;
        _settingsArgument = null;
      });
    }
  }

  Future<void> _requestSettingsClose() async {
    if (_confirmingSettingsClose || _settingsViewId == null) return;
    final page = _settingsPage.currentState;
    if (page == null || !page.hasUnsubmittedInput) {
      await widget.platform.closeSettingsView();
      return;
    }
    final nav = _settingsNavigator.currentState;
    final ctx = page.context;
    if (nav == null || !ctx.mounted) {
      await widget.platform.closeSettingsView();
      return;
    }
    _confirmingSettingsClose = true;
    try {
      final approved = await page.runCloseRequest(() async {
        final l10n =
            AppLocalizations.of(ctx) ??
            lookupAppLocalizations(const Locale('en'));
        final confirmed = await nav.push(
          confirmationRoute<bool>(
            ctx,
            cancelled: false,
            builder: (choose) => KConfirmation(
              key: const Key('settings-leave-confirmation'),
              title: l10n.settingsLeaveTitle,
              detail: l10n.settingsLeaveDetail,
              cancel: l10n.settingsLeaveCancel,
              onCancel: () => choose(false),
              action: l10n.settingsLeaveDiscard,
              onAction: () => choose(true),
              danger: true,
            ),
          ),
        );
        return confirmed == true;
      });
      if (approved) await widget.platform.closeSettingsView();
    } finally {
      _confirmingSettingsClose = false;
    }
  }

  FlutterView? _findView(int? id) {
    if (id == null) return null;
    for (final view in WidgetsBinding.instance.platformDispatcher.views) {
      if (view.viewId == id) return view;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final mainView = _findView(widget.mainViewId);
    final settingsView = _findView(_settingsViewId);
    return ViewCollection(
      views: [
        if (mainView != null)
          View(
            key: ValueKey('main-view-${mainView.viewId}'),
            view: mainView,
            child: _mainApp,
          ),
        if (settingsView != null)
          View(
            key: ValueKey('settings-view-${settingsView.viewId}'),
            view: settingsView,
            child: SettingsViewApp(
              host: widget.host,
              platform: widget.platform.forWindow('settings'),
              navigatorKey: _settingsNavigator,
              pageKey: _settingsPage,
              initialArgument: _settingsArgument,
              onRequestClose: _requestSettingsClose,
            ),
          ),
      ],
    );
  }
}

class SettingsViewApp extends StatefulWidget {
  const SettingsViewApp({
    super.key,
    required this.host,
    required this.platform,
    required this.navigatorKey,
    required this.pageKey,
    required this.onRequestClose,
    this.initialArgument,
  });

  final EffectHost host;
  final PlatformChannel platform;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<AppSettingsPageState> pageKey;
  final Future<void> Function() onRequestClose;
  final String? initialArgument;

  @override
  State<SettingsViewApp> createState() => _SettingsViewAppState();
}

class _SettingsViewAppState extends State<SettingsViewApp>
    with WidgetsBindingObserver {
  late final StreamSubscription<void> _changes;
  late final AppLifecycleListener _lifecycle;
  late final _insets = WindowInsetsTracker((_) {
    if (mounted) setState(() {});
  });
  final _presentation = WindowPresentationSync();
  var _prefs = vault.settingsProjection();
  late var _appearance = readAppearance(_prefs);

  void _sync() {
    if (!mounted) return;
    final prefs = vault.settingsProjection();
    final next = readAppearance(prefs);
    final languageChanged = prefs.appLanguage != _prefs.appLanguage;
    _prefs = prefs;
    if (next != _appearance || languageChanged) {
      setState(() => _appearance = next);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_insets.sync(widget.platform)),
      onShow: () => unawaited(_insets.sync(widget.platform)),
    );
    _changes = widget.host.settingsChanges.listen((_) => _sync());
    unawaited(_insets.sync(widget.platform));
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAccessibilityFeatures() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_changes.cancel());
    _insets.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final platformBrightness =
        MediaQuery.maybePlatformBrightnessOf(context) ??
        dispatcher.platformBrightness;
    final contrast =
        MediaQuery.maybeHighContrastOf(context) ??
        dispatcher.accessibilityFeatures.highContrast;
    final activeLocale =
        resolveAppLocale(_prefs.appLanguage) ?? dispatcher.locale;
    final localized = lookupAppLocalizations(
      AppLocalizations.supportedLocales.firstWhere(
        (l) => l.languageCode == activeLocale.languageCode,
        orElse: () => const Locale('en'),
      ),
    );
    _presentation.sync(
      platform: widget.platform,
      enabled: usesDesktopWindows(defaultTargetPlatform),
      appearance: _appearance,
      platformBrightness: platformBrightness,
      highContrast: contrast,
      title: localized.settingsWindowTitle,
      initialWidth: KWindow.settingsWidth,
      initialHeight: KWindow.settingsHeight,
      minWidth: KWindow.settingsMinWidth,
      minHeight: KWindow.settingsMinHeight,
    );
    final themes = buildKeevaThemes(
      appearance: _appearance,
      highContrast: contrast,
      platform: defaultTargetPlatform,
    );
    final closeActivator = defaultTargetPlatform == TargetPlatform.macOS
        ? const SingleActivator(LogicalKeyboardKey.keyW, meta: true)
        : const SingleActivator(LogicalKeyboardKey.keyW, control: true);
    return MaterialApp(
      navigatorKey: widget.navigatorKey,
      onGenerateTitle: (ctx) => ctx.l10n.settingsWindowTitle,
      localizationsDelegates: kAppLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: resolveAppLocale(_prefs.appLanguage),
      debugShowCheckedModeBanner: false,
      themeMode: _appearance.mode,
      theme: themes.light,
      darkTheme: themes.dark,
      themeAnimationDuration: Duration.zero,
      builder: (builderContext, child) => buildAppWindowChrome(
        host: widget.host,
        platform: widget.platform,
        insets: _insets.current,
        targetPlatform: Theme.of(builderContext).platform,
        child: CallbackShortcuts(
          bindings: {closeActivator: () => unawaited(widget.onRequestClose())},
          child: child!,
        ),
      ),
      home: AppSettingsPage(
        key: widget.pageKey,
        host: widget.host,
        platform: widget.platform,
        initialArgument: widget.initialArgument,
      ),
    );
  }
}

/// Android 系统自动填充入口（`AutofillActivity` 独立引擎）。
/// 复用同进程已初始化的 `Core` 与会话状态。
@pragma('vm:entry-point')
Future<void> autofillMain() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.deferFirstFrame();
  registerFontLicenses();
  try {
    const platform = PlatformChannel(windowId: 'autofill');
    await (
      RustLib.init(externalLibrary: _rustLibrary()),
      precacheBrandMark(),
    ).wait;
    final host = EffectHost(
      platform,
      windowId: 'autofill',
      observeFileDrops: false,
    );
    const bridge = AndroidFillBridge();
    final bound = bindAutofillApp(
      host: host,
      platform: platform,
      bridge: bridge,
    );
    await bound.controller.reloadPendingRequest();
    runApp(bound.app);
  } finally {
    binding.allowFirstFrame();
  }
}

class _AutofillRouteTracker extends NavigatorObserver {
  final List<Route<dynamic>> _overlays = <Route<dynamic>>[];

  List<Route<dynamic>> get overlays => List.unmodifiable(_overlays);

  List<Route<dynamic>> overlaysSnapshotReversed() =>
      _overlays.reversed.toList(growable: false);

  void _track(Route<dynamic> route) {
    if (route.isFirst || _overlays.contains(route)) return;
    _overlays.add(route);
    if (route is TransitionRoute<dynamic>) {
      unawaited(route.completed.whenComplete(() => _untrack(route)));
    }
  }

  void _untrack(Route<dynamic> route) => _overlays.remove(route);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _track(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _untrack(oldRoute);
    if (newRoute != null) _track(newRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _untrack(route);
}

({KeevaApp app, AutofillBridgeController controller}) bindAutofillApp({
  required EffectHost host,
  required PlatformChannel platform,
  AndroidFillBridge bridge = const AndroidFillBridge(),
  PendingSystemFillRequest? initialRequest,
}) {
  final navigator = GlobalKey<NavigatorState>();
  final homeKey = GlobalKey();
  final routeTracker = _AutofillRouteTracker();
  final controller = AutofillBridgeController(
    bridge: bridge,
    onRefreshPlatform: platform.reattachEventStream,
    initialRequest: initialRequest,
    onParkCleanup: () async {
      final toastContext = homeKey.currentContext;
      if (toastContext != null &&
          toastContext.mounted &&
          Overlay.maybeOf(toastContext, rootOverlay: true) != null) {
        KStatusToast.dismiss(toastContext);
      }
      final nav = navigator.currentState;
      for (final route in routeTracker.overlaysSnapshotReversed()) {
        if (route.isFirst) continue;
        final routeNav = route.navigator;
        if (routeNav != null) routeNav.removeRoute(route);
      }
      if (routeTracker.overlays.isNotEmpty || (nav?.canPop() ?? false)) {
        return false;
      }
      try {
        await host.drain().timeout(const Duration(milliseconds: 150));
      } catch (_) {
        return false;
      }
      return true;
    },
  )..listen();
  return (
    app: KeevaApp.autofill(
      host: host,
      platform: platform,
      fillBridge: bridge,
      fillController: controller,
      navigatorKey: navigator,
      autofillHomeKey: homeKey,
      navigatorObservers: <NavigatorObserver>[routeTracker],
    ),
    controller: controller,
  );
}

class KeevaApp extends StatefulWidget {
  const KeevaApp({
    super.key,
    required this.host,
    required this.platform,
    this.navigatorKey,
    this.shellKey,
    this.onOpenSettingsView,
    this.onCloseSettingsView,
  }) : fillBridge = null,
       fillController = null,
       autofillHomeKey = null,
       navigatorObservers = const [];
  const KeevaApp.autofill({
    super.key,
    required this.host,
    required this.platform,
    required AndroidFillBridge this.fillBridge,
    required AutofillBridgeController this.fillController,
    this.navigatorKey,
    this.autofillHomeKey,
    this.navigatorObservers = const [],
  }) : shellKey = null,
       onOpenSettingsView = null,
       onCloseSettingsView = null;

  final EffectHost host;
  final PlatformChannel platform;
  final GlobalKey<AppShellState>? shellKey;
  final GlobalKey<NavigatorState>? navigatorKey;
  final AndroidFillBridge? fillBridge;
  final AutofillBridgeController? fillController;
  final GlobalKey? autofillHomeKey;
  final List<NavigatorObserver> navigatorObservers;
  final Future<bool> Function(String? argument)? onOpenSettingsView;
  final Future<void> Function()? onCloseSettingsView;

  @override
  State<KeevaApp> createState() => _KeevaAppState();
}

class _KeevaAppState extends State<KeevaApp> with WidgetsBindingObserver {
  late final StreamSubscription<void> _changes;
  late final AppLifecycleListener _lifecycle;
  late final _insets = WindowInsetsTracker((_) {
    if (mounted) setState(() {});
  });
  final _presentation = WindowPresentationSync();
  final _mainRoutes = ShellRouteTracker();
  var _prefs = vault.settingsProjection();
  late var _appearance = readAppearance(_prefs);

  void _sync() {
    if (!mounted) return;
    final prefs = vault.settingsProjection();
    final next = readAppearance(prefs);
    final languageChanged = prefs.appLanguage != _prefs.appLanguage;
    _prefs = prefs;
    if (next != _appearance || languageChanged) {
      setState(() => _appearance = next);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_insets.sync(widget.platform));
      },
      onShow: () {
        unawaited(_insets.sync(widget.platform));
      },
    );
    _changes = widget.host.settingsChanges.listen((_) => _sync());
    unawaited(_insets.sync(widget.platform));
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAccessibilityFeatures() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes.cancel();
    _insets.dispose();
    _lifecycle.dispose();
    if (widget.fillBridge != null) {
      widget.fillController?.dispose();
      unawaited(widget.host.drain().whenComplete(widget.host.dispose));
    }
    super.dispose();
  }

  Widget _home() {
    if (widget.fillController case final c?) {
      return ListenableBuilder(
        key: widget.autofillHomeKey,
        listenable: c,
        builder: (_, _) => c.request == null
            ? const SizedBox.shrink()
            : AutofillFlowPage(
                key: c.requestKey,
                host: widget.host,
                bridge: widget.fillBridge!,
                request: c.request!,
              ),
      );
    }
    return AppShell(
      key: widget.shellKey,
      host: widget.host,
      platform: widget.platform,
      dismissOverlays: _mainRoutes.dismissOverlays,
      onOpenSettingsView: widget.onOpenSettingsView,
      onCloseSettingsView: widget.onCloseSettingsView,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final platformBrightness =
        MediaQuery.maybePlatformBrightnessOf(context) ??
        dispatcher.platformBrightness;
    final contrast =
        MediaQuery.maybeHighContrastOf(context) ??
        dispatcher.accessibilityFeatures.highContrast;
    _presentation.sync(
      platform: widget.platform,
      enabled:
          widget.fillController == null &&
          usesDesktopWindows(defaultTargetPlatform),
      appearance: _appearance,
      platformBrightness: platformBrightness,
      highContrast: contrast,
    );
    final themes = buildKeevaThemes(
      appearance: _appearance,
      highContrast: contrast,
      platform: defaultTargetPlatform,
    );
    return MaterialApp(
      navigatorKey: widget.navigatorKey,
      navigatorObservers: [
        if (widget.fillController == null) _mainRoutes,
        ...widget.navigatorObservers,
      ],
      title: 'Keeva',
      localizationsDelegates: kAppLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: resolveAppLocale(_prefs.appLanguage),
      debugShowCheckedModeBanner: false,
      themeMode: _appearance.mode,
      theme: themes.light,
      darkTheme: themes.dark,
      themeAnimationDuration: Duration.zero,
      builder: (builderContext, child) => buildAppWindowChrome(
        host: widget.host,
        platform: widget.platform,
        insets: _insets.current,
        targetPlatform: Theme.of(builderContext).platform,
        child: child!,
      ),
      home: _home(),
    );
  }
}
