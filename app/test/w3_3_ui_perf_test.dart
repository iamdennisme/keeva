import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart'
    show Layer, ContainerLayer, ShaderMaskLayer;
import 'package:flutter/services.dart'
    show EventChannel, LogicalKeyboardKey, MethodCall, MethodChannel;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64Util;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_shell.dart';
import 'package:keeva/pages/autofill_settings.dart';
import 'package:keeva/pages/native_menu.dart';
import 'package:keeva/pages/shared/entry_badge.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/pages/vault_picker_menu.dart';
import 'package:keeva/pages/workspace_list_rows.dart';
import 'package:keeva/pages/workspace_models.dart';
import 'package:keeva/pages/workspace_navigation_rows.dart';
import 'package:keeva/pages/workspace_structure_menus.dart';
import 'package:keeva/pages/workspace_totp_list.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/menu.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/totp.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/structure_fixture.dart';
import 'support/workspace_fixture.dart';

class _PerfFixture extends WorkspaceStructureFixture {
  int totpFetchCalls = 0;
  int autofillViewCalls = 0;
  int menuSnapshotCalls = 0;
  final Set<String> invalidTotpIds = {};
  DateTime Function()? clock;

  @override
  AutofillView crateApiAutofillAutofillView() {
    autofillViewCalls++;
    return const AutofillView(
      enabled: true,
      listening: true,
      busy: false,
      clientIds: [],
    );
  }

  @override
  MenuSnapshotView crateApiMenuMenuSnapshot({
    required MenuContextView context,
  }) {
    menuSnapshotCalls++;
    final snapshot = super.crateApiMenuMenuSnapshot(context: context);
    return MenuSnapshotView(
      items: snapshot.items,
      result: CommandResultView(
        stateSeq: BigInt.zero,
        changed: false,
        domains: const [],
        events: const [],
      ),
    );
  }

  @override
  List<EntryTotpCodeView> crateApiTotpWorkspaceReadTotpCodes({
    required String session,
    required List<String> ids,
  }) {
    totpFetchCalls++;
    final nowMs = (clock?.call() ?? DateTime.now()).millisecondsSinceEpoch;
    final validUntil = ((nowMs ~/ 30000) + 1) * 30000;
    return [
      for (final id in ids)
        if (!invalidTotpIds.contains(id))
          EntryTotpCodeView(
            id: id,
            code: TotpCodeView(
              code: '482913',
              validUntilMs: PlatformInt64Util.from(validUntil),
              period: 30,
              digits: 6,
            ),
          ),
    ];
  }
}

class _FakeAndroidFillBridge extends AndroidFillBridge {
  const _FakeAndroidFillBridge();

  @override
  Future<AndroidFillStatus?> getSystemFillStatus() async =>
      const AndroidFillStatus(autofillEnabled: true);
}

class _NoopPlatform extends PlatformChannel {
  const _NoopPlatform();

  @override
  Stream<DroppedFile> fileDrops() => const Stream.empty();

  @override
  Stream<String> menuSelections() => const Stream.empty();

  @override
  Future<void> setMenuItems(
    Map<String, bool> items, {
    Map<String, String> references = const {},
    Map<String, bool> visibility = const {},
  }) async {}
}

class _CountingBody extends StatefulWidget {
  const _CountingBody({required this.controller, required this.onInit});

  final ScrollController controller;
  final VoidCallback onInit;

  @override
  State<_CountingBody> createState() => _CountingBodyState();
}

class _CountingBodyState extends State<_CountingBody> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: widget.controller,
    itemCount: 40,
    itemBuilder: (_, i) => SizedBox(height: 60, child: Text('Row $i')),
  );
}

int _countShaderMaskLayers(Layer? root) {
  if (root == null) return 0;
  var count = root is ShaderMaskLayer ? 1 : 0;
  if (root is ContainerLayer) {
    var child = root.firstChild;
    while (child != null) {
      count += _countShaderMaskLayers(child);
      child = child.nextSibling;
    }
  }
  return count;
}

Widget _app({
  required Widget home,
  TargetPlatform platform = TargetPlatform.macOS,
}) => MaterialApp(
  theme: keevaTheme(brightness: Brightness.light, platform: platform),
  home: home,
);

