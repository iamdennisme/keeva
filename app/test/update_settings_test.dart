import 'dart:async';

import 'package:flutter/services.dart' show EventChannel, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/about_update_settings.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/app_shell.dart';
import 'package:keeva/pages/app_shell_feedback.dart';
import 'package:keeva/pages/update_banner.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/update.dart' hide updateState;
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/generator_fixture.dart';

class _UpdateTestApi extends GeneratorFixture {
  final checkCalls = <bool>[];
  int downloadCalls = 0;
  int cancelCalls = 0;
  int installCalls = 0;
  int remindCalls = 0;
  int skipCalls = 0;
  final autoCheckCalls = <bool>[];

  UpdateStateView? nextAfterAction;
  VoidCallback? onInstall;
  Completer<UpdateStateView>? pendingDownload;

  void resetUpdateCalls() {
    checkCalls.clear();
    downloadCalls = 0;
    cancelCalls = 0;
    installCalls = 0;
    remindCalls = 0;
    skipCalls = 0;
    autoCheckCalls.clear();
    nextAfterAction = null;
    onInstall = null;
    pendingDownload = null;
    autoCheckUpdates = true;
    updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.idle,
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      showBanner: false,
    );
  }

  UpdateStateView _advance() {
    final next = nextAfterAction;
    if (next != null) {
      updateState = next;
    }
    uiHub.bump(update: true);
    return updateState;
  }

  @override
  Future<UpdateStateView> crateApiUpdateUpdateCheck({
    required bool manual,
  }) async {
    checkCalls.add(manual);
    return _advance();
  }

  @override
  Future<UpdateStateView> crateApiUpdateUpdateDownload() async {
    downloadCalls++;
    if (pendingDownload case final completer?) {
      return completer.future;
    }
    return _advance();
  }

  @override
  Future<UpdateStateView> crateApiUpdateUpdateCancelDownload() async {
    cancelCalls++;
    return _advance();
  }

  @override
  Future<UpdateStateView> crateApiUpdateUpdateInstall() async {
    onInstall?.call();
    installCalls++;
    return _advance();
  }

  @override
  Future<UpdateStateView> crateApiUpdateUpdateRemindLater() async {
    remindCalls++;
    updateState = UpdateStateView(
      currentVersion: updateState.currentVersion,
      currentBuild: updateState.currentBuild,
      phase: UpdatePhaseView.idle,
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      lastCheckedMs: updateState.lastCheckedMs,
      showBanner: false,
    );
    uiHub.bump(update: true);
    return updateState;
  }

  @override
  Future<UpdateStateView> crateApiUpdateUpdateSkipVersion() async {
    skipCalls++;
    updateState = UpdateStateView(
      currentVersion: updateState.currentVersion,
      currentBuild: updateState.currentBuild,
      phase: UpdatePhaseView.idle,
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      lastCheckedMs: updateState.lastCheckedMs,
      showBanner: false,
    );
    uiHub.bump(update: true);
    return updateState;
  }

  @override
  Future<bool> crateApiUpdateSetAutoCheckUpdates({
    required bool enabled,
  }) async {
    autoCheckCalls.add(enabled);
    autoCheckUpdates = enabled;
    uiHub.bump(settings: true);
    return true;
  }
}

UpdateReleaseView _sampleRelease() => UpdateReleaseView(
  version: '1.2.0',
  buildNumber: BigInt.from(8),
  publishedAt: '2026-12-25T10:00:00Z',
  releaseUrl: 'https://github.com/taicheng/keeva/releases/tag/v1.2.0',
  notes: '• 新增跨平台自动更新\n• 优化液态玻璃材质性能',
  fileSize: BigInt.from(18 * 1024 * 1024),
);

