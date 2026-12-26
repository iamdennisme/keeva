import 'dart:io';

import 'package:flutter/services.dart' show EventChannel, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/diagnostics.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/update.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/credentials_fixture.dart';
import '../test/support/workspace_harness.dart';
import 'settings_harness.dart';
import 'shot_fonts.dart';
import 'workspace_shots_test.dart'
    show appearance, capture, destination, loadFonts;

class _UpdateShotApi extends CredentialsFixture {
  @override
  Future<DiagnosticStatusView> crateApiDiagnosticsDiagnosticStatus() async =>
      const DiagnosticStatusView(
        enabled: false,
        hasLogs: false,
        clearing: false,
        exportInProgress: false,
        canExport: false,
        canClear: false,
      );
}

UpdateReleaseView _shotRelease() => UpdateReleaseView(
  version: '1.2.0',
  buildNumber: BigInt.from(8),
  publishedAt: '2026-12-25T10:00:00Z',
  releaseUrl: 'https://github.com/iamdennisme/keeva/releases/tag/v1.2.0',
  notes: '• 新增跨平台安全自动更新（ECDSA P-256 签名与 SHA-256 双重校验）\n• 优化液态玻璃材质与大字号布局适配\n• 修复若干稳定性问题',
  fileSize: BigInt.from(18 * 1024 * 1024),
);

Future<GlobalKey> _mountAboutShot(
  WidgetTester tester,
  _UpdateShotApi api,
) async {
  const platformChannel = MethodChannel('keeva/ui');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    platformChannel,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      platformChannel,
      null,
    ),
  );
  api
    ..workspaceWriteRestriction = null
    ..settingsStyle = ColorStyleView.ocean
    ..settingsMode = AppearanceModeView.light
    ..settingsMaterial = SurfaceMaterialView.liquid
    ..settingsPack = IconPackView.mingcute
    ..quick = true
    ..biometric = BiometricMethod.touchId;
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = settingsWindowSize;
  addTearDown(tester.view.reset);
  const vault = VaultSummary(
    sourceKind: VaultSourceKindView.local,
    id: 'workspace-a',
    displayName: '个人密码库',
    fileName: 'workspace.kdbx',
    directory: '/synthetic',
    kdbxMinor: 1,
    readOnly: false,
    canRevealInFileManager: true,
  );
  api
    ..recent = [vault]
    ..startup = vault.id
    ..phase = AccessPhase.unlocked;
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('keeva/ui/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  const platform = PlatformChannel();
  final host = EffectHost(
    platform,
    observeSystemEvents: true,
    observeFileDrops: false,
    attachUiFn: api.uiHub.attach,
    detachUiFn: api.uiHub.detach,
  );
  addTearDown(host.dispose);
  final boundary = GlobalKey();
  final theme = keevaTheme(
    brightness: Brightness.light,
    style: KColorStyle.ocean,
    surfaceMaterial: KSurfaceMaterial.liquid,
    iconPack: KIconPack.mingcute,
    fontFamily: kBundledLatinFontFamily,
    fontFamilyFallback: const [kBundledFontFamily, 'ShotHan'],
    platform: TargetPlatform.macOS,
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: AppSettingsPage(host: host, platform: platform),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return boundary;
}

void main() {
  final api = _UpdateShotApi();
  RustLib.initMock(api: api);

  setUpAll(() {
    if (destination.isEmpty) throw StateError('请用 make shots 运行');
    Directory(destination).createSync(recursive: true);
  });

  setUp(() {
    api.resetCredentials();
    api.autoCheckUpdates = true;
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.upToDate,
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      showBanner: false,
    );
  });

  testWidgets('关于设置截图（最新 / 检查中 / 可用 / 下载中 / 错误）', (tester) async {
    await tester.runAsync(
      () => loadShotFonts(
        includeMenlo: true,
        includeBundledLatin: true,
        includeBundledHan: true,
      ),
    );
    final release = _shotRelease();

    // 1. upToDate
    var boundary = await _mountAboutShot(tester, api);
    await selectSettingsCategory(tester, 'about');
    await capture(tester, boundary, 'settings-about', prefix: 'update-');

    // 1b. checking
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await capture(tester, boundary, 'settings-checking', prefix: 'update-');

    // 2. available (with notes)
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.available,
      available: release,
      downloadedBytes: BigInt.zero,
      totalBytes: release.fileSize,
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    await capture(tester, boundary, 'settings-available', prefix: 'update-');

    // 2b. available (empty notes)
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.available,
      available: UpdateReleaseView(
        version: '1.1.2',
        buildNumber: BigInt.from(5),
        publishedAt: '2026-12-26T10:00:00Z',
        releaseUrl: 'https://github.com/iamdennisme/keeva/releases/tag/v1.1.2',
        notes: '',
        fileSize: BigInt.from(23173529),
      ),
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.from(23173529),
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    await capture(
      tester,
      boundary,
      'settings-available-empty',
      prefix: 'update-',
    );

    // 3. downloading
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.downloading,
      available: release,
      downloadedBytes: BigInt.from(11 * 1024 * 1024),
      totalBytes: release.fileSize,
      showBanner: true,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    await capture(tester, boundary, 'settings-downloading', prefix: 'update-');

    // 4. error
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.error,
      error: UpdateErrorView.signatureInvalid,
      downloadedBytes: BigInt.zero,
      totalBytes: BigInt.zero,
      showBanner: false,
    );
    api.uiHub.bump(update: true);
    await tester.pumpAndSettle();
    await capture(tester, boundary, 'settings-error', prefix: 'update-');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('主窗口非阻塞更新横幅截图', (tester) async {
    await tester.runAsync(loadFonts);
    final release = _shotRelease();
    api.updateState = UpdateStateView(
      currentVersion: '1.1.1',
      currentBuild: BigInt.from(4),
      phase: UpdatePhaseView.available,
      available: release,
      downloadedBytes: BigInt.zero,
      totalBytes: release.fileSize,
      showBanner: true,
    );
    final boundary = await mountWorkspace(
      tester,
      api,
      theme: appearance(Brightness.light, false, KColorStyle.ocean),
      size: const Size(1120, 760),
    );
    await tester.pumpAndSettle();
    await capture(tester, boundary, 'banner-available', prefix: 'update-');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