void main() {
  final api = _PerfFixture();
  RustLib.initMock(api: api);

  setUp(() {
    api
      ..resetStructure()
      ..totpFetchCalls = 0
      ..autofillViewCalls = 0
      ..menuSnapshotCalls = 0
      ..invalidTotpIds.clear()
      ..clock = null
      ..phase = AccessPhase.locked;
  });

  testWidgets('re-lock sets skipSplashHold true on UnlockPage', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final updates = StreamController<UiUpdateView>.broadcast();
    addTearDown(updates.close);
    api.phase = AccessPhase.locked;
    final host = EffectHost(
      const _NoopPlatform(),
      observeSystemEvents: false,
      attachUiFn: (_) => updates.stream,
      takeUiBootstrapFn: (_) => UiBootstrapView(
        stateSeq: BigInt.zero,
        pendingNotices: const [],
        isReattach: false,
      ),
      detachUiFn: (_) {},
    );
    addTearDown(host.dispose);

    await t.pumpWidget(
      _app(
        home: AppShell(host: host, platform: const _NoopPlatform()),
      ),
    );
    await t.pump();
    expect(
      t.widget<UnlockPage>(find.byType(UnlockPage)).skipSplashHold,
      isFalse,
    );

    // Unlock then re-lock.
    api.phase = AccessPhase.unlocked;
    updates.add(
      UiUpdateView(
        stateSeq: BigInt.from(1),
        changed: true,
        domains: const [UiDomainView.access],
        events: const [],
      ),
    );
    await t.pump();
    expect(find.byType(UnlockPage), findsNothing);

    api.phase = AccessPhase.locked;
    updates.add(
      UiUpdateView(
        stateSeq: BigInt.from(2),
        changed: true,
        domains: const [UiDomainView.access],
        events: const [],
      ),
    );
    await t.pump();
    expect(
      t.widget<UnlockPage>(find.byType(UnlockPage)).skipSplashHold,
      isTrue,
    );
  });

  testWidgets(
    'P5: WorkspaceTotpList with 499 valid + 1 invalid does 0 refetch/s and isolates tick rebuilds',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(800, 900);
      addTearDown(t.view.reset);

      var now = DateTime.utc(
        2026,
        12,
        24,
        12,
        0,
        1,
      ); // 29 s left in 30 s window
      api.clock = () => now;
      api.invalidTotpIds.add('invalid-0');

      final entries = [
        for (var i = 0; i < 499; i++)
          browseEntry(
            id: 'valid-$i',
            groupId: 'root',
            groupName: '',
            titleSection: 'V',
            title: 'Service $i',
            username: 'user$i@example.invalid',
          ),
        browseEntry(
          id: 'invalid-0',
          groupId: 'root',
          groupName: '',
          titleSection: 'I',
          title: 'Broken Entry',
          username: 'broken@example.invalid',
        ),
      ];

      final scroll = ScrollController();
      final search = TextEditingController();
      final searchFocus = FocusNode();
      final drawerFocus = FocusNode();
      final newFocus = FocusNode();
      addTearDown(() {
        scroll.dispose();
        search.dispose();
        searchFocus.dispose();
        drawerFocus.dispose();
        newFocus.dispose();
      });

      await t.pumpWidget(
        _app(
          home: Scaffold(
            body: WorkspaceTotpList(
              model: WorkspaceListModel(
                session: 'p5-session',
                scope: const BrowseScopeView(kind: ScopeKindView.totp),
                order: BrowseOrderView.title,
                descending: false,
                canWrite: true,
                canAscend: false,
                inRecycle: false,
                compact: false,
                single: false,
                rail: false,
                selectedEntryId: 'valid-0',
                clock: () => now,
              ),
              controls: WorkspaceListControls(
                searchController: search,
                searchFocus: searchFocus,
                drawerFocus: drawerFocus,
                newEntryFocus: newFocus,
                scrollController: scroll,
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
                onSubmitUndo: (_, _) {},
                onOpenStructure: (_) {},
                onRetry: () {},
              ),
              entries: entries,
              query: '',
              padding: EdgeInsets.zero,
            ),
          ),
        ),
      );
      await t.pump();
      expect(api.totpFetchCalls, 1);

      var listRebuilds = 0;
      var badgeRebuilds = 0;
      var ringRebuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        final widget = element.widget;
        if (widget is WorkspaceTotpList) listRebuilds++;
        if (widget is EntryBadge) badgeRebuilds++;
        if (widget is KTotpRing) ringRebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      // Advance 10 s inside the same 30 s period: 0 refetch, 0 list/badge rebuilds.
      for (var s = 0; s < 10; s++) {
        now = now.add(const Duration(seconds: 1));
        await t.pump(const Duration(seconds: 1));
      }
      expect(api.totpFetchCalls, 1);
      expect(listRebuilds, 0);
      expect(badgeRebuilds, 0);
      expect(ringRebuilds, greaterThan(0));

      // Advance into urgent window (<= 5 s remaining) and verify selected card flips to errorContainer.
      now = DateTime.utc(2026, 12, 24, 12, 0, 27);
      await t.pump(const Duration(seconds: 1));
      final selectedGesture = t.widget<GestureDetector>(
        find.byKey(const Key('entry-valid-0')),
      );
      final selectedContainer = selectedGesture.child! as Container;
      final decoration = selectedContainer.decoration! as BoxDecoration;
      final expectedColors = keevaColors(
        brightness: Brightness.light,
        highContrast: false,
      );
      expect(decoration.color, expectedColors.errorContainer);

      // Advance across period boundary: exactly 1 refetch.
      now = DateTime.utc(2026, 12, 24, 12, 0, 31);
      await t.pump(const Duration(seconds: 4));
      expect(api.totpFetchCalls, 2);
    },
  );

  testWidgets(
    'P5: WorkspaceTotpList with only invalid entries schedules no refetch loop',
    (t) async {
      var now = DateTime.utc(2026, 12, 24, 12, 0, 1);
      api.clock = () => now;
      api.invalidTotpIds.add('bad-1');
      final scroll = ScrollController();
      final search = TextEditingController();
      final searchFocus = FocusNode();
      final drawerFocus = FocusNode();
      final newFocus = FocusNode();
      addTearDown(() {
        scroll.dispose();
        search.dispose();
        searchFocus.dispose();
        drawerFocus.dispose();
        newFocus.dispose();
      });

      await t.pumpWidget(
        _app(
          home: Scaffold(
            body: WorkspaceTotpList(
              model: WorkspaceListModel(
                session: 'p5-invalid',
                scope: const BrowseScopeView(kind: ScopeKindView.totp),
                order: BrowseOrderView.title,
                descending: false,
                canWrite: false,
                canAscend: false,
                inRecycle: false,
                compact: true,
                single: true,
                rail: false,
                clock: () => now,
              ),
              controls: WorkspaceListControls(
                searchController: search,
                searchFocus: searchFocus,
                drawerFocus: drawerFocus,
                newEntryFocus: newFocus,
                scrollController: scroll,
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
                onSubmitUndo: (_, _) {},
                onOpenStructure: (_) {},
                onRetry: () {},
              ),
              entries: [
                browseEntry(
                  id: 'bad-1',
                  groupId: 'root',
                  groupName: '',
                  titleSection: 'B',
                  title: 'Broken',
                ),
              ],
              query: '',
              padding: EdgeInsets.zero,
            ),
          ),
        ),
      );
      await t.pump();
      expect(api.totpFetchCalls, 1);

      for (var i = 0; i < 10; i++) {
        now = now.add(const Duration(seconds: 1));
        await t.pump(const Duration(seconds: 1));
      }
      expect(api.totpFetchCalls, 1);
    },
  );

  testWidgets(
    'P7: KScrollUnderBar skips ShaderMask/ShaderMaskLayer at scroll top and preserves body state',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 800);
      addTearDown(t.view.reset);

      final controller = ScrollController();
      addTearDown(controller.dispose);
      var initCount = 0;

      await t.pumpWidget(
        _app(
          home: Scaffold(
            body: KScrollUnderBar(
              header: const SizedBox(height: 56, child: Text('Header')),
              body: _CountingBody(
                controller: controller,
                onInit: () => initCount++,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byType(ShaderMask), findsNothing);
      expect(_countShaderMaskLayers(t.binding.renderViews.first.debugLayer), 0);
      expect(initCount, 1);

      controller.jumpTo(60);
      await t.pumpAndSettle();
      expect(find.byType(ShaderMask), findsOneWidget);
      expect(
        _countShaderMaskLayers(t.binding.renderViews.first.debugLayer),
        greaterThan(0),
      );
      expect(controller.offset, 60);
      expect(initCount, 1);

      controller.jumpTo(0);
      await t.pumpAndSettle();
      expect(find.byType(ShaderMask), findsNothing);
      expect(_countShaderMaskLayers(t.binding.renderViews.first.debugLayer), 0);
      expect(initCount, 1);
    },
  );

  testWidgets(
    'P7: Desktop NavigationTagRow builds 1000 tags lazily with 0 FocusNodes when closed',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 800);
      addTearDown(t.view.reset);

      final tags = [for (var i = 0; i < 1000; i++) 'tag-$i'];
      await t.pumpWidget(
        _app(
          platform: TargetPlatform.macOS,
          home: Scaffold(
            body: NavigationTagRow(
              tags: tags,
              scope: const BrowseScopeView(kind: ScopeKindView.all),
              rail: false,
              drawer: false,
              onOpenTagSheet: () {},
              onNavigateScope: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      final menuFinder = find.byWidgetPredicate((w) => w is KOptionMenu);
      expect(KOptionMenu.debugAllocatedRowFocusCount(t.state(menuFinder)), 0);

      await t.tap(find.byKey(const Key('workspace-tags')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('workspace-tag-tag-0')), findsOneWidget);
      expect(
        KOptionMenu.debugAllocatedRowFocusCount(t.state(menuFinder)),
        1000,
      );

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(KOptionMenu.debugAllocatedRowFocusCount(t.state(menuFinder)), 0);
    },
  );

  testWidgets(
    'P7: Desktop VaultPickerMenu allocates 0 item FocusNodes when closed',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 800);
      addTearDown(t.view.reset);

      final recent = [
        for (var i = 0; i < 20; i++)
          VaultSummary(
            id: 'vault-$i',
            displayName: 'Vault $i',
            fileName: 'vault-$i.kdbx',
            directory: '/synthetic',
            readOnly: false,
            sourceKind: VaultSourceKindView.local,
            canRevealInFileManager: true,
          ),
      ];
      final pickerKey = GlobalKey<VaultPickerMenuState>();
      await t.pumpWidget(
        _app(
          platform: TargetPlatform.macOS,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: VaultPickerMenu(
                key: pickerKey,
                target: recent.first,
                recent: recent,
                actions: const [],
                busy: false,
                canOpen: true,
                onSelectRecent: (_) {},
                onOpenSource: () {},
                onCreateVault: () {},
                onIntent: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(pickerKey.currentState!.allocatedItemFocusCount, 0);

      await t.tap(find.byKey(const Key('vault-trigger')));
      await t.pumpAndSettle();
      expect(pickerKey.currentState!.allocatedItemFocusCount, greaterThan(0));

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(pickerKey.currentState!.allocatedItemFocusCount, 0);
    },
  );

  testWidgets(
    'P6: Android AppShell instantiates 0 browser presenters and skips autofillView()',
    (t) async {
      final updates = StreamController<UiUpdateView>.broadcast();
      addTearDown(updates.close);
      final host = EffectHost(
        const _NoopPlatform(),
        observeSystemEvents: false,
        attachUiFn: (_) => updates.stream,
        takeUiBootstrapFn: (_) => UiBootstrapView(
          stateSeq: BigInt.zero,
          pendingNotices: const [],
          isReattach: false,
        ),
        detachUiFn: (_) {},
      );
      addTearDown(host.dispose);

      final shellKey = GlobalKey<AppShellState>();
      await t.pumpWidget(
        _app(
          platform: TargetPlatform.android,
          home: AppShell(
            key: shellKey,
            host: host,
            platform: const _NoopPlatform(),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(shellKey.currentState!.hasBrowserPresenters, isFalse);
      expect(api.autofillViewCalls, 0);

      updates.add(
        UiUpdateView(
          stateSeq: BigInt.from(1),
          changed: true,
          domains: const [UiDomainView.autofill],
          events: const [],
        ),
      );
      await t.pumpAndSettle();
      expect(api.autofillViewCalls, 0);
    },
  );

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets(
      'P6: NativeMenuHost on $platform makes 0 background menuSnapshot calls on focus/text changes',
      (t) async {
        final messenger = t.binding.defaultBinaryMessenger;
        const channel = MethodChannel('keeva/ui');
        messenger.setMockMethodCallHandler(
          channel,
          (MethodCall _) async => null,
        );
        messenger.setMockStreamHandler(
          const EventChannel('keeva/ui/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final host = EffectHost(
          const PlatformChannel(),
          observeSystemEvents: false,
        );
        addTearDown(host.dispose);
        final focusA = FocusNode();
        final focusB = FocusNode();
        final controller = TextEditingController();
        addTearDown(() {
          focusA.dispose();
          focusB.dispose();
          controller.dispose();
        });
        final actions = <MenuItemActionView>[];
        api.menuItems = const [
          BoundMenuItemView(
            visible: true,
            id: 'newEntry',
            action: MenuItemActionView.newEntry,
            enabled: true,
            reference: 'R-newEntry',
          ),
        ];
        api.menuResults['R-newEntry'] = () => MenuResultView(
          command: MenuItemActionView.newEntry,
          result: unchanged,
        );

        await t.pumpWidget(
          _app(
            platform: platform,
            home: Scaffold(
              body: NativeMenuHost(
                host: host,
                platform: const PlatformChannel(),
                contextForMenu: () => const NativeMenuContext(window: 'main'),
                onCommand: (cmd) async => actions.add(cmd),
                child: Column(
                  children: [
                    TextField(focusNode: focusA, controller: controller),
                    TextField(focusNode: focusB),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        for (var i = 0; i < 10; i++) {
          focusA.requestFocus();
          await t.pump();
          controller.text = 'text-$i';
          await t.pump();
          focusB.requestFocus();
          await t.pump();
        }
        expect(api.menuSnapshotCalls, 0);

        // On-demand shortcut still calls menuSnapshot and dispatches the command.
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyN);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        expect(api.menuSnapshotCalls, 1);
        expect(actions, [MenuItemActionView.newEntry]);
      },
    );
  }

  testWidgets(
    'Context menu gating follows input capability (narrow desktop vs wide Android tablet)',
    (t) async {
      final entry = browseEntry(
        id: 'ctx-1',
        groupId: 'root',
        groupName: '',
        titleSection: 'C',
        title: 'Entry',
        username: 'u@example.invalid',
      );
      final scroll = ScrollController();
      final search = TextEditingController();
      final searchFocus = FocusNode();
      final drawerFocus = FocusNode();
      final newFocus = FocusNode();
      addTearDown(() {
        scroll.dispose();
        search.dispose();
        searchFocus.dispose();
        drawerFocus.dispose();
        newFocus.dispose();
      });

      Widget buildPair({
        required TargetPlatform platform,
        required bool compact,
      }) => _app(
        platform: platform,
        home: Scaffold(
          body: Column(
            children: [
              WorkspaceListEntryRow(
                entry: entry,
                scope: const BrowseScopeView(kind: ScopeKindView.all),
                query: '',
                compact: compact,
                canWrite: true,
                selected: false,
                section: null,
                session: 's',
                refreshToken: 0,
                savedEntryKey: GlobalKey(),
                savedEntryId: null,
                onTap: () {},
                onOpenStructure: (_) {},
              ),
              Expanded(
                child: WorkspaceTotpList(
                  model: WorkspaceListModel(
                    session: 's',
                    scope: const BrowseScopeView(kind: ScopeKindView.totp),
                    order: BrowseOrderView.title,
                    descending: false,
                    canWrite: true,
                    canAscend: false,
                    inRecycle: false,
                    compact: compact,
                    single: compact,
                    rail: false,
                  ),
                  controls: WorkspaceListControls(
                    searchController: search,
                    searchFocus: searchFocus,
                    drawerFocus: drawerFocus,
                    newEntryFocus: newFocus,
                    scrollController: scroll,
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
                    onSubmitUndo: (_, _) {},
                    onOpenStructure: (_) {},
                    onRetry: () {},
                  ),
                  entries: [entry],
                  query: '',
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ),
      );

      // Narrow macOS desktop: both wrap in EntryStructureMenu.
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(500, 800);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        buildPair(platform: TargetPlatform.macOS, compact: true),
      );
      await t.pump();
      expect(find.byType(EntryStructureMenu), findsNWidgets(2));

      // Wide Android tablet: neither wraps in EntryStructureMenu.
      t.view.physicalSize = const Size(1200, 800);
      await t.pumpWidget(
        buildPair(platform: TargetPlatform.android, compact: false),
      );
      await t.pumpAndSettle();
      expect(find.byType(EntryStructureMenu), findsNothing);
    },
  );

  testWidgets(
    'AutofillSettings follows Theme.of(context).platform without debug override',
    (t) async {
      final host = EffectHost(
        const PlatformChannel(),
        observeSystemEvents: false,
      );
      addTearDown(host.dispose);
      await t.pumpWidget(
        _app(
          platform: TargetPlatform.android,
          home: Scaffold(
            body: AutofillSettings(
              host: host,
              onBusyChanged: (_) {},
              androidBridge: const _FakeAndroidFillBridge(),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('android-autofill-status')), findsOneWidget);
    },
  );
}