void main() {
  final api = _UpdateTestApi();
  RustLib.initMock(api: api);

  EffectHost makeHost(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('keeva/ui/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    final host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
    addTearDown(host.dispose);
    return host;
  }

  Widget wrap(
    Widget child, {
    TargetPlatform platform = TargetPlatform.macOS,
    bool disableAnimations = false,
  }) => MaterialApp(
    theme: keevaTheme(brightness: Brightness.light)
        .copyWith(platform: platform),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(disableAnimations: disableAnimations),
      child: inner!,
    ),
    home: Scaffold(body: child),
  );

  setUp(() {
    api.uiHub.reset();
    api.resetUpdateCalls();
  });

  testWidgets('KProgressBar exposes determinate and indeterminate semantics', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        const KProgressBar(
          key: Key('det'),
          value: 0.426,
          semanticLabel: '下载进度',
        ),
      ),
    );
    final detNode = tester.getSemantics(find.byKey(const Key('det')));
    expect(detNode.label, '下载进度');
    expect(detNode.value, '43%');

    await tester.pumpWidget(
      wrap(
        const KProgressBar(key: Key('indet'), semanticLabel: '正在检查更新'),
        disableAnimations: true,
      ),
    );
    await tester.pump();
    final indetNode = tester.getSemantics(find.byKey(const Key('indet')));
    expect(indetNode.label, '正在检查更新');
    expect(indetNode.value, isEmpty);
  });

  testWidgets('about category displays version, build, channel and toggle', (
    tester,
  ) async {
    final host = makeHost(tester);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 620);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrap(AppSettingsPage(host: host)));
    await tester.pumpAndSettle();

    final aboutCategory = find.byKey(const Key('settings-category-about'));
    expect(aboutCategory, findsOneWidget);
    await tester.ensureVisible(aboutCategory);
    await tester.tap(aboutCategory);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-detail-about')), findsOneWidget);
    expect(find.text('版本 1.1.1'), findsOneWidget);
    expect(find.text('Build 4'), findsOneWidget);
    expect(find.text('关于'), findsWidgets);

    await tester.tap(find.byKey(const Key('settings-auto-check-updates')));
    await tester.pumpAndSettle();
    expect(api.autoCheckCalls, [false]);
    expect(api.autoCheckUpdates, isFalse);
  });

  testWidgets('handles all UpdatePhaseView states and invokes FRB actions', (
    tester,
  ) async {
    final host = makeHost(tester);
    final release = _sampleRelease();

    // 1. idle -> check update
    await tester.pumpWidget(
      wrap(AboutUpdateSettings(host: host, autoCheckUpdates: true)),
    );
    await tester.pumpAndSettle();
    api.nextAfterAction = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.upToDate,
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      showBanner: false,
    );
    await tester.tap(find.byKey(const Key('update-check-button')));
    await tester.pumpAndSettle();
    expect(api.checkCalls, [true]);
    expect(find.text('版本 1.1.1'), findsOneWidget);
    expect(find.text('Build 4'), findsOneWidget);
    expect(find.text('已是最新'), findsOneWidget);

    // 2. checking (indeterminate)
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.checking,
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.textContaining('正在检查'), findsNothing);
    expect(find.byKey(const Key('update-check-button')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('update-check-button')),
        matching: find.byType(KSpinner),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('update-progress-bar')), findsNothing);

    // 3. available -> download / remind / skip
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.available,
      available: release,
      downloadedBytes: BigInt.zero,
      totalBytes: release.fileSize,
      showBanner: true,
    );
    api.nextAfterAction = null;
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    expect(find.text('新版本 v1.2.0'), findsOneWidget);
    expect(find.text('18.0 MiB'), findsOneWidget);
    expect(find.textContaining('新增跨平台自动更新'), findsOneWidget);

    await tester.tap(find.byKey(const Key('update-download-button')));
    await tester.pumpAndSettle();
    expect(api.downloadCalls, 1);

    expect(find.byKey(const Key('update-remind-later-button')), findsNothing);

    await tester.tap(find.byKey(const Key('update-skip-version-button')));
    await tester.pumpAndSettle();
    expect(api.skipCalls, 1);
    expect(find.byKey(const Key('update-check-button')), findsOneWidget);
    expect(find.text('新版本 v1.2.0'), findsNothing);

    // 4. downloading -> determinate progress + cancel
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.downloading,
      available: release,
      downloadedBytes: BigInt.from(9 * 1024 * 1024),
      totalBytes: release.fileSize,
      showBanner: true,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('9.0 MiB / 18.0 MiB'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update-cancel-button')));
    await tester.pumpAndSettle();
    expect(api.cancelCalls, 1);

    // 5. verifying
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.verifying,
      available: release,
      downloadedBytes: release.fileSize,
      totalBytes: release.fileSize,
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('正在校验…'), findsOneWidget);

    // 6. readyToInstall (macOS vs Android label)
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.readyToInstall,
      available: release,
      downloadedBytes: release.fileSize,
      totalBytes: release.fileSize,
      showBanner: true,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    expect(find.text('安装并重启'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update-install-button')));
    await tester.pumpAndSettle();
    expect(api.installCalls, 1);

    // 7. installing
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.installing,
      available: release,
      downloadedBytes: release.fileSize,
      totalBytes: release.fileSize,
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('正在安装…'), findsOneWidget);

    // 8. fallbackOpened
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.fallbackOpened,
      fallbackHint: '已在浏览器打开 GitHub Releases',
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    expect(find.text('已在浏览器打开 GitHub Releases'), findsOneWidget);

    // 9. permissionRequired
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.permissionRequired,
      available: release,
      downloadedBytes: release.fileSize,
      totalBytes: release.fileSize,
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    expect(find.text('需要安装权限'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update-install-button')));
    await tester.pumpAndSettle();
    expect(api.installCalls, 2);
  });

  testWidgets('error phase renders localized copy for every UpdateErrorView', (
    tester,
  ) async {
    final host = makeHost(tester);
    for (final error in UpdateErrorView.values) {
      api.updateState = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.error,
        error: error,
        downloadedBytes: BigInt.zero,
        totalBytes: BigInt.zero,
        showBanner: false,
      );
      await tester.pumpWidget(
        wrap(
          AboutUpdateSettings(
            key: ValueKey(error),
            host: host,
            autoCheckUpdates: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-error-notice')), findsOneWidget);
      expect(find.text(updateErrorText(error)), findsOneWidget);
      expect(find.byKey(const Key('update-retry-button')), findsOneWidget);
      if (error == UpdateErrorView.keyNotConfigured) {
        expect(find.text('未配置更新公钥'), findsOneWidget);
      }
      if (error == UpdateErrorView.network) {
        await tester.tap(find.byKey(const Key('update-retry-button')));
        await tester.pumpAndSettle();
        expect(api.checkCalls, contains(true));
      }
    }
  });

  testWidgets(
    'UpdateBanner hides/shows, opens detail sheet, reminds and skips',
    (tester) async {
      final host = makeHost(tester);
      final release = _sampleRelease();
      api.updateState = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.available,
        available: release,
        downloadedBytes: BigInt.zero,
        totalBytes: release.fileSize,
        showBanner: true,
      );

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 640);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        wrap(
          Stack(
            children: [
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: UpdateBanner(host: host),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(api.checkCalls, [false]);
      expect(find.byKey(const Key('update-banner')), findsOneWidget);
      expect(find.text('新版本 v1.2.0'), findsOneWidget);

      await tester.tap(find.byKey(const Key('update-banner-open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-detail-sheet')), findsOneWidget);
      expect(find.textContaining('优化液态玻璃材质性能'), findsOneWidget);

      await tester.tap(find.byKey(const Key('update-sheet-download')));
      await tester.pumpAndSettle();
      expect(api.downloadCalls, 1);

      await tester.tap(find.byKey(const Key('update-sheet-remind')));
      await tester.pumpAndSettle();
      expect(api.remindCalls, 1);
      expect(find.byKey(const Key('update-detail-sheet')), findsNothing);
      expect(find.byKey(const Key('update-banner')), findsNothing);

      // Re-show and test skip via detail sheet (banner has no skip button).
      api.updateState = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.available,
        available: release,
        downloadedBytes: BigInt.zero,
        totalBytes: release.fileSize,
        showBanner: true,
      );
      api.uiHub.bump(update: true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-banner')), findsOneWidget);
      expect(find.byKey(const Key('update-banner-skip')), findsNothing);

      await tester.tap(find.byKey(const Key('update-banner-open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('update-sheet-skip')));
      await tester.pumpAndSettle();
      expect(api.skipCalls, 1);
      expect(find.byKey(const Key('update-banner')), findsNothing);
    },
  );

  testWidgets(
    'cancel button stays enabled while download future is still pending',
    (tester) async {
      final host = makeHost(tester);
      final release = _sampleRelease();
      final available = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.available,
        available: release,
        downloadedBytes: BigInt.zero,
        totalBytes: release.fileSize,
        showBanner: false,
      );
      final downloading = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.downloading,
        available: release,
        downloadedBytes: BigInt.from(1024),
        totalBytes: release.fileSize,
        showBanner: false,
      );

      api
        ..updateState = available
        ..pendingDownload = Completer<UpdateStateView>();
      await tester.pumpWidget(
        wrap(AboutUpdateSettings(host: host, autoCheckUpdates: true)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('update-download-button')));
      await tester.pump();
      api.updateState = downloading;
      api.uiHub.bump(update: true);
      await tester.pump();
      final aboutCancel = find.byKey(const Key('update-cancel-button'));
      expect(tester.widget<KButton>(aboutCancel).onPressed, isNotNull);
      await tester.tap(aboutCancel);
      await tester.pump();
      expect(api.cancelCalls, 1);
      api.pendingDownload!.complete(available);
      await tester.pumpAndSettle();

      api
        ..updateState = available
        ..pendingDownload = Completer<UpdateStateView>();
      await tester.pumpWidget(
        wrap(UpdateDetailSheet(host: host, onClose: () {})),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('update-sheet-download')));
      await tester.pump();
      api.updateState = downloading;
      api.uiHub.bump(update: true);
      await tester.pump();
      final sheetCancel = find.byKey(const Key('update-sheet-cancel'));
      expect(tester.widget<KButton>(sheetCancel).onPressed, isNotNull);
      await tester.tap(sheetCancel);
      await tester.pump();
      expect(api.cancelCalls, 2);
      api.pendingDownload!.complete(available);
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'UpdateBanner stacks cleanly at desktop 520px and textScale 2.0',
    (tester) async {
      final host = makeHost(tester);
      final release = _sampleRelease();
      api.updateState = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.available,
        available: release,
        downloadedBytes: BigInt.zero,
        totalBytes: release.fileSize,
        showBanner: true,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: keevaTheme(brightness: Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: KLayout.toastMax),
                child: UpdateBanner(host: host, autoCheckOnMount: false),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final titleSize = tester.getSize(find.text('新版本 v1.2.0'));
      final bannerSize = tester.getSize(find.byKey(const Key('update-banner')));
      expect(titleSize.width, greaterThan(150));
      expect(bannerSize.height, lessThan(320));
    },
  );

  testWidgets(
    'UpdateBanner hides dismiss buttons during downloading/verifying/installing',
    (tester) async {
      final host = makeHost(tester);
      final release = _sampleRelease();
      for (final phase in [
        UpdatePhaseView.downloading,
        UpdatePhaseView.verifying,
        UpdatePhaseView.installing,
      ]) {
        api.updateState = UpdateStateView(
          currentVersion: '1.1.1',
          currentBuild: BigInt.from(4),
          phase: phase,
          available: release,
          downloadedBytes: BigInt.from(1024),
          totalBytes: release.fileSize,
          showBanner: true,
        );
        await tester.pumpWidget(
          wrap(
            UpdateBanner(
              key: ValueKey(phase),
              host: host,
              autoCheckOnMount: false,
            ),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('update-banner-open')), findsOneWidget);
        expect(find.byKey(const Key('update-banner-remind')), findsNothing);
        expect(find.byKey(const Key('update-banner-skip')), findsNothing);
      }
    },
  );

  testWidgets(
    'UpdateDetailSheet hides dismiss buttons during downloading/verifying/installing',
    (tester) async {
      final host = makeHost(tester);
      final release = _sampleRelease();
      for (final phase in [
        UpdatePhaseView.downloading,
        UpdatePhaseView.verifying,
        UpdatePhaseView.installing,
      ]) {
        api.updateState = UpdateStateView(
          currentVersion: '1.1.1',
          currentBuild: BigInt.from(4),
          phase: phase,
          available: release,
          downloadedBytes: BigInt.from(1024),
          totalBytes: release.fileSize,
          showBanner: true,
        );
        await tester.pumpWidget(
          wrap(
            UpdateDetailSheet(key: ValueKey(phase), host: host, onClose: () {}),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('update-sheet-remind')), findsNothing);
        expect(find.byKey(const Key('update-sheet-skip')), findsNothing);
      }
    },
  );

  testWidgets(
    'AboutUpdateSettings preserves newer local state across stale parent rebuilds',
    (tester) async {
      final host = makeHost(tester);
      final upToDate = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.upToDate,
        downloadedBytes: BigInt.zero,
        totalBytes: BigInt.zero,
        showBanner: false,
      );
      final available = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.available,
        available: _sampleRelease(),
        downloadedBytes: BigInt.zero,
        totalBytes: BigInt.from(18 * 1024 * 1024),
        showBanner: true,
      );
      await tester.pumpWidget(
        wrap(
          AboutUpdateSettings(
            host: host,
            autoCheckUpdates: true,
            initialState: upToDate,
          ),
        ),
      );
      await tester.pumpAndSettle();
      api.nextAfterAction = available;
      await tester.tap(find.byKey(const Key('update-check-button')));
      await tester.pumpAndSettle();
      expect(find.text('新版本 v1.2.0'), findsOneWidget);

      final staleCopy = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.upToDate,
        downloadedBytes: BigInt.zero,
        totalBytes: BigInt.zero,
        showBanner: false,
      );
      await tester.pumpWidget(
        wrap(
          AboutUpdateSettings(
            host: host,
            autoCheckUpdates: true,
            initialState: staleCopy,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('新版本 v1.2.0'), findsOneWidget);
    },
  );

  testWidgets(
    'UpdateDetailSheet pops before desktop updateInstall so shell route is current',
    (tester) async {
      final host = makeHost(tester);
      final release = _sampleRelease();
      api.updateState = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.readyToInstall,
        available: release,
        downloadedBytes: release.fileSize,
        totalBytes: release.fileSize,
        showBanner: true,
      );
      BuildContext? shellContext;
      bool? routeCurrentDuringInstall;
      api.onInstall = () {
        routeCurrentDuringInstall = ModalRoute.of(shellContext!)?.isCurrent;
      };

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 640);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: keevaTheme(brightness: Brightness.light)
              .copyWith(platform: TargetPlatform.macOS),
          home: Builder(
            builder: (context) {
              shellContext = context;
              return Scaffold(
                body: Stack(
                  children: [
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: UpdateBanner(host: host, autoCheckOnMount: false),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('update-banner-open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-detail-sheet')), findsOneWidget);
      expect(ModalRoute.of(shellContext!)?.isCurrent, isFalse);

      await tester.tap(find.byKey(const Key('update-sheet-install')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-detail-sheet')), findsNothing);
      expect(api.installCalls, 1);
      expect(routeCurrentDuringInstall, isTrue);
    },
  );

  testWidgets(
    'desktop AboutUpdateSettings install prepares AppShell by closing generator and overlays',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('keeva/ui'),
        (call) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('keeva/ui'),
          null,
        ),
      );
      final host = makeHost(tester);
      final release = _sampleRelease();
      api.updateState = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.readyToInstall,
        available: release,
        downloadedBytes: release.fileSize,
        totalBytes: release.fileSize,
        showBanner: true,
      );
      final routes = ShellRouteTracker();
      final shellKey = GlobalKey<AppShellState>();
      final settingsNav = GlobalKey<NavigatorState>();
      bool? canCloseDuringInstall;
      api.onInstall = () {
        canCloseDuringInstall = shellKey.currentState?.canRequestClose;
      };

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: keevaTheme(brightness: Brightness.light)
              .copyWith(platform: TargetPlatform.windows),
          home: Row(
            children: [
              Expanded(
                child: Navigator(
                  observers: [routes],
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => AppShell(
                      key: shellKey,
                      host: host,
                      platform: const PlatformChannel(),
                      dismissOverlays: routes.dismissOverlays,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 420,
                child: Navigator(
                  key: settingsNav,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: AboutUpdateSettings(
                        host: host,
                        autoCheckUpdates: true,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open standalone password generator and push an overlay modal on AppShell.
      await tester.tap(find.byKey(const Key('app-generator')));
      await tester.pumpAndSettle();
      unawaited(
        showUpdateDetailSheet(
          shellKey.currentContext!,
          host: host,
          initialState: api.updateState,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-detail-sheet')), findsOneWidget);
      expect(shellKey.currentState!.canRequestClose, isFalse);

      // Install from the separate settings view sharing the same EffectHost.
      await tester.tap(find.byKey(const Key('update-install-button')));
      await tester.pumpAndSettle();
      expect(api.installCalls, 1);
      expect(canCloseDuringInstall, isTrue);
      expect(find.byKey(const Key('update-detail-sheet')), findsNothing);
    },
  );

  testWidgets('long release notes scroll independently in both update views', (
    tester,
  ) async {
    final host = makeHost(tester);
    final longNotes = List.generate(
      30,
      (i) => '• 第 ${i + 1} 条更新日志，用于验证长文本可以在日志容器内部独立滑动查看完整内容。',
    ).join('\n');
    final release = UpdateReleaseView(
      version: '1.1.2',
      buildNumber: BigInt.from(5),
      publishedAt: '2026-12-26T15:12:50Z',
      releaseUrl: 'https://github.com/iamdennisme/keeva/releases/tag/v1.1.2',
      notes: longNotes,
      fileSize: BigInt.from(22 * 1024 * 1024),
    );
    final available = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.available,
      available: release,
      downloadedBytes: BigInt.zero,
      totalBytes: release.fileSize,
      showBanner: false,
    );
    api.updateState = available;

    // 1. AboutUpdateSettings notes box
    await tester.pumpWidget(
      wrap(
        SingleChildScrollView(
          child: AboutUpdateSettings(
            host: host,
            autoCheckUpdates: true,
            initialState: available,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final aboutScrollFinder = find.byKey(
      const Key('about-update-notes-scroll'),
    );
    expect(aboutScrollFinder, findsOneWidget);
    expect(
      tester.getSize(aboutScrollFinder).height,
      lessThanOrEqualTo(KLayout.updateNotesMaxHeight),
    );
    final aboutScrollable = tester.state<ScrollableState>(
      find.descendant(of: aboutScrollFinder, matching: find.byType(Scrollable)),
    );
    expect(aboutScrollable.position.maxScrollExtent, greaterThan(0));
    await tester.drag(aboutScrollFinder, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(aboutScrollable.position.pixels, greaterThan(0));
    expect(find.byKey(const Key('update-skip-version-button')), findsOneWidget);
    expect(find.byKey(const Key('update-download-button')), findsOneWidget);

    // 2. UpdateDetailSheet notes box
    await tester.pumpWidget(
      wrap(
        UpdateDetailSheet(host: host, initialState: available, onClose: () {}),
      ),
    );
    await tester.pumpAndSettle();

    final sheetScrollFinder = find.byKey(
      const Key('update-sheet-notes-scroll'),
    );
    expect(sheetScrollFinder, findsOneWidget);
    expect(
      tester.getSize(sheetScrollFinder).height,
      lessThanOrEqualTo(KLayout.updateNotesMaxHeight),
    );
    final sheetScrollable = tester.state<ScrollableState>(
      find.descendant(of: sheetScrollFinder, matching: find.byType(Scrollable)),
    );
    expect(sheetScrollable.position.maxScrollExtent, greaterThan(0));
    await tester.drag(sheetScrollFinder, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(sheetScrollable.position.pixels, greaterThan(0));
  });

  testWidgets(
    'release card keeps notes mounted and height stable across update phases',
    (tester) async {
      final host = makeHost(tester);
      final longNotes = List.generate(
        30,
        (i) => '• 第 ${i + 1} 条更新日志，用于验证状态切换时日志区域位置与滚动偏移保持不变。',
      ).join('\n');
      final release = UpdateReleaseView(
        version: '1.1.2',
        buildNumber: BigInt.from(5),
        publishedAt: '2026-12-26T15:12:50Z',
        releaseUrl: 'https://github.com/iamdennisme/keeva/releases/tag/v1.1.2',
        notes: longNotes,
        fileSize: BigInt.from(22 * 1024 * 1024),
      );
      UpdateStateView stateFor(UpdatePhaseView phase, {int downloaded = 0}) =>
          UpdateStateView(
            currentVersion: '1.1.1',
            currentBuild: BigInt.from(4),
            phase: phase,
            available: release,
            downloadedBytes: BigInt.from(downloaded),
            totalBytes: release.fileSize,
            showBanner: false,
          );

      api.updateState = stateFor(UpdatePhaseView.available);
      await tester.pumpWidget(
        wrap(
          SingleChildScrollView(
            child: AboutUpdateSettings(
              host: host,
              autoCheckUpdates: true,
              initialState: api.updateState,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final notesFinder = find.byKey(const Key('about-update-notes-scroll'));
      await tester.drag(notesFinder, const Offset(0, -120));
      await tester.pumpAndSettle();
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: notesFinder, matching: find.byType(Scrollable)),
      );
      final savedPixels = scrollable.position.pixels;
      expect(savedPixels, greaterThan(0));
      final availableHeight = tester
          .getSize(find.byType(AboutUpdateSettings))
          .height;

      final transitions = [
        stateFor(UpdatePhaseView.downloading, downloaded: 11 * 1024 * 1024),
        stateFor(UpdatePhaseView.verifying, downloaded: 22 * 1024 * 1024),
        stateFor(UpdatePhaseView.readyToInstall, downloaded: 22 * 1024 * 1024),
        stateFor(UpdatePhaseView.installing, downloaded: 22 * 1024 * 1024),
        stateFor(UpdatePhaseView.available),
      ];
      for (final next in transitions) {
        api.updateState = next;
        api.uiHub.bump(update: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(notesFinder, findsOneWidget);
        final currentScrollable = tester.state<ScrollableState>(
          find.descendant(of: notesFinder, matching: find.byType(Scrollable)),
        );
        expect(currentScrollable.position.pixels, savedPixels);
        final height = tester.getSize(find.byType(AboutUpdateSettings)).height;
        expect((height - availableHeight).abs(), lessThanOrEqualTo(4.0));
      }
    },
  );

  testWidgets(
    'UpdateDetailSheet readyToInstall omits KNotice and shows subtitle status',
    (tester) async {
      final host = makeHost(tester);
      final release = _sampleRelease();
      final ready = UpdateStateView(
        currentVersion: '1.1.1',
        currentBuild: BigInt.from(4),
        phase: UpdatePhaseView.readyToInstall,
        available: release,
        downloadedBytes: release.fileSize,
        totalBytes: release.fileSize,
        showBanner: true,
      );
      api.updateState = ready;

      await tester.pumpWidget(
        wrap(
          UpdateDetailSheet(host: host, initialState: ready, onClose: () {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KNotice), findsNothing);
      expect(find.byKey(const Key('update-sheet-skip')), findsNothing);
      expect(find.byKey(const Key('update-sheet-remind')), findsOneWidget);
      expect(find.byKey(const Key('update-sheet-install')), findsOneWidget);
      expect(find.textContaining('已就绪'), findsOneWidget);
    },
  );

  testWidgets('mobile UpdateBanner hides close button on compact viewport', (
    tester,
  ) async {
    final host = makeHost(tester);
    final release = _sampleRelease();
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.available,
      available: release,
      downloadedBytes: BigInt.zero,
      totalBytes: release.fileSize,
      showBanner: true,
    );

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      wrap(
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: UpdateBanner(host: host, autoCheckOnMount: false),
          ),
        ),
        platform: TargetPlatform.android,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('update-banner-open')), findsOneWidget);
    expect(find.byKey(const Key('update-banner-remind')), findsNothing);
  });

  testWidgets('UpdateDetailSheet uses accurate error titles', (tester) async {
    final host = makeHost(tester);
    final release = _sampleRelease();
    final sigError = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.error,
      error: UpdateErrorView.signatureInvalid,
      available: release,
      downloadedBytes: BigInt.zero,
      totalBytes: release.fileSize,
      showBanner: true,
    );
    await tester.pumpWidget(
      wrap(
        UpdateDetailSheet(host: host, initialState: sigError, onClose: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('校验失败'), findsOneWidget);
    expect(find.text('检查失败'), findsNothing);

    final installError = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.error,
      error: UpdateErrorView.installFailed,
      available: release,
      downloadedBytes: release.fileSize,
      totalBytes: release.fileSize,
      showBanner: true,
    );
    await tester.pumpWidget(
      wrap(
        UpdateDetailSheet(
          key: const ValueKey('install-err'),
          host: host,
          initialState: installError,
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('安装失败'), findsOneWidget);
    expect(find.text('检查失败'), findsNothing);

    final downloadNetError = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.error,
      error: UpdateErrorView.network,
      available: release,
      downloadedBytes: BigInt.from(1024),
      totalBytes: release.fileSize,
      showBanner: true,
    );
    await tester.pumpWidget(
      wrap(
        UpdateDetailSheet(
          key: const ValueKey('download-net-err'),
          host: host,
          initialState: downloadNetError,
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('下载失败'), findsOneWidget);
    expect(find.text('检查失败'), findsNothing);
  });
}
