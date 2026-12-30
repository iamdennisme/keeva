import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/main.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/close.dart';
import 'package:keeva/src/rust/api/menu.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/frb_generated.dart';

import 'support/access_fixture.dart';
import 'support/ui_push_fixture.dart';

class _SettingsFixture extends AccessFixture {
  late MenuContextView menuContext;
  Completer<QuickUnlockOutcomeView>? pending;

  @override
  MenuSnapshotView crateApiMenuMenuSnapshot({
    required MenuContextView context,
  }) {
    menuContext = context;
    return const MenuSnapshotView(items: []);
  }

  @override
  MenuResultView crateApiMenuMenuExecute({
    required String reference,
    required MenuContextView context,
  }) {
    menuContext = context;
    return MenuResultView(
      action: switch (reference) {
        'close-ref' => 'closeWindow',
        'vault-settings-ref' => 'vaultSettings',
        _ => null,
      },
      command: switch (reference) {
        'close-ref' => MenuItemActionView.closeWindow,
        'vault-settings-ref' => MenuItemActionView.vaultSettings,
        _ => null,
      },
    );
  }

  @override
  CloseReplyView crateApiCloseRequestClose({
    required String requestId,
    required CloseScopeView scope,
    bool? unsubmitted,
  }) => unsubmitted == true
      ? const CloseReplyView.confirm(canSave: false)
      : const CloseReplyView.allow();

  @override
  CloseReplyView crateApiCloseDecideClose({
    required String requestId,
    required CloseDecisionView decision,
  }) => decision == CloseDecisionView.discard
      ? const CloseReplyView.allow()
      : const CloseReplyView.cancel();

  @override
  Future<QuickUnlockOutcomeView> crateApiAccessSetQuickUnlock({
    required String id,
    required bool enabled,
    BigInt? nowMs,
  }) {
    pending = Completer<QuickUnlockOutcomeView>();
    return pending!.future;
  }
}

