import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart'
    show
        EventChannel,
        LogicalKeyboardKey,
        MethodCall,
        MethodChannel,
        PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/native_menu.dart';
import 'package:keeva/pages/workspace_view.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/menu.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/session.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart' show GlobalNoticeView;
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/api/workspace_structure.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/structure_fixture.dart';
import 'support/workspace_fixture.dart';
import 'support/workspace_harness.dart';
import 'support/l10n_test_helper.dart';

void main() {
  final api = WorkspaceStructureFixture();
  RustLib.initMock(api: api);
  setUp(api.resetStructure);
  const channel = MethodChannel('keeva/ui');
  late List<Map<Object?, Object?>> reports;
  late MockStreamHandlerEventSink events;
  late List<MethodCall> calls;

  Future<void> setupMenu(
    WidgetTester t, {
    TargetPlatform platform = TargetPlatform.macOS,
    bool savePanelOpen = false,
    Completer<void>? savePanel,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    reports = [];
    calls = [];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      if (call.method == 'setMenuItems') reports.add(call.arguments as Map);
      if (call.method == 'pickSaveFile') {
        await savePanel?.future;
        return {
          'token': 'grant-new',
          'displayName': 'New.kdbx',
          'directory': '/synthetic',
        };
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    await mountWorkspace(
      t,
      api,
      inputPlatform: platform,
      onNativeEvents: (sink) => events = sink,
    );
  }

  Future<void> select(WidgetTester t, String reference) async {
    events.success({'event': 'menuSelected', 'item': reference});
    await t.pumpAndSettle();
  }

  Future<String> openItem(WidgetTester t, String id) async {
    await select(t, 'menuOpened');
    final items = (reports.last['items'] as List).cast<Map>();
    return items.singleWhere((item) => item['id'] == id)['reference'] as String;
  }

  Finder field(String key) => find.descendant(
    of: workspaceKey(key),
    matching: find.byType(EditableText),
  );

  testWidgets('菜单原样发布 Rust 引用，设置入口传入当前库分类', (t) async {
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'appSettings',
        action: MenuItemActionView.appSettings,
        enabled: true,
        reference: 'R-41',
      ),
      BoundMenuItemView(
        visible: true,
        id: 'vaultSettings',
        action: MenuItemActionView.vaultSettings,
        enabled: true,
        reference: 'R-16',
      ),
    ];
    api.menuResults['R-41'] = () => MenuResultView(
      action: 'appSettings',
      command: MenuItemActionView.appSettings,
    );
    api.menuResults['R-16'] = () => MenuResultView(
      action: 'vaultSettings',
      command: MenuItemActionView.vaultSettings,
    );
    await setupMenu(t);
    await tapWorkspace(t, 'workspace-settings');
    await select(t, await openItem(t, 'appSettings'));
    await select(t, await openItem(t, 'vaultSettings'));
    expect(reports.last['items'], [
      {
        'id': 'appSettings',
        'enabled': true,
        'visible': true,
        'reference': 'R-41',
      },
      {
        'id': 'vaultSettings',
        'enabled': true,
        'visible': true,
        'reference': 'R-16',
      },
    ]);
    expect(api.menuExecutions.map((e) => e.reference), ['R-41', 'R-16']);
    expect(calls.where((c) => c.method == 'openWindow'), isEmpty);
    expect(find.byType(AppSettingsPage), findsOneWidget);
    expect(find.byKey(const Key('library-settings-recycle')), findsOneWidget);
  });

  testWidgets('排序菜单不阻塞设置，设置命令先关闭浮层', (t) async {
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'appSettings',
        action: MenuItemActionView.appSettings,
        enabled: true,
        reference: 'R-settings',
      ),
    ];
    api.menuResults['R-settings'] = () => MenuResultView(
      action: 'appSettings',
      command: MenuItemActionView.appSettings,
    );
    await setupMenu(t);
    await tapWorkspace(t, 'workspace-sort');
    await select(t, 'menuOpened');
    expect(api.menuContexts.last.modal, isFalse);
    final focus = FocusManager.instance.primaryFocus!.context!;
    final menu = MenuController.maybeOf(focus)!;
    expect(menu.isOpen, isTrue);
    await select(t, 'R-settings');
    expect(menu.isOpen, isFalse);
    expect(calls.where((c) => c.method == 'openWindow'), isEmpty);
    expect(find.byType(AppSettingsPage), findsOneWidget);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('$platform 在主窗口内打开设置', (t) async {
      await setupMenu(t, platform: platform);
      await tapWorkspace(t, 'workspace-settings');
      expect(calls.where((c) => c.method == 'openWindow'), isEmpty);
      expect(find.byType(AppSettingsPage), findsOneWidget);
      expect(workspaceKey('settings-return'), findsOneWidget);
      expect(api.menuContexts, isEmpty);
      expect(reports, isEmpty);
    });
  }

  testWidgets('桌面锁定时移除当前设置页', (t) async {
    await setupMenu(t, platform: TargetPlatform.macOS);
    await tapWorkspace(t, 'workspace-settings');
    expect(find.byType(AppSettingsPage), findsOneWidget);
    await api.crateApiSessionLock();
    await t.pumpAndSettle();
    expect(find.byType(AppSettingsPage), findsNothing);
    expect(workspaceKey('password'), findsOneWidget);
  });

  testWidgets('隐藏的 macOS 窗口收到锁定后立即排帧', (t) async {
    await setupMenu(t);
    addTearDown(() {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(t.binding.framesEnabled, isFalse);
    await api.crateApiSessionLock();
    await t.idle();
    expect(t.binding.hasScheduledFrame, isTrue);
    await t.pump();
    expect(workspaceKey('entry-synthetic'), findsNothing);
  });

  testWidgets('移动端锁定时移除当前设置页', (t) async {
    await setupMenu(t, platform: TargetPlatform.android);
    await tapWorkspace(t, 'workspace-settings');
    expect(workspaceKey('settings-return'), findsOneWidget);
    expect(calls.where((c) => c.method == 'openWindow'), isEmpty);
    await api.crateApiSessionLock();
    await t.pumpAndSettle();
    expect(workspaceKey('settings-return'), findsNothing);
    expect(workspaceKey('password'), findsOneWidget);
  });

  testWidgets('旧条目引用携带新选择，新引用编辑当前条目', (t) async {
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'editEntry',
        action: MenuItemActionView.editEntry,
        enabled: true,
        reference: 'R-17',
      ),
    ];
    await setupMenu(t);
    await tapWorkspace(t, 'group-work');
    await tapWorkspace(t, 'entry-synthetic');
    final old = await openItem(t, 'editEntry');
    final initial = api.menuContexts.last;
    expect(
      (initial.window, initial.session, initial.entry, initial.group),
      ('main', 'fixture-session', 'synthetic', 'work'),
    );
    await tapWorkspace(t, 'entry-aurora');
    await select(t, old);
    expect(api.menuExecutions.single.reference, 'R-17');
    expect(api.menuExecutions.single.context.entry, 'aurora');
    expect(api.began, isEmpty);
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'editEntry',
        action: MenuItemActionView.editEntry,
        enabled: true,
        reference: 'R-74',
      ),
    ];
    api.menuResults['R-74'] = () => MenuResultView(
      action: 'editEntry',
      command: MenuItemActionView.editEntry,
    );
    await select(t, await openItem(t, 'editEntry'));
    expect(api.began.single.entryId, 'aurora');
    expect(workspaceKey('workspace-draft-editor'), findsOneWidget);
  });

  testWidgets('回收站菜单带回当前范围与选择', (t) async {
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await setupMenu(t);
    await tapWorkspace(t, 'entry-${recycledWorkspaceEntry.id}');
    await select(t, 'menuOpened');
    final context = api.menuContexts.last;
    expect(context.inRecycle, isTrue);
    expect(context.entry, recycledWorkspaceEntry.id);
  });

  testWidgets('无帧时合并原生菜单刷新', (t) async {
    await setupMenu(t);
    final menu = t.state<NativeMenuHostState>(find.byType(NativeMenuHost));
    reports.clear();
    // Unchanged items are not published again.
    menu.queueRefresh();
    await t.idle();
    expect(reports, isEmpty);
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'generator',
        action: MenuItemActionView.generator,
        enabled: true,
        reference: 'R-coalesce',
      ),
    ];
    menu.queueRefresh();
    menu.queueRefresh();
    await t.idle();
    expect(reports, hasLength(1));
  });

  testWidgets('无帧时同步其他窗口的锁定状态，随后打开生成器', (t) async {
    await setupMenu(t);
    expect(api.menuContexts.last.session, isNotNull);
    reports.clear();
    api.phase = AccessPhase.locked;
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'generator',
        action: MenuItemActionView.generator,
        enabled: true,
        reference: 'R-24',
      ),
    ];
    api.menuResults['R-24'] = () => const MenuResultView(
      action: 'generator',
      command: MenuItemActionView.generator,
    );
    api.uiHub.bumpAll();
    await t.idle();
    expect(reports, isNotEmpty);
    expect(api.menuContexts.last.session, isNull);
    final item = (reports.last['items'] as List).cast<Map>().single;
    expect(item['enabled'], isTrue);
    events.success({'event': 'menuSelected', 'item': item['reference']});
    await t.idle();
    expect(api.menuExecutions.single.context.session, isNull);
    await t.pumpAndSettle();
    expect(workspaceKey('generator-close').hitTestable(), findsOneWidget);
  });

  testWidgets('前台生成器阻止后台命令，锁定后释放面板和选择', (t) async {
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'generator',
        action: MenuItemActionView.generator,
        enabled: true,
        reference: 'R-34',
      ),
      BoundMenuItemView(
        visible: true,
        id: 'editEntry',
        action: MenuItemActionView.editEntry,
        enabled: true,
        reference: 'R-63',
      ),
    ];
    api.menuResults['R-34'] = () => MenuResultView(
      action: 'generator',
      command: MenuItemActionView.generator,
    );
    await setupMenu(t);
    await tapWorkspace(t, 'entry-synthetic');
    final old = await openItem(t, 'editEntry');
    await select(t, await openItem(t, 'generator'));
    expect(workspaceKey('generator-close').hitTestable(), findsOneWidget);
    await select(t, old);
    expect(api.menuExecutions.last.context.modal, isTrue);
    expect(api.began, isEmpty);
    await api.crateApiSessionLock();
    await t.idle();
    expect(api.menuContexts.last.modal, isFalse);
    expect(api.menuContexts.last.session, isNull);
    await t.pumpAndSettle();
    expect(workspaceKey('generator-close'), findsNothing);
    expect(workspaceKey('password'), findsOneWidget);
    await select(t, old);
    final locked = api.menuExecutions.last.context;
    expect(
      (locked.modal, locked.session, locked.entry, locked.group),
      (false, null, null, null),
    );
    expect(api.began, isEmpty);
  });

  testWidgets('新建密码库接收锁定结果，创建后清除工作区和表单', (t) async {
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'newVault',
        action: MenuItemActionView.newVault,
        enabled: true,
        reference: 'R-65',
      ),
    ];
    api.menuResults['R-65'] = () {
      api.phase = AccessPhase.locked;
      api.uiHub.bump(access: true);
      return const MenuResultView(
        action: 'newVault',
        command: MenuItemActionView.newVault,
      );
    };
    final savePanel = Completer<void>();
    api.localCreateReply = (name, _) async {
      await savePanel.future;
      api.created.add(('grant-new', name));
      const row = VaultSummary(
        sourceKind: VaultSourceKindView.local,
        id: 'created',
        displayName: 'New',
        fileName: 'New.kdbx',
        directory: '/synthetic',
        readOnly: false,
        canRevealInFileManager: true,
      );
      api.recent = [...api.recent, row];
      api.startup = row.id;
      api.uiHub.bump(access: true);
      return const CreateVaultOutcomeView.created();
    };
    addTearDown(() => api.localCreateReply = null);
    await setupMenu(t, savePanel: savePanel);
    await tapWorkspace(t, 'entry-synthetic');
    await select(t, await openItem(t, 'newVault'));
    expect(workspaceKey('entry-synthetic'), findsNothing);
    await t.tap(workspaceKey('create-dest-local'));
    await t.pumpAndSettle();
    expect(workspaceKey('create-name'), findsOneWidget);
    await t.enterText(workspaceKey('create-name'), 'New');
    await t.enterText(workspaceKey('create-password'), 'synthetic');
    await t.enterText(workspaceKey('create-confirm'), 'synthetic');
    await t.pump();
    await t.tap(workspaceKey('create-step2-next'));
    await t.pumpAndSettle();
    await t.tap(workspaceKey('create-submit'));
    await t.pump();
    events.success({'event': 'menuSelected', 'item': 'menuOpened'});
    await t.pump();
    expect(api.menuContexts.last.busy, isTrue);
    savePanel.complete();
    await t.pumpAndSettle();
    expect(api.created.last, ('grant-new', 'New'));
    expect(workspaceKey('create-password'), findsNothing);
    expect(workspaceKey('password'), findsOneWidget);
    expect(
      t.widget<EditableText>(field('password')).controller.text.isEmpty,
      isTrue,
    );
    await select(t, 'menuOpened');
    expect(api.menuContexts.last.busy, isFalse);
    expect(
      (api.menuContexts.last.session, api.menuContexts.last.entry),
      (null, null),
    );
  });

  testWidgets('安全输入框选区禁止拷贝和剪切', (t) async {
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'lock',
        action: MenuItemActionView.lock,
        enabled: true,
        reference: 'R-45',
      ),
    ];
    api.menuResults['R-45'] = () {
      api.phase = AccessPhase.locked;
      api.uiHub.bump(access: true, workspace: true, autofill: true);
      return const MenuResultView(command: MenuItemActionView.lock);
    };
    await setupMenu(t);
    await select(t, await openItem(t, 'lock'));
    final password = field('password');
    await t.enterText(password, 'synthetic');
    final input = t.widget<EditableText>(password);
    input.controller.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 4,
    );
    await select(t, 'menuOpened');
    final context = api.menuContexts.last;
    expect(context.focus, isNotNull);
    expect(context.textActions, contains('delete'));
    expect(context.textActions, isNot(contains('copy')));
    expect(context.textActions, isNot(contains('cut')));
  });

  testWidgets('文本撤销和重做只修改当前字段，离开字段后拒绝旧引用', (t) async {
    api.undoAvailable = true;
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'undo',
        action: MenuItemActionView.undo,
        enabled: true,
        reference: 'R-31',
      ),
      BoundMenuItemView(
        visible: true,
        id: 'redo',
        action: MenuItemActionView.redo,
        enabled: true,
        reference: 'R-88',
      ),
    ];
    api.menuResults['R-31'] = () =>
        MenuResultView(action: 'textUndo', command: MenuItemActionView.undo);
    api.menuResults['R-88'] = () =>
        MenuResultView(action: 'textRedo', command: MenuItemActionView.redo);
    await setupMenu(t);
    final search = field('workspace-search');
    await t.enterText(search, 'a');
    await t.pump(const Duration(milliseconds: 600));
    await t.enterText(search, 'atlas');
    await t.pump(const Duration(milliseconds: 600));
    final undo = await openItem(t, 'undo');
    expect(api.menuContexts.last.textActions, contains('undo'));
    await select(t, undo);
    final input = t.widget<EditableText>(search);
    expect(input.controller.text, 'a');
    await select(t, await openItem(t, 'redo'));
    expect(input.controller.text, 'atlas');
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'undo',
        action: MenuItemActionView.undo,
        enabled: true,
        reference: 'R-52',
      ),
    ];
    final old = await openItem(t, 'undo');
    expect(api.menuContexts.last.focus, isNotNull);
    input.focusNode.unfocus();
    await t.pumpAndSettle();
    await select(t, old);
    expect(api.menuExecutions.last.reference, old);
    expect(api.menuExecutions.last.context.focus, isNull);
    expect(api.undoRequests, isEmpty);
    // AppKit sends the bound reference for Command-Z. A Flutter key event
    // cannot execute structure history independently of that reference.
    await tapWorkspace(t, 'entry-aurora');
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pumpAndSettle();
    expect(api.undoRequests, isEmpty);
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'undo',
        action: MenuItemActionView.undo,
        enabled: true,
        reference: 'R-96',
      ),
    ];
    api.menuResults['R-96'] = () =>
        MenuResultView(action: 'undo', command: MenuItemActionView.undo);
    await select(t, await openItem(t, 'undo'));
    expect(api.undoRequests.single, (
      BigInt.from(84),
      StructureUndoDirectionView.undo,
    ));
  });

  testWidgets('Workspace 不在 build 内同步触发 onEditMenuChanged，状态变化仍通知菜单', (
    t,
  ) async {
    api.phase = AccessPhase.unlocked;
    final host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
    );
    addTearDown(host.dispose);
    var editMenuTicks = 0;

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(brightness: Brightness.light),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setParentState) => Workspace(
              host: host,
              onLock: () {},
              onEditMenuChanged: () => setParentState(() => editMenuTicks++),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(editMenuTicks, greaterThan(0));

    final beforeSelect = editMenuTicks;
    await tapWorkspace(t, 'entry-synthetic');
    expect(editMenuTicks, greaterThan(beforeSelect));
  });

  testWidgets('NativeMenuHost 不在 build 内每帧重复刷新，仅在路由/状态变化时刷新', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      const EventChannel('keeva/ui/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setMenuItems') {
        throw PlatformException(code: 'menuError');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'copy',
        action: MenuItemActionView.copy,
        enabled: true,
        reference: 'R-menu',
      ),
    ];
    final host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
    );
    addTearDown(host.dispose);
    final scale = ValueNotifier<double>(1.0);
    addTearDown(scale.dispose);
    final navigator = GlobalKey<NavigatorState>();

    final menuTree = NativeMenuHost(
      host: host,
      platform: const PlatformChannel(),
      contextForMenu: () => const NativeMenuContext(window: 'main'),
      onAction: (_) async {},
      child: const SizedBox.expand(),
    );

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        navigatorKey: navigator,
        theme: keevaTheme(brightness: Brightness.light),
        builder: (context, child) => ValueListenableBuilder<double>(
          valueListenable: scale,
          builder: (context, factor, _) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(factor)),
            child: child!,
          ),
        ),
        home: Scaffold(body: menuTree),
      ),
    );
    await t.pump();
    final initialSnapshots = api.menuContexts.length;
    expect(initialSnapshots, greaterThan(0));

    // Unrelated MediaQuery or widget rebuilds must NOT re-trigger queueRefresh/menuSnapshot.
    for (final nextScale in [1.1, 1.2, 1.3]) {
      scale.value = nextScale;
      t.element(find.byType(NativeMenuHost)).markNeedsBuild();
      await t.pump();
    }
    expect(api.menuContexts.length, initialSnapshots);

    // ModalRoute transition (push & pop) MUST refresh NativeMenuHost.
    unawaited(
      showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => const AlertDialog(content: Text('modal')),
      ),
    );
    await t.pumpAndSettle();
    final afterPush = api.menuContexts.length;
    expect(afterPush, greaterThan(initialSnapshots));
    expect(api.menuContexts.last.modal, isTrue);

    navigator.currentState!.pop();
    await t.pumpAndSettle();
    expect(api.menuContexts.length, greaterThan(afterPush));
    expect(api.menuContexts.last.modal, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets(
    '菜单 newVault 的 Switched 锁定仅保留一次 CreateVaultForm，后续非菜单 Switched 会重置表单',
    (t) async {
      api.menuItems = const [
        BoundMenuItemView(
          visible: true,
          id: 'newVault',
          action: MenuItemActionView.newVault,
          enabled: true,
          reference: 'R-new-switched',
        ),
      ];
      api.menuResults['R-new-switched'] = () {
        api.phase = AccessPhase.locked;
        api.uiHub.bump(access: true);
        api.uiHub.emitNotice(
          const GlobalNoticeView.locked(reason: LockReasonView.switched),
        );
        return const MenuResultView(
          action: 'newVault',
          command: MenuItemActionView.newVault,
        );
      };
      await setupMenu(t);
      await select(t, await openItem(t, 'newVault'));
      await t.tap(workspaceKey('create-dest-local'));
      await t.pumpAndSettle();
      expect(workspaceKey('create-name'), findsOneWidget);

      // One-shot token is already consumed; a second non-menu Switched lock must reset the form.
      api.uiHub.emitNotice(
        const GlobalNoticeView.locked(reason: LockReasonView.switched),
      );
      await t.pumpAndSettle();
      expect(workspaceKey('create-name'), findsNothing);
      expect(workspaceKey('password'), findsOneWidget);
    },
  );

  testWidgets('非菜单 Switched 锁定在 CreateVaultForm 打开时会重置并关闭表单', (t) async {
    await setupMenu(t);
    api.recent = const [];
    api.startup = null;
    await api.crateApiSessionLock();
    await t.pumpAndSettle();
    await tapWorkspace(t, 'create');
    await t.tap(workspaceKey('create-dest-local'));
    await t.pumpAndSettle();
    expect(workspaceKey('create-name'), findsOneWidget);

    api.uiHub.emitNotice(
      const GlobalNoticeView.locked(reason: LockReasonView.switched),
    );
    await t.pumpAndSettle();
    expect(workspaceKey('create-name'), findsNothing);
    expect(workspaceKey('create'), findsOneWidget);
  });

  testWidgets('工作区侧栏切换器点击新建密码库会锁定当前会话并保持新建表单', (t) async {
    await setupMenu(t);
    const secondRow = VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: 'workspace-b',
      displayName: '团队密码库',
      fileName: 'team.kdbx',
      directory: '/synthetic',
      kdbxMinor: 1,
      readOnly: false,
      canRevealInFileManager: true,
    );
    api.recent = [...api.recent, secondRow];
    api.uiHub.bump(access: true);
    await t.pumpAndSettle();

    await tapWorkspace(t, 'workspace-vault-switcher');
    await tapWorkspace(t, 'create-menu');

    expect(workspaceKey('entry-synthetic'), findsNothing);
    expect(workspaceKey('create-dest-local'), findsOneWidget);
  });

  testWidgets('工作区打开密码库远端浏览器点击在此新建密码库会锁定并携带远端目录打开新建表单', (t) async {
    api.stubConnections = const [
      ConnectionSummaryView(
        id: 'dav-synthetic',
        kind: ConnectionKindView.webDav,
        displayName: '合成 WebDAV',
        authExpired: false,
      ),
    ];
    await setupMenu(t);
    const secondRow = VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: 'workspace-b',
      displayName: '团队密码库',
      fileName: 'team.kdbx',
      directory: '/synthetic',
      kdbxMinor: 1,
      readOnly: false,
      canRevealInFileManager: true,
    );
    api.recent = [...api.recent, secondRow];
    api.uiHub.bump(access: true);
    await t.pumpAndSettle();

    await tapWorkspace(t, 'workspace-vault-switcher');
    await tapWorkspace(t, 'open');
    await tapWorkspace(t, 'connection-dav-synthetic');
    await tapWorkspace(t, 'remote-browser-menu');
    await tapWorkspace(t, 'browser-create-here');

    expect(workspaceKey('entry-synthetic'), findsNothing);
    expect(workspaceKey('create-name'), findsOneWidget);
    await t.enterText(workspaceKey('create-name'), 'RemoteNew');
    await t.enterText(workspaceKey('create-password'), 'synthetic');
    await t.enterText(workspaceKey('create-confirm'), 'synthetic');
    await t.pump();
    await t.tap(workspaceKey('create-step2-next'));
    await t.pumpAndSettle();
    await t.tap(workspaceKey('create-submit'));
    await t.pumpAndSettle();
    expect(
      api.createDestinations.single,
      const CreateDestinationView.remote(
        connectionId: 'dav-synthetic',
        folderPath: '/',
      ),
    );
  });
}
