import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/diagnostics.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/credentials_fixture.dart';
import '../test/support/workspace_harness.dart';
import 'settings_harness.dart';
import 'workspace_shots_test.dart'
    show appearance, capture, destination, loadFonts;

class _SettingsShotApi extends CredentialsFixture {
  bool hasLogs = true;
  AutofillPairingView? pending;
  List<ConnectionSummaryView> connections = const [];

  @override
  List<ConnectionSummaryView> crateApiRemoteListConnections() => connections;

  @override
  AutofillView crateApiAutofillAutofillView() => AutofillView(
    enabled: true,
    listening: true,
    busy: false,
    clientIds: const ['client01-synthetic'],
    pairing: pending,
  );

  @override
  Future<DiagnosticStatusView> crateApiDiagnosticsDiagnosticStatus() async =>
      DiagnosticStatusView(
        enabled: false,
        hasLogs: hasLogs,
        clearing: false,
        exportInProgress: false,
        canExport: hasLogs,
        canClear: hasLogs,
      );
}

void main() {
  final api = _SettingsShotApi();
  RustLib.initMock(api: api);
  setUpAll(() {
    if (destination.isEmpty) throw StateError('请用 make shots 运行');
    Directory(destination).createSync(recursive: true);
  });
  setUp(() {
    api.resetCredentials();
    api.hasLogs = true;
    api.pending = null;
    api.connections = const [];
  });

  for (final (name, size, textScale, mobile) in const [
    ('desktop', settingsWindowSize, 1.0, false),
    ('minimum-text130', minimumSettingsWindowSize, 1.3, false),
    ('phone', Size(390, 844), 1.3, true),
  ]) {
    testWidgets(
      '设置分类 / $name',
      (tester) async {
        await tester.runAsync(loadFonts);
        final boundary = await mountSettingsShot(
          tester,
          api,
          size: size,
          mobile: mobile,
          textScale: textScale,
        );
        if (mobile) {
          await capture(tester, boundary, 'phone', prefix: 'settings-');
        }
        for (final category in [
          'appearance',
          'security',
          if (!mobile) 'autofill',
          'advanced',
          'general',
          'credentials',
          'transfer',
        ]) {
          if (category == 'credentials') {
            api.validationIssueOverride = DraftSaveIssueView.emptyCredential;
          }
          await selectSettingsCategory(tester, category);
          await capture(
            tester,
            boundary,
            '$name-$category',
            prefix: 'settings-',
          );
          if (category == 'credentials') {
            api.validationIssueOverride = null;
          }
        }
      },
      variant: TargetPlatformVariant.only(
        mobile ? TargetPlatform.android : TargetPlatform.macOS,
      ),
    );
  }

  testWidgets('桌面首次浏览器连接授权', (tester) async {
    await tester.runAsync(loadFonts);
    api.pending = const AutofillPairingView(
      id: 'synthetic:c3ludGhldGlj#A1B2-C3D4',
    );
    final boundary = await mountWorkspace(
      tester,
      api,
      theme: appearance(Brightness.light, false, KColorStyle.ocean),
      size: minimumSettingsWindowSize,
      textScale: 1.3,
    );
    expect(find.text('允许浏览器扩展连接？'), findsOneWidget);
    await capture(
      tester,
      boundary,
      'browser-authorization',
      prefix: 'settings-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('设置平板侧栏', (tester) async {
    await tester.runAsync(loadFonts);
    final boundary = await mountSettingsShot(
      tester,
      api,
      mobile: true,
      size: const Size(768, 1024),
      brightness: Brightness.dark,
      style: KColorStyle.violet,
    );
    await selectSettingsCategory(tester, 'security');
    await capture(tester, boundary, 'tablet-sidebar', prefix: 'settings-');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('桌面设置的密码库和设备状态', (tester) async {
    await tester.runAsync(loadFonts);
    for (final (name, phase, biometric) in const [
      ('no-vault', AccessPhase.welcome, true),
      ('locked', AccessPhase.locked, true),
      ('no-biometric', AccessPhase.unlocked, false),
    ]) {
      final boundary = await mountSettingsShot(
        tester,
        api,
        phase: phase,
        biometricAvailable: biometric,
      );
      if (phase == AccessPhase.locked) {
        expect(workspaceKey('settings-category-security'), findsNothing);
        expect(workspaceKey('settings-locked-notice'), findsOneWidget);
      } else {
        await selectSettingsCategory(tester, 'security');
      }
      await capture(
        tester,
        boundary,
        'desktop-security-$name',
        prefix: 'settings-',
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('无库诊断空态与清除确认', (tester) async {
    await tester.runAsync(loadFonts);
    api.hasLogs = false;
    var boundary = await mountSettingsShot(
      tester,
      api,
      phase: AccessPhase.welcome,
    );
    await selectSettingsCategory(tester, 'advanced');
    await capture(tester, boundary, 'diagnostics-empty', prefix: 'settings-');
    api.hasLogs = true;
    boundary = await mountSettingsShot(
      tester,
      api,
      phase: AccessPhase.unlocked,
    );
    await selectSettingsCategory(tester, 'advanced');
    await tapWorkspace(tester, 'diagnostics-clear');
    await capture(tester, boundary, 'diagnostics-confirm', prefix: 'settings-');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('桌面设置配色和高对比', (tester) async {
    await tester.runAsync(loadFonts);
    for (final (name, brightness, style, highContrast) in const [
      ('ocean-light', Brightness.light, KColorStyle.ocean, false),
      ('ocean-dark', Brightness.dark, KColorStyle.ocean, false),
      ('violet-light', Brightness.light, KColorStyle.violet, false),
      ('violet-dark', Brightness.dark, KColorStyle.violet, false),
      ('emerald-light', Brightness.light, KColorStyle.emerald, false),
      ('terracotta-light', Brightness.light, KColorStyle.terracotta, false),
      ('amber-light', Brightness.light, KColorStyle.amber, false),
      ('berry-light', Brightness.light, KColorStyle.berry, false),
      ('hc-light', Brightness.light, KColorStyle.ocean, true),
      ('hc-dark', Brightness.dark, KColorStyle.ocean, true),
    ]) {
      final boundary = await mountSettingsShot(
        tester,
        api,
        brightness: brightness,
        style: style,
        highContrast: highContrast,
      );
      await capture(tester, boundary, 'wide-$name', prefix: 'settings-');
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('桌面两种材质和四个图标包预览', (tester) async {
    await tester.runAsync(loadFonts);
    for (final material in SurfaceMaterialView.values) {
      final boundary = await mountSettingsShot(tester, api, material: material);
      await tester.ensureVisible(
        workspaceKey('settings-material-${material.name}'),
      );
      await tester.pumpAndSettle();
      await capture(
        tester,
        boundary,
        'material-${material.name}',
        prefix: 'settings-',
      );
    }
    for (final pack in IconPackView.values) {
      final boundary = await mountSettingsShot(tester, api, pack: pack);
      await tester.ensureVisible(workspaceKey('settings-pack-${pack.name}'));
      await tester.pumpAndSettle();
      await capture(
        tester,
        boundary,
        'icons-${pack.name}',
        prefix: 'settings-',
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('存储删除关联密码库确认弹窗', (tester) async {
    await tester.runAsync(loadFonts);
    const cloudVault = VaultSummary(
      sourceKind: VaultSourceKindView.webDav,
      id: 'v-cloud',
      displayName: '团队共享库',
      fileName: 'team-shared.kdbx',
      directory: '/vaults',
      connectionId: 'dav-1',
      readOnly: false,
      canRevealInFileManager: false,
    );
    api.connections = const [
      ConnectionSummaryView(
        id: 'dav-1',
        kind: ConnectionKindView.webDav,
        displayName: '坚果云',
        subtitle: 'dav.jianguoyun.com',
        authExpired: false,
      ),
    ];
    final boundary = await mountSettingsShot(tester, api);
    api
      ..recent = const [cloudVault]
      ..startup = cloudVault.id
      ..target = cloudVault
      ..phase = AccessPhase.unlocked;
    api.uiHub.bumpAll();
    await tester.pumpAndSettle();
    await selectSettingsCategory(tester, 'storage');
    await tapWorkspace(tester, 'settings-storage-more-dav-1');
    await tapWorkspace(tester, 'settings-storage-delete-dav-1');
    expect(find.text('以下密码库将一并移除'), findsOneWidget);
    expect(find.text('不影响云端文件'), findsOneWidget);
    await capture(
      tester,
      boundary,
      'storage-delete-confirm',
      prefix: 'settings-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