void main() {
  final api = _SettingsFixture();
  RustLib.initMock(api: api);

  late MockStreamHandlerEventSink events;

  Future<({List<MethodCall> calls, EffectHost host, FakeUiPushHub hub})>
  mountMain(
    WidgetTester t, {
    UiLaunchIntentView? initialIntent,
    Future<bool> Function(String? argument)? onOpenSettingsView,
    Future<void> Function()? onCloseSettingsView,
  }) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1120, 760);
    addTearDown(t.view.reset);

    const channel = MethodChannel('keeva/ui');
    const platform = PlatformChannel();
    final calls = <MethodCall>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      const EventChannel('keeva/ui/events'),
      MockStreamHandler.inline(
        onListen: (_, sink) {
          events = sink;
        },
      ),
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockStreamHandler(
        const EventChannel('keeva/ui/events'),
        null,
      );
    });
    final hub = FakeUiPushHub()..setPending(initialIntent: initialIntent);
    addTearDown(hub.reset);
    final host = EffectHost(
      platform,
      observeSystemEvents: false,
      attachUiFn: hub.attach,
      detachUiFn: hub.detach,
    );
    addTearDown(host.dispose);
    await t.pumpWidget(
      bindMainWindow(
        host,
        platform,
        onOpenSettingsView: onOpenSettingsView,
        onCloseSettingsView: onCloseSettingsView,
      ),
    );
    await t.pumpAndSettle();
    return (calls: calls, host: host, hub: hub);
  }

  setUp(() {
    api.phase = AccessPhase.welcome;
    api.target = null;
    api.pending = null;
    api.settingsLanguage = AppLanguageView.zhHans;
  });

  void unlockFixture() {
    api.phase = AccessPhase.unlocked;
    api.target = const VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: 'synthetic',
      displayName: 'Synthetic',
      fileName: 's.kdbx',
      directory: '',
      readOnly: false,
      canRevealInFileManager: false,
    );
  }

  testWidgets('托盘 OpenSettings 启动意图在主窗口内打开设置', (t) async {
    unlockFixture();
    final mounted = await mountMain(
      t,
      initialIntent: UiLaunchIntentView.openSettings,
    );
    expect(find.byType(AppSettingsPage), findsOneWidget);
    expect(mounted.calls.where((c) => c.method == 'openWindow'), isEmpty);
  });

  testWidgets('已有设置路由时，库设置命令直接切换分类而不重复压栈', (t) async {
    unlockFixture();
    await mountMain(t, initialIntent: UiLaunchIntentView.openSettings);
    await t.tap(find.byKey(const Key('settings-category-security')));
    await t.pumpAndSettle();
    events.success({'event': 'menuSelected', 'item': 'vault-settings-ref'});
    await t.pumpAndSettle();
    expect(find.byType(AppSettingsPage), findsOneWidget);
    expect(find.byKey(const Key('library-settings-recycle')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets(
    '主窗口设置页的 Esc 先收起菜单，再弹出设置路由且不关闭主窗口',
    (t) async {
      unlockFixture();
      final mounted = await mountMain(
        t,
        initialIntent: UiLaunchIntentView.openSettings,
      );
      await t.tap(find.byKey(const Key('settings-category-security')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('settings-clipboard-time')));
      await t.pumpAndSettle();
      await t.tap(find.text('30 秒'));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('15 秒'), findsNothing);
      expect(find.byType(AppSettingsPage), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(AppSettingsPage), findsNothing);
      expect(mounted.calls.where((c) => c.method == 'closeWindow'), isEmpty);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets('设置前台菜单上报 settings 路由状态，closeWindow 仅关闭设置页', (t) async {
    unlockFixture();
    final mounted = await mountMain(
      t,
      initialIntent: UiLaunchIntentView.openSettings,
    );
    expect(api.menuContext.window, 'settings');
    expect(api.menuContext.session, isNotNull);
    await t.tap(find.byKey(const Key('settings-category-security')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('settings-clipboard-time')));
    await t.pumpAndSettle();
    await t.tap(find.text('30 秒'));
    events.success({'event': 'menuSelected', 'item': 'menuOpened'});
    await t.pumpAndSettle();
    expect(api.menuContext.modal, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    events.success({'event': 'menuSelected', 'item': 'close-ref'});
    await t.pumpAndSettle();
    expect(find.byType(AppSettingsPage), findsNothing);
    expect(
      mounted.calls.where((call) => call.method == 'closeWindow'),
      isEmpty,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('设置操作完成前，Esc 保留设置页', (t) async {
    unlockFixture();
    await mountMain(t, initialIntent: UiLaunchIntentView.openSettings);
    await t.tap(find.byKey(const Key('settings-category-security')));
    await t.pumpAndSettle();
    final toggle = find.byKey(const Key('quick-unlock-switch'));
    await t.ensureVisible(toggle);
    await t.tap(toggle);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.byType(AppSettingsPage), findsOneWidget);
    api.pending!.complete(const QuickUnlockOutcomeView.unchanged());
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(AppSettingsPage), findsNothing);
  });

  testWidgets('桌面端锁屏、手动与空闲锁定时均强制调用 onCloseSettingsView', (t) async {
    for (final reason in [
      LockReasonView.screenLocked,
      LockReasonView.manual,
      LockReasonView.idle,
    ]) {
      unlockFixture();
      var closeCalls = 0;
      final mounted = await mountMain(
        t,
        onOpenSettingsView: (_) async => true,
        onCloseSettingsView: () async {
          closeCalls++;
        },
      );
      mounted.hub.emitNotice(GlobalNoticeView.locked(reason: reason));
      await t.pumpAndSettle();
      expect(closeCalls, 1, reason: 'reason=$reason');
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('单窗口模式锁屏事件自动关闭设置页', (t) async {
    unlockFixture();
    final mounted = await mountMain(
      t,
      initialIntent: UiLaunchIntentView.openSettings,
    );
    expect(find.byType(AppSettingsPage), findsOneWidget);
    mounted.hub.emitNotice(
      const GlobalNoticeView.locked(reason: LockReasonView.screenLocked),
    );
    await t.pumpAndSettle();
    expect(find.byType(AppSettingsPage), findsNothing);
  });
}
