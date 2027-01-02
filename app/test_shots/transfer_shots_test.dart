import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/src/rust/api/workspace_transfer.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/transfer_fixture.dart';
import '../test/support/workspace_harness.dart';
import 'settings_harness.dart';
import 'workspace_shots_test.dart' show capture, destination, loadFonts;

Future<void> _enterShotText(
  WidgetTester tester,
  String keyName,
  String value,
) async {
  final editable = find.descendant(
    of: workspaceKey(keyName),
    matching: find.byType(EditableText),
  );
  await tester.ensureVisible(editable);
  await tester.enterText(editable, value);
  await tester.pumpAndSettle();
}

void main() {
  final api = TransferFixture();
  RustLib.initMock(api: api);

  setUpAll(() {
    if (destination.isEmpty) throw StateError('请用 make shots 运行');
    Directory(destination).createSync(recursive: true);
  });

  setUp(api.resetTransfer);

  testWidgets('设置子页状态：未保存草稿、只读单横幅与误选 KDBX 报错', (tester) async {
    await tester.runAsync(loadFonts);

    api.importBlockOverride = ImportBlockReasonView.unsavedEntryDraft;
    var boundary = await mountSettingsShot(tester, api);
    await selectSettingsCategory(tester, 'transfer');
    expect(find.text('请先保存或放弃当前草稿'), findsOneWidget);
    await capture(tester, boundary, 'unsaved-draft', prefix: 'transfer-');

    api.resetTransfer();
    boundary = await mountSettingsShot(tester, api);
    api.setReadOnly(true);
    await tester.pumpAndSettle();
    await selectSettingsCategory(tester, 'transfer');
    expect(workspaceKey('transfer-import-notice'), findsOneWidget);
    expect(find.byType(KNotice), findsOneWidget);
    await capture(tester, boundary, 'readonly', prefix: 'transfer-');

    api.resetTransfer();
    boundary = await mountSettingsShot(tester, api);
    await selectSettingsCategory(tester, 'transfer');
    api.nextPickOutcome = const ImportPickOutcomeView.failed(
      error: TransferFailureView.transfer(
        TransferErrorView.kdbxFileUseVaultOpen,
      ),
    );
    await tapWorkspace(tester, 'transfer-import-pick');
    expect(find.text('KDBX 文件请直接从「密码库」打开'), findsOneWidget);
    await capture(tester, boundary, 'kdbx-error', prefix: 'transfer-');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final (name, brightness, highContrast) in const [
    ('csv-light', Brightness.light, false),
    ('csv-dark', Brightness.dark, false),
    ('csv-hc-light', Brightness.light, true),
    ('csv-hc-dark', Brightness.dark, true),
  ]) {
    testWidgets('桌面导入条目弹窗 / $name', (tester) async {
      await tester.runAsync(loadFonts);
      api.useChromeCsvPreset();
      final boundary = await mountSettingsShot(
        tester,
        api,
        brightness: brightness,
        highContrast: highContrast,
      );
      await selectSettingsCategory(tester, 'transfer');
      await tapWorkspace(tester, 'transfer-import-pick');
      expect(workspaceKey('transfer-import-dialog'), findsOneWidget);
      await capture(tester, boundary, name, prefix: 'transfer-');
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  testWidgets('桌面导入条目弹窗：异常明细展开', (tester) async {
    await tester.runAsync(loadFonts);
    api.useChromeCsvPreset();
    final boundary = await mountSettingsShot(tester, api);
    await selectSettingsCategory(tester, 'transfer');
    await tapWorkspace(tester, 'transfer-import-pick');
    await tapWorkspace(tester, 'transfer-anomalies-toggle');
    expect(find.text('第 19 行 · 「标题」「用户名」「密码」均为空，已跳过'), findsOneWidget);
    await capture(
      tester,
      boundary,
      'csv-anomalies-expanded',
      prefix: 'transfer-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('桌面导入条目弹窗：11 槽位 1pux 限高滚动与常驻选项', (tester) async {
    await tester.runAsync(loadFonts);
    api.useOnePassword1PuxPreset();
    final boundary = await mountSettingsShot(tester, api);
    await selectSettingsCategory(tester, 'transfer');
    await tapWorkspace(tester, 'transfer-import-pick');
    expect(workspaceKey('transfer-dest-trigger'), findsOneWidget);
    expect(workspaceKey('transfer-group-name-input'), findsOneWidget);
    expect(workspaceKey('transfer-skip-duplicates'), findsOneWidget);
    expect(find.text('共 93 条 · 7 个附件'), findsOneWidget);
    await capture(tester, boundary, '1pux-11slots-light', prefix: 'transfer-');
    await tester.ensureVisible(workspaceKey('transfer-slot-row-10'));
    await tester.pumpAndSettle();
    await capture(
      tester,
      boundary,
      '1pux-unimportable-scrolled-light',
      prefix: 'transfer-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('最小窗口 130% 字号导入条目弹窗', (tester) async {
    await tester.runAsync(loadFonts);
    api.useChromeCsvPreset();
    final boundary = await mountSettingsShot(
      tester,
      api,
      size: minimumSettingsWindowSize,
      textScale: 1.3,
    );
    await selectSettingsCategory(tester, 'transfer');
    await tapWorkspace(tester, 'transfer-import-pick');
    expect(workspaceKey('transfer-import-dialog'), findsOneWidget);
    await capture(
      tester,
      boundary,
      'minimum-text130-import',
      prefix: 'transfer-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('移动端 130% 字号导入条目底部抽屉', (tester) async {
    await tester.runAsync(loadFonts);
    api.useChromeCsvPreset();
    final boundary = await mountSettingsShot(
      tester,
      api,
      mobile: true,
      size: const Size(390, 844),
      textScale: 1.3,
    );
    await selectSettingsCategory(tester, 'transfer');
    await tapWorkspace(tester, 'transfer-import-pick');
    expect(workspaceKey('transfer-import-dialog'), findsOneWidget);
    await capture(tester, boundary, 'mobile-import-sheet', prefix: 'transfer-');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('移动端 130% 字号明文 CSV 导出底部抽屉', (tester) async {
    await tester.runAsync(loadFonts);
    api.csvExportAudit = TransferFixture.lossyExportAudit();
    final boundary = await mountSettingsShot(
      tester,
      api,
      mobile: true,
      size: const Size(390, 844),
      textScale: 1.3,
    );
    await selectSettingsCategory(tester, 'transfer');
    await tapWorkspace(tester, 'transfer-export-csv');
    expect(workspaceKey('transfer-csv-dialog'), findsOneWidget);
    await capture(
      tester,
      boundary,
      'mobile-csv-export-sheet',
      prefix: 'transfer-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('桌面导出明文 CSV 弹窗：损耗警告浅色', (tester) async {
    await tester.runAsync(loadFonts);
    api.csvExportAudit = TransferFixture.lossyExportAudit();
    final boundary = await mountSettingsShot(tester, api);
    await selectSettingsCategory(tester, 'transfer');
    await tapWorkspace(tester, 'transfer-export-csv');
    expect(workspaceKey('transfer-csv-dialog'), findsOneWidget);
    await capture(
      tester,
      boundary,
      'csv-export-lossy-light',
      prefix: 'transfer-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('桌面导出明文 CSV 弹窗：主密码错误深色', (tester) async {
    await tester.runAsync(loadFonts);
    api.csvExportAudit = TransferFixture.lossyExportAudit();
    final boundary = await mountSettingsShot(
      tester,
      api,
      brightness: Brightness.dark,
    );
    await selectSettingsCategory(tester, 'transfer');
    await tapWorkspace(tester, 'transfer-export-csv');
    await _enterShotText(tester, 'transfer-csv-password', 'wrong-synthetic-pw');
    await tapWorkspace(tester, 'transfer-csv-submit');
    expect(find.text('主密码不正确'), findsOneWidget);
    await capture(
      tester,
      boundary,
      'csv-export-wrong-pw-dark',
      prefix: 'transfer-',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
