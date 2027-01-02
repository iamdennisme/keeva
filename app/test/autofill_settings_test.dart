import 'dart:async';

import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/app_settings_detail_pane.dart' show SettingsNote;
import 'package:keeva/pages/autofill_settings.dart';
import 'package:keeva/pages/workspace_list.dart';
import 'package:keeva/pages/workspace_models.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/vault.dart'
    show EntryGlyphKindView, RemoveMenuKindView;
import 'package:keeva/src/rust/api/workspace.dart';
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
  BrowserHostRegistrationView? browserHost,
}) => AutofillView(
  enabled: enabled,
  listening: listening,
  busy: busy,
  clientIds: clients,
  issue: issue,
  browserHost: browserHost,
);

class _Settings extends AccessFixture {
  var view = _view();
  AutofillView? replyView;
  Future<void> Function()? onSetEnabled;
  int viewReads = 0;
  final calls = <String>[];
  void reset() {
    view = _view();
    replyView = null;
    onSetEnabled = null;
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
  Future<void> crateApiAutofillAutofillSetEnabled({
    required bool enabled,
  }) async {
    if (onSetEnabled case final hook?) {
      calls.add('enable $enabled');
      await hook();
      return;
    }
    await _reply('enable $enabled');
  }

  @override
  Future<void> crateApiAutofillAutofillRevokeClient({required String id}) =>
      _reply('revoke $id');

  @override
  Future<void> crateApiAutofillAutofillResetIdentity() =>
      _reply('resetIdentity');

  @override
  Future<void> crateApiAutofillAutofillRegisterBrowserHost() =>
      _reply('registerBrowserHost');

  @override
  Future<void> crateApiAutofillAutofillUnregisterBrowserHost() =>
      _reply('unregisterBrowserHost');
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
      final policiesNote = find.descendant(
        of: find.byKey(const Key('fill-policies-settings-section')),
        matching: find.byType(SettingsNote),
      );
      expect(policiesNote, findsOneWidget);
      expect(find.byType(SettingsNote), findsOneWidget);
      api.replyView = _view(enabled: true, listening: true);
      await tapSettings(tester, 'autofill-enabled');
      expect(find.text('已授权'), findsOneWidget);
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('已授权'),
            matching: find.byType(SettingsSection),
          ),
          matching: find.byType(SettingsNote),
        ),
        findsOneWidget,
      );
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
      expect(
        find.ancestor(
          of: settingsKey('autofill-revoke-client01-synthetic'),
          matching: find.byType(SettingsActionRow),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: settingsKey('autofill-retry'),
          matching: find.byType(KNotice),
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<KNotice>(
              find.ancestor(
                of: settingsKey('autofill-retry'),
                matching: find.byType(KNotice),
              ),
            )
            .tone,
        KNoticeTone.error,
      );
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
      expect(find.text('LegacyId…'), findsOneWidget);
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
    expect(settingsKey('settings-autofill-attention'), findsOneWidget);
    expect(find.text('需设置'), findsOneWidget);
    await tapSettings(tester, 'settings-category-autofill');
    expect(find.text('系统自动填充'), findsOneWidget);
    expect(find.text('说明'), findsNothing);
    expect(settingsKey('android-autofill-notice'), findsNothing);
    expect(settingsKey('android-autofill-status'), findsOneWidget);
    expect(settingsKey('android-autofill-recheck'), findsNothing);
    expect(find.text('未开启'), findsOneWidget);
    expect(find.textContaining('在系统设置中启用 Keeva'), findsNothing);
    expect(find.textContaining('重启浏览器'), findsNothing);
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
    expect(settingsKey('settings-autofill-attention'), findsNothing);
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
    expect(settingsKey('settings-autofill-attention'), findsOneWidget);
    expect(find.text('需设置'), findsOneWidget);
    await tapSettings(tester, 'settings-category-autofill');
    expect(settingsKey('android-autofill-notice'), findsNothing);
    expect(settingsKey('android-autofill-recheck'), findsNothing);
    expect(find.textContaining('在系统设置中启用 Keeva'), findsNothing);
    expect(find.textContaining('重启浏览器'), findsNothing);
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
            settingsKey('android-browser-autofill-com.android.chrome'),
          )
          .subtitle,
      isNull,
    );
    expect(
      tester
          .widget<SettingsDisclosureRow>(
            settingsKey('android-browser-autofill-com.brave.browser'),
          )
          .value,
      '已开启',
    );
    expect(
      tester
          .widget<SettingsDisclosureRow>(
            settingsKey('android-browser-autofill-com.brave.browser'),
          )
          .subtitle,
      isNull,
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
    expect(settingsKey('settings-autofill-attention'), findsNothing);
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
    expect(settingsKey('android-autofill-notice'), findsNothing);
    expect(settingsKey('android-autofill-recheck'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android 状态读取失败时展示重新检查并支持重试', (tester) async {
    AndroidFillStatus? status;
    final bridge = _NullableAndroidBridgeStub(() => status);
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
        home: Scaffold(
          body: AutofillSettings(
            host: host,
            onBusyChanged: (_) {},
            androidBridge: bridge,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('无法读取状态'), findsOneWidget);
    expect(settingsKey('android-autofill-retry'), findsOneWidget);
    expect(settingsKey('android-autofill-recheck'), findsNothing);

    status = const AndroidFillStatus(autofillEnabled: true);
    await tapSettings(tester, 'android-autofill-retry');
    expect(find.text('已开启'), findsOneWidget);
    expect(settingsKey('android-autofill-retry'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('AndroidAutofillBanner 按状态展示提醒、支持去设置与稍后隐藏，并在恢复后自动消失', (
    tester,
  ) async {
    var status = const AndroidFillStatus(autofillEnabled: false);
    var setupCalls = 0;
    var dismissCalls = 0;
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
            onDismiss: () => dismissCalls++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未开启自动填充'), findsOneWidget);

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
    expect(find.text('配置 Chrome 自动填充'), findsOneWidget);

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
          state: BrowserThirdPartyAutofillState.enabled,
        ),
      ],
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('配置 Chrome 自动填充'), findsOneWidget);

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
    expect(find.text('配置 Chrome 等 2 个浏览器'), findsOneWidget);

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
    expect(dismissCalls, 1);
    expect(settingsKey('android-autofill-banner'), findsNothing);
  });

  testWidgets('WorkspaceEntryList 内嵌 topBanner 不与右下角新建 FAB 重叠', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final searchCtrl = TextEditingController();
    final searchFocus = FocusNode();
    final drawerFocus = FocusNode();
    final newEntryFocus = FocusNode();
    final scrollCtrl = ScrollController();
    addTearDown(() {
      searchCtrl.dispose();
      searchFocus.dispose();
      drawerFocus.dispose();
      newEntryFocus.dispose();
      scrollCtrl.dispose();
    });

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
          body: WorkspaceEntryList(
            topBanner: AndroidAutofillBanner(
              bridge: _MutableAndroidBridgeStub(
                () => const AndroidFillStatus(autofillEnabled: false),
              ),
              onOpenSettings: () {},
            ),
            model: const WorkspaceListModel(
              session: 'synthetic',
              scope: BrowseScopeView(kind: ScopeKindView.all),
              order: BrowseOrderView.title,
              descending: false,
              canWrite: true,
              canAscend: false,
              inRecycle: false,
              compact: true,
              single: true,
              rail: false,
              page: BrowsePageView(
                groups: [],
                entries: [
                  BrowseEntryView(
                    id: 'entry-1',
                    title: 'Alpha',
                    username: 'alice@example.invalid',
                    groupId: 'root',
                    groupName: 'Root',
                    favorite: false,
                    safeNote: false,
                    hasPasskey: false,
                    recycled: false,
                    titleSection: 'A',
                    glyph: EntryGlyphKindView.key,
                    toneSlot: 0,
                    removeMenu: RemoveMenuKindView.moveToRecycle,
                  ),
                ],
                total: 1,
                selectedMatches: false,
                inRecycle: false,
                totalEntries: 1,
                favoriteEntries: 0,
                totpEntries: 0,
                passkeyEntries: 0,
                showSections: true,
                removeMenu: RemoveMenuKindView.moveToRecycle,
              ),
            ),
            controls: WorkspaceListControls(
              searchController: searchCtrl,
              searchFocus: searchFocus,
              drawerFocus: drawerFocus,
              newEntryFocus: newEntryFocus,
              scrollController: scrollCtrl,
              savedEntryKey: GlobalKey(),
            ),
            actions: WorkspaceListActions(
              onOpenDrawer: () {},
              onToggleRail: () {},
              onBack: () {},
              onQueryChanged: (_) {},
              onClearQuery: () {},
              onSortChanged: (_) {},
              onSelectEntry: (_) {},
              onNavigateScope: (_, {drill = false}) {},
              onBeginNewEntry: () {},
              onOpenStructure: (_) {},
              onSubmitUndo: (_, _) {},
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bannerFinder = settingsKey('android-autofill-banner');
    final fabFinder = settingsKey('workspace-new-entry');
    expect(bannerFinder, findsOneWidget);
    expect(fabFinder, findsOneWidget);
    final bannerRect = tester.getRect(bannerFinder);
    final fabRect = tester.getRect(fabFinder);
    expect(bannerRect.overlaps(fabRect), isFalse);
    expect(bannerRect.bottom, lessThan(fabRect.top));
    expect(find.text('未开启自动填充'), findsOneWidget);
  });

  testWidgets('切换列表范围时保留 AndroidAutofillBanner 状态且支持首帧 initialStatus', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final searchCtrl = TextEditingController();
    final searchFocus = FocusNode();
    final drawerFocus = FocusNode();
    final newEntryFocus = FocusNode();
    final scrollCtrl = ScrollController();
    addTearDown(() {
      searchCtrl.dispose();
      searchFocus.dispose();
      drawerFocus.dispose();
      newEntryFocus.dispose();
      scrollCtrl.dispose();
    });

    final bridge = _CountingAndroidBridgeStub(
      () async => const AndroidFillStatus(autofillEnabled: false),
    );
    const entry = BrowseEntryView(
      id: 'entry-1',
      title: 'Alpha',
      username: 'alice@example.invalid',
      groupId: 'root',
      groupName: 'Root',
      favorite: true,
      safeNote: false,
      hasPasskey: false,
      recycled: false,
      titleSection: 'A',
      glyph: EntryGlyphKindView.key,
      toneSlot: 0,
      removeMenu: RemoveMenuKindView.moveToRecycle,
    );

    Widget buildList(BrowseScopeView scope, {required bool hasEntries}) =>
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: kTestLocaleZh,
          theme: keevaTheme(
            brightness: Brightness.light,
            platform: TargetPlatform.android,
          ),
          home: Scaffold(
            body: WorkspaceEntryList(
              topBanner: AndroidAutofillBanner(
                bridge: bridge,
                onOpenSettings: () {},
              ),
              model: WorkspaceListModel(
                session: 'synthetic',
                scope: scope,
                order: BrowseOrderView.title,
                descending: false,
                canWrite: true,
                canAscend: false,
                inRecycle: false,
                compact: true,
                single: true,
                rail: false,
                page: BrowsePageView(
                  groups: const [],
                  entries: hasEntries ? const [entry] : const [],
                  total: hasEntries ? 1 : 0,
                  selectedMatches: false,
                  inRecycle: false,
                  totalEntries: hasEntries ? 1 : 0,
                  favoriteEntries: hasEntries ? 1 : 0,
                  totpEntries: 0,
                  passkeyEntries: 0,
                  showSections: true,
                  removeMenu: RemoveMenuKindView.moveToRecycle,
                ),
              ),
              controls: WorkspaceListControls(
                searchController: searchCtrl,
                searchFocus: searchFocus,
                drawerFocus: drawerFocus,
                newEntryFocus: newEntryFocus,
                scrollController: scrollCtrl,
                savedEntryKey: GlobalKey(),
              ),
              actions: WorkspaceListActions(
                onOpenDrawer: () {},
                onToggleRail: () {},
                onBack: () {},
                onQueryChanged: (_) {},
                onClearQuery: () {},
                onSortChanged: (_) {},
                onSelectEntry: (_) {},
                onNavigateScope: (_, {drill = false}) {},
                onBeginNewEntry: () {},
                onOpenStructure: (_) {},
                onSubmitUndo: (_, _) {},
                onRetry: () {},
              ),
            ),
          ),
        );

    await tester.pumpWidget(
      buildList(
        const BrowseScopeView(kind: ScopeKindView.all),
        hasEntries: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未开启自动填充'), findsOneWidget);
    expect(bridge.calls, 1);
    final initialState = tester.state(find.byType(AndroidAutofillBanner));

    for (final (scope, hasEntries) in const [
      (BrowseScopeView(kind: ScopeKindView.totp), false),
      (BrowseScopeView(kind: ScopeKindView.favorites), true),
      (BrowseScopeView(kind: ScopeKindView.all), true),
    ]) {
      await tester.pumpWidget(buildList(scope, hasEntries: hasEntries));
      await tester.pump();
      expect(
        find.text('未开启自动填充'),
        scope.kind == ScopeKindView.all ? findsOneWidget : findsNothing,
      );
      expect(
        identical(
          tester.state(find.byType(AndroidAutofillBanner, skipOffstage: false)),
          initialState,
        ),
        isTrue,
      );
    }
    expect(bridge.calls, 1);

    final pending = Completer<AndroidFillStatus?>();
    final pendingBridge = _CountingAndroidBridgeStub(() => pending.future);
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
            key: const Key('banner-initial-status'),
            bridge: pendingBridge,
            initialStatus: const AndroidFillStatus(autofillEnabled: false),
            onOpenSettings: () {},
          ),
        ),
      ),
    );
    expect(find.text('未开启自动填充'), findsOneWidget);
    pending.complete(const AndroidFillStatus(autofillEnabled: false));
    await tester.pumpAndSettle();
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

  testWidgets(
    '身份记录不可读时提供重置连接确认并触发 autofillResetIdentity',
    (t) async {
      api.view = _view(
        enabled: true,
        issue: AutofillIssueView.identityUnreadable,
      );
      await open(t);
      expect(find.text('无法读取已保存的浏览器连接身份'), findsOneWidget);
      expect(settingsKey('autofill-reset-identity'), findsOneWidget);
      expect(settingsKey('autofill-retry'), findsOneWidget);

      await tapSettings(t, 'autofill-reset-identity');
      expect(find.byType(KConfirmation), findsOneWidget);
      await choose(t, '取消');
      expect(api.calls, isEmpty);

      api.replyView = _view(enabled: true, listening: true);
      await tapSettings(t, 'autofill-reset-identity');
      await choose(t, '重置连接');
      expect(api.calls, ['resetIdentity']);
      expect(settingsKey('autofill-reset-identity'), findsNothing);
      expect(settingsKey('autofill-retry'), findsNothing);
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

  testWidgets(
    '启用切换短耗时不闪烁禁用或更新文案，超过阈值后显示忙碌并正常恢复',
    (t) async {
      await open(t);
      final pending = Completer<void>();
      addTearDown(() {
        if (!pending.isCompleted) pending.complete();
      });
      api.onSetEnabled = () => pending.future;

      await t.tap(settingsKey('autofill-enabled'));
      await t.pump();
      expect(api.calls, ['enable true']);
      expect(
        t.widget<KSwitchRow>(settingsKey('autofill-enabled')).onChanged,
        isNotNull,
      );
      expect(find.text('正在更新…'), findsNothing);

      await t.tap(settingsKey('autofill-enabled'));
      await t.pump();
      expect(api.calls, ['enable true']);

      await t.pump(const Duration(milliseconds: 150));
      expect(
        t.widget<KSwitchRow>(settingsKey('autofill-enabled')).onChanged,
        isNull,
      );
      expect(find.text('正在更新…'), findsOneWidget);

      api.view = _view(enabled: true, listening: true);
      pending.complete();
      await t.pumpAndSettle();
      expect(
        t.widget<KSwitchRow>(settingsKey('autofill-enabled')).onChanged,
        isNotNull,
      );
      expect(find.text('正在更新…'), findsNothing);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets('非便携版 browserHost 为空时不展示浏览器连接行或提示', (t) async {
    api.view = _view(enabled: true, listening: true);
    await open(t);
    expect(settingsKey('autofill-browser-host-row'), findsNothing);
    expect(settingsKey('autofill-browser-host-conflict-notice'), findsNothing);
    expect(settingsKey('autofill-browser-host-error-notice'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('便携版未注册状态展示行与注册按钮并支持手动注册', (t) async {
    api.view = _view(
      enabled: false,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.notRegistered,
      ),
    );
    await open(t);
    expect(settingsKey('autofill-browser-host-row'), findsOneWidget);
    expect(find.text('未注册，启用扩展时将自动注册'), findsOneWidget);

    api.replyView = _view(
      enabled: false,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.registered,
      ),
    );
    await tapSettings(t, 'autofill-browser-host-register');
    expect(api.calls, ['registerBrowserHost']);
    expect(find.text('已注册到当前便携目录'), findsOneWidget);
    expect(settingsKey('autofill-browser-host-unregister'), findsOneWidget);

    api.replyView = _view(
      enabled: false,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.notRegistered,
      ),
    );
    await tapSettings(t, 'autofill-browser-host-unregister');
    expect(api.calls, ['registerBrowserHost', 'unregisterBrowserHost']);
    expect(find.text('未注册，启用扩展时将自动注册'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('便携版启用且已注册时展示已注册行并支持移除注册', (t) async {
    api.view = _view(
      enabled: true,
      listening: true,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.registered,
      ),
    );
    await open(t);
    expect(settingsKey('autofill-browser-host-row'), findsOneWidget);
    expect(find.text('已注册到当前便携目录'), findsOneWidget);
    api.replyView = _view(
      enabled: true,
      listening: true,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.notRegistered,
      ),
    );
    await tapSettings(t, 'autofill-browser-host-unregister');
    expect(api.calls, ['unregisterBrowserHost']);
    expect(find.text('未注册，浏览器扩展暂时无法连接'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('便携版启用遇到冲突时展示警告提示并支持切换到当前目录', (t) async {
    api.view = _view(
      enabled: true,
      listening: true,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.conflict,
        conflictPath: r'C:\Program Files\Keeva',
      ),
    );
    await open(t);
    expect(
      settingsKey('autofill-browser-host-conflict-notice'),
      findsOneWidget,
    );
    expect(
      find.text(r'浏览器扩展当前指向另一个 Keeva 目录：C:\Program Files\Keeva'),
      findsOneWidget,
    );
    api.replyView = _view(
      enabled: true,
      listening: true,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.registered,
      ),
    );
    await tapSettings(t, 'autofill-browser-host-register');
    expect(api.calls, ['registerBrowserHost']);
    expect(settingsKey('autofill-browser-host-conflict-notice'), findsNothing);
    expect(find.text('已注册到当前便携目录'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('便携版启用注册失败时展示错误提示与重试按钮', (t) async {
    api.view = _view(
      enabled: true,
      listening: true,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.failed,
        error: BrowserHostErrorView.permissionDenied,
      ),
    );
    await open(t);
    expect(settingsKey('autofill-browser-host-error-notice'), findsOneWidget);
    expect(find.text('无法写入浏览器注册信息，请检查当前目录写入权限'), findsOneWidget);
    expect(settingsKey('autofill-browser-host-register'), findsOneWidget);

    api.view = _view(
      enabled: true,
      listening: true,
      browserHost: const BrowserHostRegistrationView(
        status: BrowserHostRegistrationStatusView.failed,
        error: BrowserHostErrorView.helperMissing,
      ),
    );
    api.uiHub.bump(autofill: true);
    await t.pumpAndSettle();
    expect(find.text('当前便携目录缺少 KeevaNativeMessagingHost.exe'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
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

class _NullableAndroidBridgeStub extends AndroidFillBridge {
  const _NullableAndroidBridgeStub(this.read);
  final AndroidFillStatus? Function() read;
  @override
  Future<AndroidFillStatus?> getSystemFillStatus() async => read();
}

class _CountingAndroidBridgeStub extends AndroidFillBridge {
  _CountingAndroidBridgeStub(this.onRead);
  final Future<AndroidFillStatus?> Function() onRead;
  int calls = 0;
  @override
  Future<AndroidFillStatus?> getSystemFillStatus() {
    calls++;
    return onRead();
  }
}
