import 'dart:async';

import 'package:keeva/src/rust/api/remote.dart';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/diagnostics_settings.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/diagnostics.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/library_settings_harness.dart';
import 'support/workspace_harness.dart';
import 'support/l10n_test_helper.dart';

class _Api extends AccessFixture {
  bool enabled = false, persist = true, exportInProgress = false;
  bool? hasLogs = false;
  bool? canExport;
  bool? canClear;
  int clears = 0, exports = 0;
  DiagnosticClearErrorView? clearError;
  DiagnosticExportErrorView? exportError;
  DiagnosticExportOutcomeView? exportOutcome;
  Completer<bool>? toggleGate;
  final toggles = <bool>[];

  @override
  Future<DiagnosticStatusView> crateApiDiagnosticsDiagnosticStatus() async =>
      DiagnosticStatusView(
        enabled: enabled,
        hasLogs: hasLogs,
        clearing: false,
        exportInProgress: exportInProgress,
        canExport: canExport ?? (hasLogs != false),
        canClear: canClear ?? (hasLogs != false),
        lastExport: exportOutcome,
      );

  @override
  Future<bool> crateApiDiagnosticsSetDiagnosticLoggingEnabled({
    required bool enabled,
  }) async {
    toggles.add(enabled);
    if (toggleGate case final gate?) return gate.future;
    if (persist) this.enabled = enabled;
    return persist;
  }

  @override
  Future<void> crateApiDiagnosticsClearDiagnosticLogs() async {
    clears++;
    if (clearError case final failure?) throw failure;
    hasLogs = false;
  }

  @override
  Future<void> crateApiDiagnosticsExportDiagnosticLogs() async {
    exports++;
    if (exportError case final failure?) throw failure;
  }
}

class _Picker extends PlatformChannel {
  const _Picker();
}

