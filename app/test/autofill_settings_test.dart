import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/app_settings_detail_pane.dart' show SettingsNote;
import 'package:keeva/pages/autofill_settings.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/ui/ui.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/library_settings_harness.dart';
import 'support/l10n_test_helper.dart';

AutofillView _view({
  bool enabled = false,
  bool listening = false,
  bool busy = false,
  List<String> clients = const [],
  AutofillIssueView? issue,
}) => AutofillView(
  enabled: enabled,
  listening: listening,
  busy: busy,
  clientIds: clients,
  issue: issue,
);

class _Settings extends AccessFixture {
  var view = _view();
  AutofillView? replyView;
  int viewReads = 0;
  final calls = <String>[];
  void reset() {
    view = _view();
    replyView = null;
    viewReads = 0;
    calls.clear();
  }

  Future<void> _reply(String call) async {
    calls.add(call);
    view = replyView ?? view;
    uiHub.bump(autofill: true);
  }

  @override
  AutofillView crateApiAutofillAutofillView() {
    viewReads++;
    return view;
  }

  @override
  Future<void> crateApiAutofillAutofillSetEnabled({required bool enabled}) =>
      _reply('enable $enabled');
  @override
  Future<void> crateApiAutofillAutofillRevokeClient({required String id}) =>
      _reply('revoke $id');
}

class _Platform extends PlatformChannel {}

