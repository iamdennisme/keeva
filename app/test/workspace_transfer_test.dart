import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/workspace_library_transfer.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/api/workspace_transfer.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/l10n_test_helper.dart';
import 'support/library_settings_harness.dart';
import 'support/transfer_fixture.dart';
import 'support/workspace_fixture.dart';
import 'support/workspace_harness.dart';

Finder _key(String name) => find.byKey(Key(name));

Future<void> _tapKey(WidgetTester tester, String name) async {
  final target = _key(name);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _pickSlotTarget(
  WidgetTester tester,
  int slotId,
  TargetSlotView target,
) async {
  await _tapKey(tester, 'transfer-slot-trigger-$slotId');
  final option = _key('transfer-slot-$slotId-opt-${target.name}');
  await tester.ensureVisible(option);
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}

Future<void> _enterInputText(
  WidgetTester tester,
  String keyName,
  String value,
) async {
  final editable = find.descendant(
    of: _key(keyName),
    matching: find.byType(EditableText),
  );
  await tester.ensureVisible(editable);
  await tester.enterText(editable, value);
  await tester.pumpAndSettle();
}

Future<void> _drainToasts(WidgetTester tester) async {
  await tester.pump(KDurations.errorToast);
  await tester.pumpAndSettle();
}

Future<int> _mountStandaloneTransfer(
  WidgetTester tester,
  TransferFixture api, {
  Size size = const Size(780, 580),
  bool compact = false,
  bool writable = true,
  SaveBlockKindView? saveBlock,
  VoidCallback? onRefresh,
}) async {
  var refreshes = 0;
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  final host = EffectHost(
    const PlatformChannel(),
    observeSystemEvents: false,
    observeFileDrops: false,
    attachUiFn: api.uiHub.attach,
    detachUiFn: api.uiHub.detach,
  );
  addTearDown(host.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: kTestSupportedLocales,
      locale: kTestLocaleZh,
      theme: keevaTheme(brightness: Brightness.light, highContrast: false),
      home: Scaffold(
        body: KFocusVisibility(
          child: SingleChildScrollView(
            child: WorkspaceLibraryTransfer(
              session: 'fixture-session',
              compact: compact,
              writable: writable,
              saveBlock: saveBlock,
              host: host,
              onRefresh: () {
                refreshes++;
                onRefresh?.call();
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return refreshes;
}

void main() {
  final api = TransferFixture();
  RustLib.initMock(api: api);

  setUp(api.resetTransfer);

  group('设置子页（导入与导出）克制展示与横幅去重', () {
    testWidgets('展示三行披露操作行并与同级设置首卡片顶边对齐，不含旧版说明书页脚', (tester) async {
      await mountLibrarySettings(tester, api, section: 'credentials');
      final credentialsTop = tester
          .getTopLeft(_key('library-credentials-change-password'))
          .dy;
      await _tapKey(tester, 'settings-category-transfer');

      expect(find.text('从文件导入'), findsOneWidget);
      expect(find.text('KDBX 副本'), findsOneWidget);
      expect(find.text('明文 CSV'), findsOneWidget);
      expect(_key('transfer-import-pick'), findsOneWidget);
      expect(_key('transfer-export-kdbx'), findsOneWidget);
      expect(_key('transfer-export-csv'), findsOneWidget);
      expect(
        tester.getTopLeft(_key('transfer-import-pick')).dy,
        credentialsTop,
      );

      expect(find.textContaining('支持 Bitwarden'), findsNothing);
      expect(find.textContaining('沿用当前加密凭据'), findsNothing);
      expect(_key('transfer-import-notice'), findsNothing);
    });

    testWidgets('只读密码库禁用导入但保持两项导出可用，仅由外层渲染单条只读横幅', (tester) async {
      await mountLibrarySettings(
        tester,
        api,
        section: 'transfer',
        readOnly: true,
      );

      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-import-pick'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-export-kdbx'))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-export-csv'))
            .onPressed,
        isNotNull,
      );
      expect(_key('transfer-import-notice'), findsOneWidget);
      expect(find.byType(KNotice), findsOneWidget);
    });

    testWidgets('保存冲突阻断时禁用导入且不叠放子页内部警告横幅', (tester) async {
      api.saveBlock = SaveBlockKindView.conflict;
      await mountLibrarySettings(tester, api, section: 'transfer');

      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-import-pick'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-export-kdbx'))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-export-csv'))
            .onPressed,
        isNotNull,
      );
      expect(_key('transfer-import-notice'), findsNothing);
      expect(find.byType(KNotice), findsOneWidget);
    });

    testWidgets('独立挂载只读或冲突态时内联与外层提示分工清晰', (tester) async {
      api.setReadOnly(true);
      await _mountStandaloneTransfer(tester, api, writable: false);
      expect(_key('transfer-import-notice'), findsOneWidget);
      expect(find.byType(KNotice), findsOneWidget);

      api.resetTransfer();
      api.saveBlock = SaveBlockKindView.externalModification;
      await _mountStandaloneTransfer(
        tester,
        api,
        writable: true,
        saveBlock: SaveBlockKindView.externalModification,
      );
      expect(_key('transfer-import-notice'), findsNothing);
      expect(find.byType(KNotice), findsNothing);
    });

    testWidgets('存在未保存草稿时禁用导入并在导入卡片下方提示先处理草稿', (tester) async {
      api.importBlockOverride = ImportBlockReasonView.unsavedEntryDraft;
      await mountLibrarySettings(tester, api, section: 'transfer');

      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-import-pick'))
            .onPressed,
        isNull,
      );
      expect(_key('transfer-import-notice'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('transfer-import-notice'),
          matching: find.text('请先保存或放弃当前草稿'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('误选 KDBX、加密导出文件、空文件或未知格式时展示对应克制提示', (tester) async {
      await mountLibrarySettings(tester, api, section: 'transfer');

      for (final (err, expectedCopy) in const [
        (TransferErrorView.kdbxFileUseVaultOpen, 'KDBX 文件请直接从「密码库」打开'),
        (TransferErrorView.encryptedExportUnsupported, '请先在原应用中导出未加密文件'),
        (TransferErrorView.emptySource, '文件中没有可导入的条目'),
        (TransferErrorView.unrecognizedFormat, '不支持此文件格式'),
      ]) {
        api.nextPickOutcome = ImportPickOutcomeView.failed(
          error: TransferFailureView.transfer(err),
        );
        await _tapKey(tester, 'transfer-import-pick');
        expect(_key('transfer-import-dialog'), findsNothing);
        expect(_key('transfer-import-notice'), findsOneWidget);
        expect(
          find.descendant(
            of: _key('transfer-import-notice'),
            matching: find.text(expectedCopy),
          ),
          findsOneWidget,
        );
      }
    });
  });

  group('导入条目弹窗交互', () {
    testWidgets('头部仅展示纯文件名并对敏感槽位样本掩码，支持单值一对一顶替与重置', (tester) async {
      api.useChromeCsvPreset();
      await mountLibrarySettings(tester, api, section: 'transfer');
      await _tapKey(tester, 'transfer-import-pick');

      final dialog = _key('transfer-import-dialog');
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('导入条目')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Chrome 密码.csv')),
        findsOneWidget,
      );
      expect(find.textContaining('· Chrome'), findsNothing);
      expect(
        find.descendant(
          of: _key('transfer-slot-row-3'),
          matching: find.text(TransferFixture.maskedSample),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('transfer-slot-row-4'),
          matching: find.text(TransferFixture.maskedSample),
        ),
        findsOneWidget,
      );
      expect(_key('transfer-import-reset'), findsNothing);

      // Remapping slot 5 (timeLastUsed) to username displaces slot 2 (username) -> ignore.
      await _pickSlotTarget(tester, 5, TargetSlotView.username);
      expect(
        find.descendant(
          of: _key('transfer-slot-trigger-5'),
          matching: find.text('用户名'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('transfer-slot-trigger-2'),
          matching: find.text('不导入'),
        ),
        findsOneWidget,
      );
      expect(_key('transfer-import-reset'), findsOneWidget);

      await _tapKey(tester, 'transfer-import-reset');
      expect(api.resetMappingCalls, 1);
      expect(_key('transfer-import-reset'), findsNothing);
      expect(
        find.descendant(
          of: _key('transfer-slot-trigger-2'),
          matching: find.text('用户名'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('transfer-slot-trigger-5'),
          matching: find.text('不导入'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('切换 CSV 首行表头更新列标签与条数，全设为不导入时提示未选择字段并置灰提交', (tester) async {
      api.useChromeCsvPreset();
      await mountLibrarySettings(tester, api, section: 'transfer');
      await _tapKey(tester, 'transfer-import-pick');

      expect(find.text('共 54 条'), findsOneWidget);
      expect(_key('transfer-import-csv-header'), findsOneWidget);

      await _tapKey(tester, 'transfer-import-csv-header');
      expect(api.csvHeaderCalls, [false]);
      for (var col = 1; col <= 6; col++) {
        expect(find.text('第 $col 列'), findsOneWidget);
      }
      expect(find.text('共 55 条'), findsOneWidget);

      for (final slotId in [0, 1, 2, 3, 4]) {
        await _pickSlotTarget(tester, slotId, TargetSlotView.ignore);
      }
      expect(find.text('未选择字段'), findsOneWidget);
      expect(
        tester.widget<KButton>(_key('transfer-import-submit')).onPressed,
        isNull,
      );
    });

    testWidgets('展开与收起字段异常明细、切换导入目标与跳过重复项', (tester) async {
      var refreshCalls = 0;
      api.useChromeCsvPreset();
      await _mountStandaloneTransfer(
        tester,
        api,
        onRefresh: () => refreshCalls++,
      );
      await _tapKey(tester, 'transfer-import-pick');

      expect(find.text('2 处字段异常'), findsOneWidget);
      expect(find.text('第 19 行 · 「标题」「用户名」「密码」均为空，已跳过'), findsNothing);
      final collapsedSkipRect = tester.getRect(
        _key('transfer-skip-duplicates'),
      );
      final collapsedSubmitRect = tester.getRect(
        _key('transfer-import-submit'),
      );
      expect(
        collapsedSkipRect.bottom,
        lessThan(collapsedSubmitRect.top),
        reason: '跳过重复项在 780x580 默认窗口中不得被底栏裁切',
      );
      await _tapKey(tester, 'transfer-anomalies-toggle');
      expect(find.text('第 19 行 · 「标题」「用户名」「密码」均为空，已跳过'), findsOneWidget);
      expect(find.text('第 27 行 · 「二次验证码」格式无效，已忽略该字段'), findsOneWidget);
      expect(
        tester.getRect(find.text('字段')).top,
        greaterThan(tester.getRect(_key('transfer-import-dialog')).top),
        reason: '展开字段异常时顶栏字段标题与首行表头开关不得滚出视野',
      );
      expect(
        tester.getRect(_key('transfer-skip-duplicates')).bottom,
        lessThan(tester.getRect(_key('transfer-import-submit')).top),
        reason: '展开字段异常时跳过重复项仍须完整露在底栏上方',
      );

      // Switch destination to existingHierarchy -> hides group name input.
      expect(_key('transfer-group-name-input'), findsOneWidget);
      await _tapKey(tester, 'transfer-dest-trigger');
      await _tapKey(tester, 'transfer-dest-existingHierarchy');
      expect(_key('transfer-group-name-input'), findsNothing);

      // Switch back to newGroup and customize group name.
      await _tapKey(tester, 'transfer-dest-trigger');
      await _tapKey(tester, 'transfer-dest-newGroup');
      expect(_key('transfer-group-name-input'), findsOneWidget);
      await _enterInputText(tester, 'transfer-group-name-input', '团队导入分组');

      // Toggle skip duplicates off -> count updates from 54 to 58.
      await _tapKey(tester, 'transfer-skip-duplicates');
      expect(find.text('共 58 条'), findsOneWidget);

      await _tapKey(tester, 'transfer-import-submit');
      expect(api.commitCalls.single.groupNameOverride, '团队导入分组');
      expect(_key('transfer-import-dialog'), findsNothing);
      expect(refreshCalls, 1);
      expect(find.text('已导入 58 条'), findsOneWidget);
      await _drainToasts(tester);
    });

    testWidgets('1Password .1pux 11 槽位在 780x580 下无溢出，展示静态无法导入、附件计数与常驻选项卡片', (
      tester,
    ) async {
      api.useOnePassword1PuxPreset();
      await mountLibrarySettings(
        tester,
        api,
        size: const Size(780, 580),
        section: 'transfer',
      );
      await _tapKey(tester, 'transfer-import-pick');

      expect(tester.takeException(), isNull);
      expect(_key('transfer-import-dialog'), findsOneWidget);
      expect(_key('transfer-import-csv-header'), findsNothing);
      expect(find.text('Personal.1pux'), findsOneWidget);
      expect(find.text('共 93 条 · 7 个附件'), findsOneWidget);

      final passkeyRow = _key('transfer-slot-row-10');
      expect(passkeyRow, findsOneWidget);
      expect(
        find.descendant(of: passkeyRow, matching: find.text('无法导入')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: passkeyRow, matching: find.text('原文件不含私钥 · 5 条')),
        findsOneWidget,
      );
      expect(_key('transfer-slot-trigger-10'), findsNothing);

      // Pinned options card remains mounted and unclipped beneath scrollable slots.
      expect(_key('transfer-dest-trigger'), findsOneWidget);
      expect(_key('transfer-group-name-input'), findsOneWidget);
      expect(_key('transfer-skip-duplicates'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('提交落盘冲突时在弹窗内展示错误且保留已调映射，重试成功后关窗并弹出完成提示', (tester) async {
      var refreshCalls = 0;
      api.useChromeCsvPreset();
      await _mountStandaloneTransfer(
        tester,
        api,
        onRefresh: () => refreshCalls++,
      );
      await _tapKey(tester, 'transfer-import-pick');

      await _pickSlotTarget(tester, 5, TargetSlotView.notes);
      expect(_key('transfer-import-reset'), findsOneWidget);

      api.nextCommitIssue = DraftSaveIssueView.conflict;
      await _tapKey(tester, 'transfer-import-submit');

      expect(_key('transfer-import-dialog'), findsOneWidget);
      expect(_key('transfer-import-error-notice'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('transfer-slot-trigger-5'),
          matching: find.text('备注'),
        ),
        findsOneWidget,
      );
      expect(refreshCalls, 0);

      await _tapKey(tester, 'transfer-import-submit');
      expect(_key('transfer-import-dialog'), findsNothing);
      expect(refreshCalls, 1);
      expect(find.text('已导入 54 条'), findsOneWidget);
      await _drainToasts(tester);
    });
  });

  group('密码库导出流程', () {
    testWidgets('KDBX 备份免输密码直接调用导出并提示已导出备份', (tester) async {
      await mountLibrarySettings(tester, api, section: 'transfer');

      await _tapKey(tester, 'transfer-export-kdbx');
      expect(_key('transfer-csv-dialog'), findsNothing);
      expect(api.exportCalls, hasLength(1));
      expect(api.exportCalls.single.format, ExportFormatView.kdbx);
      expect(api.exportCalls.single.hasCurrentPassword, isFalse);
      expect(find.text('已导出副本'), findsOneWidget);
      await _drainToasts(tester);
    });

    testWidgets('明文 CSV 导出展示损耗核对警告，拦截空密码与错误主密码，验证通过后关窗提示已导出 CSV', (
      tester,
    ) async {
      api.csvExportAudit = TransferFixture.lossyExportAudit();
      await mountLibrarySettings(tester, api, section: 'transfer');

      await _tapKey(tester, 'transfer-export-csv');
      expect(_key('transfer-csv-dialog'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('transfer-csv-warning-notice'),
          matching: find.text('所有密码将以明文保存，不含 4 个通行密钥、7 个附件与 11 项扩展字段。'),
        ),
        findsOneWidget,
      );

      // Empty password either disables submit or reports inline '主密码不正确' without closing.
      final submitButton = tester.widget<KButton>(_key('transfer-csv-submit'));
      if (submitButton.onPressed != null) {
        await _tapKey(tester, 'transfer-csv-submit');
        expect(_key('transfer-csv-dialog'), findsOneWidget);
        expect(find.text('主密码不正确'), findsOneWidget);
      }

      // Wrong password clears input, keeps modal open, and shows inline error.
      await _enterInputText(
        tester,
        'transfer-csv-password',
        'wrong-synthetic-pw',
      );
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(_key('transfer-csv-dialog'), findsOneWidget);
      await _tapKey(tester, 'transfer-csv-submit');
      expect(_key('transfer-csv-dialog'), findsOneWidget);
      expect(find.text('主密码不正确'), findsOneWidget);
      final pwEditable = find.descendant(
        of: _key('transfer-csv-password'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(pwEditable).controller.text, isEmpty);

      // Valid synthetic master password completes export and closes dialog.
      await _enterInputText(
        tester,
        'transfer-csv-password',
        TransferFixture.syntheticMasterPassword,
      );
      await _tapKey(tester, 'transfer-csv-submit');
      expect(_key('transfer-csv-dialog'), findsNothing);
      expect(api.exportCalls.last.format, ExportFormatView.csv);
      expect(api.exportCalls.last.passwordMatched, isTrue);
      expect(find.text('已导出 CSV'), findsOneWidget);
      await _drainToasts(tester);

      // Cancel restores keyboard focus to the CSV disclosure row.
      await _tapKey(tester, 'transfer-export-csv');
      expect(_key('transfer-csv-dialog'), findsOneWidget);
      expect(_key('transfer-csv-close'), findsOneWidget);
      await _tapKey(tester, 'transfer-csv-cancel');
      expect(_key('transfer-csv-dialog'), findsNothing);
      expect(
        tester
            .widget<SettingsDisclosureRow>(_key('transfer-export-csv'))
            .focusNode!
            .hasFocus,
        isTrue,
      );
    });
  });

  group('状态同步与极端视口回归', () {
    testWidgets('挂载忙碌状态不触发构建期 setState，后台清空暂存自动收起残留弹窗，取消失败回读后可正常关闭设置', (
      tester,
    ) async {
      api.idleImportPhaseOverride = const ImportPhaseView.saving();
      await mountLibrarySettings(tester, api, section: 'transfer');
      expect(tester.takeException(), isNull);
      final busySettings = tester.state<AppSettingsPageState>(
        find.byType(AppSettingsPage),
      );
      expect(busySettings.canRequestClose, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      api.resetTransfer();
      api.useChromeCsvPreset();
      await mountLibrarySettings(tester, api, section: 'transfer');
      await _tapKey(tester, 'transfer-import-pick');
      expect(_key('transfer-import-dialog'), findsOneWidget);

      api.crateApiWorkspaceTransferWorkspaceImportCancel(
        session: 'workspace-a',
      );
      await tester.pumpAndSettle();
      expect(_key('transfer-import-dialog'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      api.resetTransfer();
      api.useChromeCsvPreset();
      await mountLibrarySettings(tester, api, section: 'transfer');
      await _tapKey(tester, 'transfer-import-pick');
      api.nextCommitIssue = DraftSaveIssueView.readbackUnavailable;
      api.idleImportPhaseOverride = const ImportPhaseView.saving();
      await _tapKey(tester, 'transfer-import-submit');
      expect(_key('transfer-import-error-notice'), findsOneWidget);
      await _tapKey(tester, 'transfer-import-cancel');
      expect(_key('transfer-import-dialog'), findsNothing);
      final appSettings = tester.state<AppSettingsPageState>(
        find.byType(AppSettingsPage),
      );
      expect(appSettings.canRequestClose, isTrue);
    });

    testWidgets('移动端横屏加软键盘弹起时整窗降级滚动，无 RenderFlex 溢出且分组输入框可达', (tester) async {
      api.useChromeCsvPreset();
      await mountWorkspace(
        tester,
        api,
        size: const Size(568, 320),
        inputPlatform: TargetPlatform.android,
        textScale: 1.3,
      );
      await _tapKey(tester, 'workspace-drawer');
      await _tapKey(tester, 'workspace-settings');
      await _tapKey(tester, 'settings-category-transfer');
      await _tapKey(tester, 'transfer-import-pick');
      expect(_key('transfer-import-dialog'), findsOneWidget);
      expect(_key('transfer-import-close'), findsNothing);

      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(_key('transfer-group-name-input')).height,
        greaterThan(20),
      );
    });

    testWidgets('640x460 最小设置窗口 130% 字号下导入弹窗首行胶囊完整无裁切', (tester) async {
      api.useChromeCsvPreset();
      await mountLibrarySettings(
        tester,
        api,
        size: const Size(KWindow.settingsMinWidth, KWindow.settingsMinHeight),
        textScale: 1.3,
        section: 'transfer',
      );
      await _tapKey(tester, 'transfer-import-pick');
      expect(_key('transfer-import-dialog'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final row0Rect = tester.getRect(_key('transfer-slot-row-0'));
      final trigger0Rect = tester.getRect(_key('transfer-slot-trigger-0'));
      final cardRect = tester.getRect(
        find
            .ancestor(
              of: _key('transfer-slot-row-0'),
              matching: find.byType(SettingsRows),
            )
            .first,
      );
      expect(row0Rect.height, greaterThanOrEqualTo(KLayout.historyRowHeight));
      expect(trigger0Rect.bottom, lessThanOrEqualTo(cardRect.bottom));
    });

    testWidgets('从设置页提交导入后触发 VaultEntriesUpdated 刷新工作区条目列表与侧栏分组树', (
      tester,
    ) async {
      var importedCommitted = false;
      final importedEntry = browseEntry(
        id: 'imported-cf',
        title: 'Cloudflare 导入条目',
        username: 'ops@example.test',
        groupId: 'imported-group',
        groupName: TransferFixture.defaultImportGroupName,
        titleSection: 'C',
      );
      api.browseReply = (_) => importedCommitted
          ? workspacePage(
              entries: [...workspaceRows, importedEntry],
              totalEntries: workspaceRows.length + 1,
            )
          : workspacePage(
              entries: workspaceRows,
              totalEntries: workspaceRows.length,
            );
      addTearDown(() {
        api.browseReply = null;
        api.workspaceGroupsRoot = workspaceRoot;
      });

      await mountWorkspace(tester, api, size: const Size(1280, 800));
      expect(find.text('Cloudflare 导入条目'), findsNothing);

      await _tapKey(tester, 'workspace-settings');
      await _tapKey(tester, 'settings-category-transfer');
      api.useChromeCsvPreset();
      await _tapKey(tester, 'transfer-import-pick');

      importedCommitted = true;
      api.workspaceGroupsRoot = groupNode(
        id: workspaceRoot.id,
        name: workspaceRoot.name,
        entryCount: workspaceRoot.entryCount,
        removeMenu: workspaceRoot.removeMenu,
        children: [
          ...workspaceRoot.children,
          groupNode(
            id: 'imported-group',
            name: TransferFixture.defaultImportGroupName,
            entryCount: 1,
          ),
        ],
      );
      await _tapKey(tester, 'transfer-import-submit');
      expect(find.text('已导入 54 条'), findsOneWidget);
      await _drainToasts(tester);

      final appSettings = tester.state<AppSettingsPageState>(
        find.byType(AppSettingsPage),
      );
      await appSettings.leaveRoute();
      await tester.pumpAndSettle();

      expect(find.text('Cloudflare 导入条目'), findsOneWidget);
      expect(find.text(TransferFixture.defaultImportGroupName), findsOneWidget);
    });
  });
}