void main() {
  final api = _Api();
  RustLib.initMock(api: api);
  late _Picker platform;
  late EffectHost host;

  setUp(() {
    api
      ..enabled = false
      ..exportInProgress = false
      ..hasLogs = false
      ..canExport = null
      ..canClear = null
      ..persist = true
      ..clearError = null
      ..exportError = null
      ..exportOutcome = null
      ..exports = 0
      ..clears = 0
      ..toggles.clear();
  });

  Future<void> open(WidgetTester tester, AccessPhase phase) async {
    api.target = phase == AccessPhase.welcome
        ? null
        : const VaultSummary(
            sourceKind: VaultSourceKindView.local,
            id: 'synthetic',
            displayName: '合成密码库',
            fileName: 'synthetic.kdbx',
            directory: '',
            readOnly: false,
            canRevealInFileManager: false,
          );
    api.phase = phase;
    platform = _Picker();
    host = EffectHost(platform, observeSystemEvents: false);
    addTearDown(host.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(brightness: Brightness.light),
        home: AppSettingsPage(host: host),
      ),
    );
    await tapSettings(tester, 'settings-category-advanced');
  }

  KSwitchRow toggle(WidgetTester tester) =>
      tester.widget(settingsKey('diagnostics-enabled'));

  void expectLogActions(WidgetTester tester, {required bool enabled}) {
    for (final action in ['diagnostics-export', 'diagnostics-clear']) {
      expect(
        tester.widget<KButton>(settingsKey(action)).onPressed != null,
        enabled,
        reason: action,
      );
    }
  }

  void expectNoLogActions(WidgetTester tester) {
    for (final action in ['diagnostics-export', 'diagnostics-clear']) {
      expect(settingsKey(action), findsNothing, reason: action);
    }
  }

  for (final phase in [AccessPhase.welcome, AccessPhase.unlocked]) {
    testWidgets('$phase allows changing recording when logs are empty', (
      tester,
    ) async {
      await open(tester, phase);
      expect(toggle(tester).value, isFalse);
      expectNoLogActions(tester);
      await tapSettings(tester, 'diagnostics-enabled');
      expect(api.toggles, [true]);
      expect(toggle(tester).value, isTrue);
      expectNoLogActions(tester);
    });
  }

  testWidgets('locked hides advanced diagnostics category and shows notice', (
    tester,
  ) async {
    api.phase = AccessPhase.locked;
    api.target = const VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: 'synthetic',
      displayName: '合成密码库',
      fileName: 'synthetic.kdbx',
      directory: '',
      readOnly: false,
      canRevealInFileManager: false,
    );
    platform = _Picker();
    host = EffectHost(platform, observeSystemEvents: false);
    addTearDown(host.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(brightness: Brightness.light),
        home: AppSettingsPage(host: host),
      ),
    );
    await tester.pumpAndSettle();
    expect(settingsKey('settings-category-advanced'), findsNothing);
    expect(settingsKey('settings-locked-notice'), findsOneWidget);
  });

  testWidgets('unreadable retained logs allow retry and confirmed clear', (
    tester,
  ) async {
    api.hasLogs = null;
    await open(tester, AccessPhase.unlocked);
    expect(find.text('无法读取日志状态'), findsOneWidget);
    expectLogActions(tester, enabled: true);
    api.exportError = const DiagnosticExportErrorView.file(
      FileErrorView.permissionDenied,
    );
    await tapSettings(tester, 'diagnostics-export');
    expect(api.exports, 1);
    expect(find.textContaining('权限'), findsOneWidget);
    expectLogActions(tester, enabled: true);
    await tapSettings(tester, 'diagnostics-clear');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(api.clears, 0);
  });

  testWidgets('failed toggle retains the persisted setting and allows retry', (
    tester,
  ) async {
    api.persist = false;
    await open(tester, AccessPhase.unlocked);
    await tapSettings(tester, 'diagnostics-enabled');
    expect(api.toggles, [true]);
    expect(toggle(tester).value, isFalse);
    expect(toggle(tester).onChanged, isNotNull);
    expect(find.text('无法更新记录日志开关，请稍后重试'), findsOneWidget);
  });

  testWidgets('turn off recording, export, and cancel without losing logs', (
    tester,
  ) async {
    api
      ..enabled = true
      ..hasLogs = true;
    await open(tester, AccessPhase.unlocked);
    await tapSettings(tester, 'diagnostics-enabled');
    expect(api.toggles, [false]);
    expectLogActions(tester, enabled: true);
    await tester.ensureVisible(settingsKey('diagnostics-export'));
    await tester.pumpAndSettle();
    await tester.tap(settingsKey('diagnostics-export'));
    await tester.pumpAndSettle();
    expect(api.exports, 1);
    final settings = tester.state<AppSettingsPageState>(
      find.byType(AppSettingsPage),
    );
    expect(settings.canRequestClose, isTrue);
    expectLogActions(tester, enabled: true);
    expect(toggle(tester).value, isFalse);
    expect(find.textContaining('已取消'), findsNothing);
  });

  testWidgets('导出与清除按钮直接服从 Core canExport/canClear 投影', (tester) async {
    api
      ..enabled = true
      ..hasLogs = true
      ..canExport = false
      ..canClear = true;
    await open(tester, AccessPhase.unlocked);
    expect(
      tester.widget<KButton>(settingsKey('diagnostics-export')).onPressed,
      isNull,
    );
    expect(
      tester.widget<KButton>(settingsKey('diagnostics-clear')).onPressed,
      isNotNull,
    );
  });

  for (final (outcome, feedback) in [
    (
      const DiagnosticExportOutcomeView.failed(
        DiagnosticExportErrorView.file(FileErrorView.alreadyExists),
      ),
      '已存在',
    ),
    (
      const DiagnosticExportOutcomeView.failed(
        DiagnosticExportErrorView.file(FileErrorView.permissionDenied),
      ),
      '权限',
    ),
    (const DiagnosticExportOutcomeView.outcomeUncertain(), '请检查'),
    (const DiagnosticExportOutcomeView.succeeded(), '已导出'),
  ]) {
    testWidgets('export receipt $outcome leaves retained logs available', (
      tester,
    ) async {
      api.hasLogs = true;
      await open(tester, AccessPhase.welcome);
      await tester.ensureVisible(settingsKey('diagnostics-export'));
      await tester.pumpAndSettle();
      api.exportOutcome = outcome;
      await tester.tap(settingsKey('diagnostics-export'));
      await tester.pumpAndSettle();
      expect(api.exports, 1);
      expectLogActions(tester, enabled: true);
      final toast = tester.widget<KStatusToast>(find.byType(KStatusToast));
      expect(find.textContaining(feedback), findsOneWidget);
      final expectError = outcome is! DiagnosticExportOutcomeView_Succeeded;
      expect(toast.tone, expectError ? KToastTone.error : KToastTone.success);
    });
  }

  testWidgets(
    'export in progress suppresses premature indeterminate error toast',
    (tester) async {
      api.hasLogs = true;
      await open(tester, AccessPhase.welcome);
      await tester.ensureVisible(settingsKey('diagnostics-export'));
      await tester.pumpAndSettle();
      api
        ..exportInProgress = true
        ..exportOutcome = null;
      await tester.tap(settingsKey('diagnostics-export'));
      await tester.pump();
      await tester.pump();
      expect(api.exports, 1);
      expect(find.byType(KStatusToast), findsNothing);
      expect(
        tester.widget<KButton>(settingsKey('diagnostics-export')).busy,
        isTrue,
      );
    },
  );

  testWidgets('cancelled export clears busy state without toast', (
    tester,
  ) async {
    api.hasLogs = true;
    await open(tester, AccessPhase.welcome);
    await tester.ensureVisible(settingsKey('diagnostics-export'));
    await tester.pumpAndSettle();
    api
      ..exportInProgress = false
      ..exportOutcome = const DiagnosticExportOutcomeView.cancelled();
    await tester.tap(settingsKey('diagnostics-export'));
    await tester.pumpAndSettle();
    expect(api.exports, 1);
    expect(find.byType(KStatusToast), findsNothing);
    expect(
      tester.widget<KButton>(settingsKey('diagnostics-export')).busy,
      isFalse,
    );
  });

  testWidgets('succeeded export clears busy state and shows success toast', (
    tester,
  ) async {
    api.hasLogs = true;
    await open(tester, AccessPhase.welcome);
    await tester.ensureVisible(settingsKey('diagnostics-export'));
    await tester.pumpAndSettle();
    api
      ..exportInProgress = false
      ..exportOutcome = const DiagnosticExportOutcomeView.succeeded();
    await tester.tap(settingsKey('diagnostics-export'));
    await tester.pumpAndSettle();
    expect(api.exports, 1);
    expect(
      tester.widget<KButton>(settingsKey('diagnostics-export')).busy,
      isFalse,
    );
    expect(find.text('已导出诊断日志'), findsOneWidget);
    expect(
      tester.widget<KStatusToast>(find.byType(KStatusToast)).tone,
      KToastTone.success,
    );
  });

  testWidgets('clear starts on cancel; Enter and Escape preserve the logs', (
    tester,
  ) async {
    api.hasLogs = true;
    await open(tester, AccessPhase.unlocked);
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.escape]) {
      await tapSettings(tester, 'diagnostics-clear');
      expect(find.byType(KConfirmation), findsOneWidget);
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(find.byType(KConfirmation), findsNothing);
      expect(api.clears, 0);
      expectLogActions(tester, enabled: true);
    }
  });

  testWidgets(
    'phone lock closes the confirmation and allows reopening diagnostics',
    (tester) async {
      api.hasLogs = true;
      await mountWorkspace(tester, api, size: const Size(390, 844));
      await tapWorkspace(tester, 'workspace-drawer');
      await tapWorkspace(tester, 'workspace-settings');
      await tapSettings(tester, 'settings-category-advanced');
      await tapSettings(tester, 'diagnostics-clear');
      api.phase = AccessPhase.locked;
      api.uiHub.bumpAll();
      await tester.pumpAndSettle();
      expect(find.byType(KConfirmation), findsNothing);
      expect(api.clears, 0);
      await tapSettings(tester, 'app-settings');
      expect(settingsKey('settings-category-advanced'), findsNothing);
      expect(settingsKey('settings-locked-notice'), findsOneWidget);
    },
  );

  for (final failure in [false, true]) {
    testWidgets(
      'confirmed clear refreshes retained rows after failure=$failure',
      (tester) async {
        api
          ..enabled = true
          ..hasLogs = true;
        if (failure) api.clearError = DiagnosticClearErrorView.io;
        await open(tester, AccessPhase.unlocked);
        await tapSettings(tester, 'diagnostics-clear');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(api.clears, 1);
        if (failure) {
          expectLogActions(tester, enabled: true);
          expect(find.text('未能清除全部诊断日志，部分文件可能已删除，请稍后重试'), findsOneWidget);
        } else {
          expectNoLogActions(tester);
          expect(find.text('暂无日志'), findsNothing);
        }
        expect(toggle(tester).value, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        if (failure) {
          expect(find.byType(KConfirmation), findsOneWidget);
        } else {
          expect(api.toggles, [false]);
        }
      },
    );
  }

  testWidgets('诊断日志合并为单一诊断日志分组并使用 SettingsActionRow 与错误反馈色', (tester) async {
    api.hasLogs = true;
    await open(tester, AccessPhase.unlocked);
    expect(find.text('诊断日志'), findsOneWidget);
    expect(find.text('本地记录'), findsNothing);
    expect(find.text('已保留的日志'), findsNothing);
    expect(find.text('诊断日志仅存本机，不含密码与路径。'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsSection).last,
        matching: find.byType(SettingsActionRow),
      ),
      findsNothing,
    );
    expect(find.byType(SettingsActionRow), findsOneWidget);

    final exportBtn = tester.widget<KButton>(settingsKey('diagnostics-export'));
    final clearBtn = tester.widget<KButton>(settingsKey('diagnostics-clear'));
    expect(exportBtn.label, '导出…');
    expect(exportBtn.kind, KButtonKind.neutral);
    expect(exportBtn.capsule, isTrue);
    expect(clearBtn.label, '清除');
    expect(clearBtn.kind, KButtonKind.danger);
    expect(clearBtn.capsule, isTrue);

    api.persist = false;
    await tapSettings(tester, 'diagnostics-enabled');
    final toggleError = find.text('无法更新记录日志开关，请稍后重试');
    expect(toggleError, findsOneWidget);
    expect(
      tester.widget<KStatusToast>(find.byType(KStatusToast)).tone,
      KToastTone.error,
    );

    api.clearError = DiagnosticClearErrorView.io;
    await tapSettings(tester, 'diagnostics-clear');
    await tester.tap(
      find.descendant(
        of: find.byType(KConfirmation),
        matching: find.text('清除日志'),
      ),
    );
    await tester.pumpAndSettle();
    final clearError = find.text('未能清除全部诊断日志，部分文件可能已删除，请稍后重试');
    expect(clearError, findsOneWidget);
    expect(
      tester.widget<KStatusToast>(find.byType(KStatusToast)).tone,
      KToastTone.error,
    );
  });

  testWidgets('DiagnosticsSettings 在忙碌期间卸载不触发 locked-tree setState', (t) async {
    final host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
    );
    addTearDown(host.dispose);
    final gate = Completer<bool>();
    api.toggleGate = gate;
    addTearDown(() => api.toggleGate = null);
    final busyEvents = <bool>[];

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(brightness: Brightness.light),
        home: Scaffold(
          body: DiagnosticsSettings(host: host, onBusyChanged: busyEvents.add),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('diagnostics-enabled')));
    await t.pump();
    expect(busyEvents, [true]);

    await t.pumpWidget(const SizedBox.shrink());
    expect(t.takeException(), isNull);
    await t.pump();
    expect(busyEvents, [true, false]);

    gate.complete(true);
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