void main() {
  final api = _Settings();
  setUp(api.reset);
  RustLib.initMock(api: api);

  Future<void> mount(WidgetTester tester) async {
    final host = EffectHost(
      _Platform(),
      observeSystemEvents: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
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
  }

  Future<void> open(WidgetTester t) async {
    await mount(t);
    await tapSettings(t, 'settings-category-autofill');
  }

  Future<void> choose(WidgetTester t, String label) async {
    await t.tap(
      find.descendant(
        of: find.byType(KConfirmation),
        matching: find.text(label),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    '启用期间禁止重复操作，停用失败按停用意图重试',
    (t) async {
      await open(t);
      api.replyView = _view(enabled: true, busy: true);
      await tapSettings(t, 'autofill-enabled');
      expect(api.calls, ['enable true']);
      expect(
        t.widget<KSwitchRow>(settingsKey('autofill-enabled')).onChanged,
        isNull,
      );
      api.view = _view(enabled: true, listening: true);
      api.uiHub.bump(autofill: true);
      await t.pumpAndSettle();
      api.replyView = _view(issue: AutofillIssueView.connection);
      await tapSettings(t, 'autofill-enabled');
      api.replyView = _view();
      await tapSettings(t, 'autofill-retry');
      expect(api.calls, ['enable true', 'enable false', 'enable false']);
      expect(settingsKey('autofill-retry'), findsNothing);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    '设置显示平台错误，收到重试回执后更新服务状态',
    (t) async {
      api.view = _view(enabled: true, issue: AutofillIssueView.connection);
      await open(t);
      expect(find.text('自动填充服务未能启动'), findsOneWidget);
      expect(find.text('服务未启动'), findsNothing);
      expect(find.text('已授权'), findsNothing);
      api.replyView = _view(enabled: true, listening: true);
      await tapSettings(t, 'autofill-retry');
      expect(api.calls, ['enable true']);
      expect(find.text('已授权'), findsOneWidget);
      expect(find.text('暂无已授权扩展'), findsOneWidget);
      expect(settingsKey('autofill-retry'), findsNothing);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    '撤销单个客户端须确认，跨窗刷新保留当前分类',
    (t) async {
      const first = 'client01-synthetic';
      const other = 'client02-synthetic';
      api.view = _view(enabled: true, listening: true);
      await open(t);
      expect(find.text('暂无已授权扩展'), findsOneWidget);
      api.view = _view(enabled: true, listening: true, clients: [first, other]);
      api.uiHub.bump(autofill: true);
      await t.pumpAndSettle();
      await tapSettings(t, 'autofill-revoke-$first');
      await choose(t, '取消');
      expect(api.calls, isEmpty);
      api.replyView = _view(enabled: true, listening: true, clients: [other]);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(api.calls, ['revoke $first']);
      expect(settingsKey('autofill-revoke-$other'), findsOneWidget);
      expect(settingsKey('autofill-revoke-$first'), findsNothing);
      expect(
        t
            .widget<KSwitchRow>(settingsKey('autofill-enabled'))
            .focusNode!
            .hasFocus,
        isTrue,
      );
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    '撤销浏览器授权后聚焦自动填充开关',
    (t) async {
      const id = 'client01-synthetic';
      api.view = _view(clients: [id]);
      await open(t);
      final sidebar = t.widget<KNavigationItem>(
        settingsKey('settings-category-autofill'),
      );
      sidebar.focusNode!.requestFocus();
      await t.pumpAndSettle();
      t.semantics.tap(find.semantics.byLabel('撤销'));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byType(KConfirmation), findsOneWidget);
      api.replyView = _view();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(api.calls, ['revoke $id', 'enable true']);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'macOS 在应用设置中提供自动填充分类',
    (tester) async {
      await mount(tester);
      expect(settingsKey('settings-category-autofill'), findsOneWidget);
      await tapSettings(tester, 'settings-category-autofill');
      expect(find.text('浏览器'), findsOneWidget);
      expect(find.text('启用扩展'), findsOneWidget);
      expect(find.text('已授权'), findsNothing);
      expect(find.byType(SettingsNote), findsNothing);
      api.replyView = _view(enabled: true, listening: true);
      await tapSettings(tester, 'autofill-enabled');
      expect(find.text('已授权'), findsOneWidget);
      expect(find.byType(SettingsNote), findsOneWidget);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'macOS 授权浏览器与重试行使用 SettingsActionRow 且按钮为胶囊中性样式',
    (t) async {
      api.view = _view(
        enabled: true,
        issue: AutofillIssueView.connection,
        clients: const ['client01-synthetic'],
      );
      await open(t);
      expect(find.byType(SettingsActionRow), findsOneWidget);
      expect(find.byType(KNotice), findsOneWidget);
      expect(t.widget<KNotice>(find.byType(KNotice)).tone, KNoticeTone.error);
      final retry = t.widget<KButton>(settingsKey('autofill-retry'));
      expect(retry.label, '重试');
      expect(retry.kind, KButtonKind.secondary);
      expect(retry.capsule, isTrue);

      final revoke = t.widget<KButton>(
        settingsKey('autofill-revoke-client01-synthetic'),
      );
      expect(revoke.label, '撤销');
      expect(revoke.kind, KButtonKind.neutral);
      expect(revoke.capsule, isTrue);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    '按前缀区分展示 Chrome / Edge / Firefox 扩展，保留简洁指纹标识且无中文前缀',
    (t) async {
      api.view = _view(
        enabled: true,
        listening: true,
        clients: const [
          'chrome:ChromeId1234#A3F9-2C81',
          'edge:EdgeId567890#10AB-FF22',
          'firefox:FirefoxId999#9C01-7D4E',
          'LegacyId0000',
        ],
      );
      await open(t);
      expect(find.text('Chrome'), findsOneWidget);
      expect(find.text('A3F9-2C81'), findsOneWidget);
      expect(find.text('Edge'), findsOneWidget);
      expect(find.text('10AB-FF22'), findsOneWidget);
      expect(find.text('Firefox'), findsOneWidget);
      expect(find.text('9C01-7D4E'), findsOneWidget);
      expect(find.text('浏览器扩展'), findsOneWidget);
      expect(find.text('LegacyId'), findsOneWidget);
      expect(find.textContaining('扩展标识'), findsNothing);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets('Android 在应用设置中显示系统自动填充状态并可跳转系统设置', (tester) async {
    var enabled = false;
    final channelCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('keeva/system_fill'),
      (call) async {
        channelCalls.add(call);
        if (call.method == 'getSystemFillStatus') {
          return {
            'autofillEnabled': enabled,
            'autofillSupported': true,
            'credentialProviderSupported': true,
          };
        }
        if (call.method == 'openSystemFillSettings') {
          enabled = true;
          return true;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('keeva/system_fill'),
        null,
      );
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await mount(tester);
    expect(settingsKey('settings-category-autofill'), findsOneWidget);
    expect(find.text('需设置'), findsOneWidget);
    await tapSettings(tester, 'settings-category-autofill');
    expect(find.text('系统自动填充'), findsOneWidget);
    expect(find.text('说明'), findsNothing);
    expect(settingsKey('android-autofill-notice'), findsOneWidget);
    expect(settingsKey('android-autofill-status'), findsOneWidget);
    expect(settingsKey('android-autofill-recheck'), findsOneWidget);
    expect(find.text('未开启'), findsOneWidget);
    expect(find.text('仅响应系统自动填充请求'), findsNothing);
    expect(find.text('打开系统设置'), findsNothing);

    await tapSettings(tester, 'android-autofill-status');
    expect(
      channelCalls.where((c) => c.method == 'openSystemFillSettings'),
      hasLength(1),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('已开启'), findsOneWidget);
    expect(settingsKey('android-autofill-notice'), findsNothing);
    await tapSettings(tester, 'settings-back');
    expect(find.text('需设置'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android 检测到浏览器第三方填充未开启时展示引导、徽标与重启提示，并可直跳对应浏览器', (tester) async {
    var chromeState = 'disabled';
    final channelCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('keeva/system_fill'),
      (call) async {
        channelCalls.add(call);
        if (call.method == 'getSystemFillStatus') {
          return {
            'autofillEnabled': true,
            'browsers': [
              {
                'packageName': 'com.android.chrome',
                'displayName': 'Chrome',
                'state': chromeState,
              },
              {
                'packageName': 'com.brave.browser',
                'displayName': 'Brave',
                'state': 'enabled',
              },
            ],
          };
        }
        if (call.method == 'openSystemFillSettings') {
          if (call.arguments case {
            'target': 'browser',
            'packageName': 'com.android.chrome',
          }) {
            chromeState = 'enabled';
          }
          return true;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('keeva/system_fill'),
        null,
      );
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await mount(tester);
    expect(find.text('需设置'), findsOneWidget);
    await tapSettings(tester, 'settings-category-autofill');
    expect(settingsKey('android-autofill-notice'), findsOneWidget);
    expect(find.textContaining('重启浏览器'), findsWidgets);
    expect(find.text('浏览器自动填充'), findsOneWidget);
    expect(
      settingsKey('android-browser-autofill-com.android.chrome'),
      findsOneWidget,
    );
    expect(
      settingsKey('android-browser-autofill-com.brave.browser'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<SettingsDisclosureRow>(
            settingsKey('android-browser-autofill-com.android.chrome'),
          )
          .value,
      '未开启',
    );
    expect(
      tester
          .widget<SettingsDisclosureRow>(
            settingsKey('android-browser-autofill-com.brave.browser'),
          )
          .value,
      '已开启',
    );

    await tapSettings(tester, 'android-browser-autofill-com.android.chrome');
    final browserCall = channelCalls.lastWhere(
      (c) => c.method == 'openSystemFillSettings',
    );
    expect(browserCall.arguments, {
      'target': 'browser',
      'packageName': 'com.android.chrome',
    });

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SettingsDisclosureRow>(
            settingsKey('android-browser-autofill-com.android.chrome'),
          )
          .value,
      '已开启',
    );
    expect(settingsKey('android-autofill-notice'), findsNothing);
    await tapSettings(tester, 'settings-back');
    expect(find.text('需设置'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android AppSettingsPage 支持 initialArgument=autofill 直接打开且无需解锁', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('keeva/system_fill'),
      (call) async {
        if (call.method == 'getSystemFillStatus') {
          return {'autofillEnabled': false, 'browsers': []};
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('keeva/system_fill'),
        null,
      );
    });

    final host = EffectHost(
      _Platform(),
      observeSystemEvents: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
    addTearDown(host.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(
          brightness: Brightness.light,
          platform: TargetPlatform.android,
        ),
        home: AppSettingsPage(host: host, initialArgument: 'autofill'),
      ),
    );
    await tester.pumpAndSettle();
    expect(settingsKey('android-autofill-status'), findsOneWidget);
    expect(settingsKey('android-autofill-notice'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('AndroidAutofillBanner 按状态展示提醒、支持去设置与稍后隐藏，并在恢复后自动消失', (
    tester,
  ) async {
    var status = const AndroidFillStatus(autofillEnabled: false);
    var setupCalls = 0;
    final bridge = _MutableAndroidBridgeStub(() => status);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(
          brightness: Brightness.light,
          platform: TargetPlatform.android,
        ),
        home: Scaffold(
          body: AndroidAutofillBanner(
            bridge: bridge,
            onOpenSettings: () => setupCalls++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('尚未开启 Android 自动填充服务'), findsOneWidget);

    await tapSettings(tester, 'android-autofill-banner-setup');
    expect(setupCalls, 1);

    status = const AndroidFillStatus(
      autofillEnabled: true,
      browsers: [
        AndroidBrowserFillStatus(
          packageName: 'com.android.chrome',
          displayName: 'Chrome',
          state: BrowserThirdPartyAutofillState.disabled,
        ),
      ],
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Chrome 尚未开启第三方自动填充'), findsOneWidget);

    status = const AndroidFillStatus(
      autofillEnabled: true,
      browsers: [
        AndroidBrowserFillStatus(
          packageName: 'com.android.chrome',
          displayName: 'Chrome',
          state: BrowserThirdPartyAutofillState.disabled,
        ),
        AndroidBrowserFillStatus(
          packageName: 'com.brave.browser',
          displayName: 'Brave',
          state: BrowserThirdPartyAutofillState.disabled,
        ),
      ],
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Chrome 等 2 个浏览器尚未开启第三方自动填充'), findsOneWidget);

    status = const AndroidFillStatus(
      autofillEnabled: true,
      browsers: [
        AndroidBrowserFillStatus(
          packageName: 'com.android.chrome',
          displayName: 'Chrome',
          state: BrowserThirdPartyAutofillState.enabled,
        ),
      ],
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(settingsKey('android-autofill-banner'), findsNothing);

    status = const AndroidFillStatus(autofillEnabled: false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(settingsKey('android-autofill-banner'), findsOneWidget);
    await tapSettings(tester, 'android-autofill-banner-dismiss');
    expect(settingsKey('android-autofill-banner'), findsNothing);
  });

  testWidgets('不支持自动填充的平台隐藏自动填充分类', (tester) async {
    await mount(tester);
    expect(settingsKey('settings-category-autofill'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.fuchsia));

  testWidgets(
    'Helper 运行中实时断开时展示未启动与错误提示，重连后恢复正常',
    (t) async {
      const client = 'client01-synthetic';
      api.view = _view(enabled: true, listening: true, clients: [client]);
      await open(t);
      expect(settingsKey('autofill-revoke-$client'), findsOneWidget);
      expect(find.text('服务未启动'), findsNothing);

      api.view = _view(
        enabled: true,
        listening: false,
        clients: [client],
        issue: AutofillIssueView.connection,
      );
      api.uiHub.bump(autofill: true);
      await t.pumpAndSettle();
      expect(find.text('服务未启动'), findsNothing);
      expect(find.text('自动填充服务未能启动'), findsOneWidget);
      expect(settingsKey('autofill-retry'), findsOneWidget);
      expect(settingsKey('autofill-revoke-$client'), findsOneWidget);

      api.replyView = _view(enabled: true, listening: true, clients: [client]);
      await tapSettings(t, 'autofill-retry');
      expect(api.calls, ['enable true']);
      expect(find.text('自动填充服务未能启动'), findsNothing);
      expect(find.text('服务未启动'), findsNothing);
      expect(settingsKey('autofill-retry'), findsNothing);
      expect(settingsKey('autofill-revoke-$client'), findsOneWidget);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    '停用后连接错误显示无法连接文案，无错误未监听显示服务未启动',
    (t) async {
      api.view = _view(issue: AutofillIssueView.connection);
      await open(t);
      expect(find.text('无法连接自动填充服务'), findsOneWidget);
      expect(find.text('自动填充服务未能启动'), findsNothing);
      expect(find.text('已授权'), findsNothing);

      api.view = _view(enabled: true, listening: false);
      api.uiHub.bump(autofill: true);
      await t.pumpAndSettle();
      expect(find.text('服务未启动'), findsOneWidget);
      expect(find.text('自动填充服务未能启动'), findsNothing);
      expect(find.text('已授权'), findsNothing);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets('Android 平台 AutofillSettings 不调用桌面 autofillView FFI', (t) async {
    final host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
    addTearDown(host.dispose);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(
          brightness: Brightness.light,
          platform: TargetPlatform.android,
        ),
        home: Scaffold(
          body: AutofillSettings(
            host: host,
            onBusyChanged: (_) {},
            androidBridge: const _AndroidBridgeStub(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    api.uiHub.bumpAll();
    await t.pumpAndSettle();
    expect(api.viewReads, 0);
  });
}

class _AndroidBridgeStub extends AndroidFillBridge {
  const _AndroidBridgeStub();
  @override
  Future<AndroidFillStatus?> getSystemFillStatus() async =>
      const AndroidFillStatus(autofillEnabled: true);
}

class _MutableAndroidBridgeStub extends AndroidFillBridge {
  const _MutableAndroidBridgeStub(this.read);
  final AndroidFillStatus Function() read;
  @override
  Future<AndroidFillStatus?> getSystemFillStatus() async => read();
}
