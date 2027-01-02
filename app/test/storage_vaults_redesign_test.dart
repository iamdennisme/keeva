import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/create_vault.dart';
import 'package:keeva/pages/remote_sources.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/pages/workspace_view.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/session.dart' show CreateVaultOutcomeView;
import 'package:keeva/src/rust/api/session_views.dart'
    show CreateKeyFilePickOutcomeView, OpenErrorView;
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/api/workspace_draft.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/glyphs.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/remote_fixture.dart';
import 'support/l10n_test_helper.dart';

class _TestPlatform extends PlatformChannel {
  const _TestPlatform();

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

class _RedesignFixture extends RemoteFixture {
  @override
  WorkspaceStartView crateApiWorkspaceWorkspaceStart({int? navigationDepth}) =>
      WorkspaceStartView(
        totpEntries: 0,
        session: 's1',
        groups: const GroupNodeView(
          id: 'root',
          name: '个人主库',
          entryCount: 0,
          children: [],
          removeMenu: RemoveMenuKindView.moveToRecycle,
        ),
        recycleGroups: const [],
        tags: const [],
        scope: const BrowseScopeView(kind: ScopeKindView.all),
        weakRemoteVersion: false,
        totalEntries: 0,
        favoriteEntries: 0,
        passkeyEntries: 0,
      );

  @override
  DraftView? crateApiWorkspaceDraftWorkspaceResumeDraft({
    required String session,
  }) => null;

  @override
  BrowsePageView crateApiWorkspaceWorkspaceBrowse({
    required String session,
    required BrowseScopeView scope,
    required String query,
    required BrowseOrderView order,
    required bool descending,
    String? selectedId,
  }) => const BrowsePageView(
    groups: [],
    entries: [],
    total: 0,
    selectedMatches: false,
    inRecycle: false,
    totalEntries: 0,
    favoriteEntries: 0,
    totpEntries: 0,
    passkeyEntries: 0,
    showSections: false,
    removeMenu: RemoveMenuKindView.moveToRecycle,
  );
}

void main() {
  final api = _RedesignFixture();
  RustLib.initMock(api: api);

  setUp(() {
    api.resetRemote();
  });

  EffectHost makeHost(WidgetTester tester) {
    final host = EffectHost(
      const _TestPlatform(),
      observeSystemEvents: false,
      observeFileDrops: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
      clock: () => BigInt.from(12345),
    );
    addTearDown(host.dispose);
    return host;
  }

  Widget wrap(Widget child, {Size size = const Size(1100, 760)}) => MaterialApp(
    localizationsDelegates: kTestLocalizationsDelegates,
    supportedLocales: kTestSupportedLocales,
    locale: kTestLocaleZh,
    theme: keevaTheme(brightness: Brightness.light).copyWith(
      platform: size.width < KBreakpoint.medium
          ? TargetPlatform.android
          : TargetPlatform.macOS,
    ),
    builder: (context, inner) => KFocusVisibility(child: inner!),
    home: Scaffold(body: child),
  );

  VaultSummary localVault(
    String id,
    String name, {
    bool readOnly = false,
    UnavailableReasonView? reason,
    String? keyFileName,
  }) => VaultSummary(
    id: id,
    sourceKind: VaultSourceKindView.local,
    displayName: name,
    fileName: '$id.kdbx',
    directory: '/synthetic/Documents/Keeva',
    kdbxMinor: 1,
    readOnly: readOnly,
    unavailableReason: reason,
    keyFileName: keyFileName,
    canRevealInFileManager: true,
  );

  VaultSummary cloudVault(
    String id,
    String name, {
    required VaultSourceKindView kind,
    required String connectionId,
    required String sourceLabel,
  }) => VaultSummary(
    id: id,
    sourceKind: kind,
    sourceLabel: sourceLabel,
    connectionId: connectionId,
    displayName: name,
    fileName: '$id.kdbx',
    directory: '/Keeva',
    kdbxMinor: 1,
    readOnly: false,
    canRevealInFileManager: false,
  );

  testWidgets('设置拆分密码库与存储：云库显示图标、本机不显示图标、存储仅含云端且标记过期', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    final vLocal = localVault('v-local', '个人主库');
    final vCloud = cloudVault(
      'v-cloud',
      '家庭共享',
      kind: VaultSourceKindView.webDav,
      connectionId: 'dav-1',
      sourceLabel: '坚果云',
    );
    final vLost = localVault(
      'v-lost',
      '旧备份',
      reason: UnavailableReasonView.notFound,
    );
    api
      ..recent = [vLocal, vCloud, vLost]
      ..startup = 'v-local'
      ..phase = AccessPhase.unlocked
      ..connections = const [
        ConnectionSummaryView(
          id: 'dav-1',
          kind: ConnectionKindView.webDav,
          displayName: '坚果云',
          subtitle: 'dav.jianguoyun.com',
          authExpired: true,
        ),
        ConnectionSummaryView(
          id: 'dbx-1',
          kind: ConnectionKindView.dropbox,
          displayName: 'Dropbox',
          subtitle: 'user@example.test',
          authExpired: false,
        ),
      ];
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(AppSettingsPage(host: host, platform: const _TestPlatform())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-category-vaults')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-vaults-open')), findsOneWidget);
    expect(find.byKey(const Key('settings-vaults-create')), findsOneWidget);
    expect(
      find.byKey(const Key('settings-vault-status-v-local')),
      findsOneWidget,
    );
    expect(find.text('当前'), findsOneWidget);
    expect(find.text('不可用'), findsOneWidget);
    expect(
      find.byKey(const Key('settings-vault-source-v-local')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('settings-vault-source-v-cloud')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-category-storage')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-storage-add')), findsOneWidget);
    expect(find.text('dav.jianguoyun.com'), findsOneWidget);
    expect(find.text('user@example.test'), findsOneWidget);
    expect(
      find.byKey(const Key('settings-storage-expired-dav-1')),
      findsOneWidget,
    );
    expect(find.text('需重新授权'), findsOneWidget);
    expect(find.text('本机'), findsNothing);
    expect(find.text('个人主库'), findsNothing);
  });

  testWidgets('级联删除确认：有关联密码库时列出并标记当前库，无关联时使用精简文案', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    final vActive = cloudVault(
      'v-cloud',
      '家庭共享',
      kind: VaultSourceKindView.webDav,
      connectionId: 'dav-1',
      sourceLabel: '坚果云',
    );
    api
      ..recent = [vActive]
      ..startup = 'v-cloud'
      ..phase = AccessPhase.unlocked
      ..connections = const [
        ConnectionSummaryView(
          id: 'dav-1',
          kind: ConnectionKindView.webDav,
          displayName: '坚果云',
          subtitle: 'dav.jianguoyun.com',
          authExpired: false,
        ),
        ConnectionSummaryView(
          id: 'dbx-empty',
          kind: ConnectionKindView.dropbox,
          displayName: 'Dropbox',
          subtitle: 'empty@example.test',
          authExpired: false,
        ),
      ];
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(AppSettingsPage(host: host, platform: const _TestPlatform())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-category-storage')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-storage-more-dav-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage-delete-dav-1')));
    await tester.pumpAndSettle();
    final heading = find.text('以下密码库将一并移除');
    final footnote = find.text('不影响云端文件');
    expect(heading, findsOneWidget);
    expect(footnote, findsOneWidget);
    expect(find.byType(KConfirmation), findsOneWidget);
    expect(find.byType(KDialogShell), findsNothing);
    expect(
      tester
          .widget<KButton>(find.byKey(const Key('delete-connection-confirm')))
          .kind,
      KButtonKind.destructive,
    );
    final affectedRow = find.byKey(const Key('delete-affected-vault-v-cloud'));
    expect(affectedRow, findsOneWidget);
    expect(
      tester.getBottomLeft(heading).dy,
      lessThanOrEqualTo(tester.getTopLeft(affectedRow).dy),
    );
    expect(
      tester.getTopLeft(footnote).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(affectedRow).dy),
    );
    expect(
      find.descendant(of: affectedRow, matching: find.text('当前')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('delete-connection-cancel')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-storage-more-dbx-empty')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('settings-storage-delete-dbx-empty')),
    );
    await tester.pumpAndSettle();
    expect(find.text('仅从 Keeva 移除，不删除云端文件。'), findsOneWidget);
  });

  testWidgets('三步新建密码库：无步骤编号、点击即进、固定强度条、行内密钥文件选择', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    api.localCreateReply = (_, _) => const CreateVaultOutcomeView.created();
    final host = makeHost(tester);
    CreateKeyFilePickOutcomeView nextKeyPick =
        const CreateKeyFilePickOutcomeView.cancelled();
    await tester.pumpWidget(
      wrap(
        CreateVaultForm(
          host: host,
          remoteConnections: const [],
          onPickExistingKeyFile: () async => nextKeyPick,
          onCancel: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 / 2'), findsNothing);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.byKey(const Key('create-step1-next')), findsNothing);
    expect(find.byKey(const Key('create-pick-local-dir')), findsNothing);
    await tester.tap(find.byKey(const Key('create-dest-local')));
    await tester.pumpAndSettle();

    expect(find.text('2 / 2'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('create-chosen-location')),
        matching: find.text('本机'),
      ),
      findsOneWidget,
    );
    final meterEmptyHeight = tester.getSize(find.byType(KStrengthMeter)).height;
    expect(meterEmptyHeight, greaterThan(0));
    expect(
      tester
          .widget<KButton>(find.byKey(const Key('create-step2-next')))
          .onPressed,
      isNull,
    );

    await tester.enterText(find.byKey(const Key('create-name')), '测试主库');
    await tester.enterText(find.byKey(const Key('create-password')), 'pw-123');
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(KStrengthMeter)).height,
      meterEmptyHeight,
    );
    await tester.enterText(find.byKey(const Key('create-confirm')), 'pw-999');
    await tester.pumpAndSettle();
    expect(find.text('两次输入的主密码不一致'), findsOneWidget);
    expect(
      tester
          .widget<KButton>(find.byKey(const Key('create-step2-next')))
          .onPressed,
      isNull,
    );

    await tester.enterText(find.byKey(const Key('create-confirm')), 'pw-123');
    await tester.pumpAndSettle();
    expect(find.text('两次输入的主密码不一致'), findsNothing);
    await tester.tap(find.byKey(const Key('create-step2-next')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('create-key-file-detail-box')), findsNothing);
    expect(find.text('仅使用主密码解锁此密码库'), findsNothing);

    await tester.tap(find.byKey(const Key('create-key-mode-generate')));
    await tester.pumpAndSettle();
    expect(find.text('测试主库.keyx'), findsNothing);
    expect(
      find.byKey(const Key('create-key-local-only-notice')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('create-key-local-only-tip')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('create-key-local-only-popover')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('create-key-local-only-tip')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<KButton>(find.byKey(const Key('create-submit'))).onPressed,
      isNotNull,
    );

    // Cancelling existing key pick preserves the previous mode (generate).
    await tester.tap(find.byKey(const Key('create-key-mode-existing')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-chosen-key-file')), findsNothing);
    expect(find.text('existing.keyx'), findsNothing);
    expect(
      tester.widget<KButton>(find.byKey(const Key('create-submit'))).onPressed,
      isNotNull,
    );

    // Picking an existing key shows a separate chosen key-file bar below the 3 cards.
    nextKeyPick = const CreateKeyFilePickOutcomeView.picked(
      displayName: 'existing.keyx',
      directory: '/synthetic/Keys',
    );
    await tester.tap(find.byKey(const Key('create-key-mode-existing')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-chosen-key-file')), findsOneWidget);
    expect(
      find.byKey(const Key('create-pick-existing-key-file')),
      findsOneWidget,
    );
    expect(find.text('existing.keyx'), findsOneWidget);
    final noneH = tester
        .getSize(find.byKey(const Key('create-key-mode-none')))
        .height;
    final genH = tester
        .getSize(find.byKey(const Key('create-key-mode-generate')))
        .height;
    final existH = tester
        .getSize(find.byKey(const Key('create-key-mode-existing')))
        .height;
    expect(genH, noneH);
    expect(existH, noneH);
    expect(
      tester.widget<KButton>(find.byKey(const Key('create-submit'))).onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const Key('create-key-mode-generate')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-submit')));
    await tester.pumpAndSettle();
    expect(api.createRequests.single, (name: '测试主库', generateKeyFile: true));
  });

  testWidgets('解锁页：无密钥文件空密码置灰，有密钥文件可提交，丢失文件显示重新定位', (tester) async {
    final intents = <AccessIntent>[];
    final noKey = localVault('v1', '无密钥库');
    await tester.pumpWidget(
      wrap(
        UnlockPage(
          skipSplashHold: true,
          view: AccessView(
            phase: AccessPhase.locked,
            target: noKey,
            recent: [noKey],
            actions: const [
              AccessAction(
                kind: AccessIntentKind.unlockWithPassword,
                id: 'v1',
                enabled: true,
              ),
            ],
            autoQuickUnlockReady: false,
          ),
          onIntent: intents.add,
          onCreate: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<KButton>(find.byKey(const Key('unlock'))).onPressed,
      isNull,
    );

    final withKey = localVault('v1', '有密钥库', keyFileName: 'test.keyx');
    await tester.pumpWidget(
      wrap(
        UnlockPage(
          skipSplashHold: true,
          view: AccessView(
            phase: AccessPhase.locked,
            target: withKey,
            recent: [withKey],
            actions: const [
              AccessAction(
                kind: AccessIntentKind.unlockWithPassword,
                id: 'v1',
                enabled: true,
              ),
            ],
            autoQuickUnlockReady: false,
          ),
          onIntent: intents.add,
          onCreate: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<KButton>(find.byKey(const Key('unlock'))).onPressed,
      isNotNull,
    );

    final lost = localVault(
      'v-lost',
      '已移动库',
      reason: UnavailableReasonView.notFound,
    );
    await tester.pumpWidget(
      wrap(
        UnlockPage(
          skipSplashHold: true,
          view: AccessView(
            phase: AccessPhase.locked,
            target: lost,
            recent: [lost],
            actions: const [
              AccessAction(
                kind: AccessIntentKind.relocate,
                id: 'v-lost',
                enabled: true,
              ),
            ],
            recovery: const AccessRecoveryView(
              reason: UnavailableReasonView.notFound,
              actions: [
                RecoveryActionView(
                  kind: RecoveryActionKindView.relocate(),
                  id: 'v-lost',
                  enabled: true,
                  isPrimary: true,
                ),
                RecoveryActionView(
                  kind: RecoveryActionKindView.chooseAnother(),
                  enabled: true,
                  isPrimary: false,
                ),
              ],
            ),
            autoQuickUnlockReady: false,
          ),
          onIntent: intents.add,
          onCreate: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('relocate')), findsOneWidget);
    expect(
      find.textContaining('原路径：/synthetic/Documents/Keeva'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('relocate')));
    expect(intents.last.kind, AccessIntentKind.relocate);
    expect(intents.last.id, 'v-lost');
  });

  testWidgets('工作区头部：单库无切换箭头、多库有切换器、本机无图标仅云端显示图标', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final vLocal = localVault('v1', '个人主库');
    final vCloud = cloudVault(
      'v2',
      '团队云库',
      kind: VaultSourceKindView.dropbox,
      connectionId: 'dbx-1',
      sourceLabel: 'Dropbox',
    );
    api
      ..recent = [vLocal]
      ..startup = 'v1'
      ..phase = AccessPhase.unlocked;
    final host = makeHost(tester);

    await tester.pumpWidget(
      wrap(
        Workspace(host: host, target: vLocal, recent: [vLocal], onLock: () {}),
        size: const Size(1280, 800),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('workspace-vault-switcher')), findsNothing);
    expect(find.byKey(const Key('workspace-vault-source')), findsOneWidget);

    String? selectedVaultId;
    await tester.pumpWidget(
      wrap(
        Workspace(
          host: host,
          target: vCloud,
          recent: [vLocal, vCloud],
          accessActions: const [
            AccessAction(
              kind: AccessIntentKind.selectRecent,
              id: 'v1',
              enabled: true,
            ),
            AccessAction(
              kind: AccessIntentKind.selectRecent,
              id: 'v2',
              enabled: false,
            ),
          ],
          onSelectVault: (id) => selectedVaultId = id,
          onLock: () {},
        ),
        size: const Size(1280, 800),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('workspace-vault-switcher')), findsOneWidget);
    expect(find.byKey(const Key('workspace-vault-source')), findsOneWidget);

    await tester.tap(find.byKey(const Key('workspace-vault-switcher')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('info-v1')), findsNothing);
    expect(find.byKey(const Key('info-v2')), findsNothing);
    await tester.tap(find.byKey(const Key('recent-v1')));
    await tester.pumpAndSettle();
    expect(selectedVaultId, 'v1');
  });

  testWidgets('当前密码库常规页不再重复展示位置与移动入口', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 900);
    addTearDown(tester.view.reset);
    final vLocal = localVault('v-local', '个人主库');
    api
      ..recent = [vLocal]
      ..startup = 'v-local'
      ..phase = AccessPhase.unlocked;
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(
        AppSettingsPage(host: host, platform: const _TestPlatform()),
        size: const Size(1100, 900),
      ),
    );
    await tester.pumpAndSettle();

    final general = find.byKey(const Key('settings-category-general'));
    await tester.ensureVisible(general);
    await tester.pumpAndSettle();
    await tester.tap(general);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library-settings-name')), findsOneWidget);
    expect(find.byKey(const Key('library-settings-recycle')), findsOneWidget);
    expect(find.byKey(const Key('library-settings-location')), findsNothing);
    expect(find.text('文件名'), findsNothing);
  });

  testWidgets('独立设置窗口打开添加存储弹窗时头部按钮不出现关闭键且位置不变', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(
        AppSettingsPage(host: host, platform: const _TestPlatform()),
        size: const Size(1100, 760),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-category-storage')));
    await tester.pumpAndSettle();

    final addButton = find.byKey(const Key('settings-storage-add'));
    expect(find.byKey(const Key('settings-return')), findsNothing);
    final before = tester.getRect(addButton);

    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(find.text('添加存储'), findsOneWidget);
    expect(find.byKey(const Key('settings-return')), findsNothing);
    expect(tester.getRect(addButton), before);
  });

  testWidgets('KRemoteBrowser 渲染 Rust 解码面包屑并回传编码路径', (tester) async {
    String? requested;
    await tester.pumpWidget(
      wrap(
        KRemoteBrowser(
          connection: const ConnectionSummaryView(
            id: 'dav-1',
            kind: ConnectionKindView.webDav,
            displayName: '坚果云',
            authExpired: false,
          ),
          view: const RemoteBrowseView(
            connectionId: 'dav-1',
            folderPath: '/dav/sync%20place/%E4%B8%AD%E6%96%87',
            displayPath: '/sync place/中文',
            breadcrumbs: [
              RemoteBreadcrumbView(label: '坚果云', path: '/'),
              RemoteBreadcrumbView(
                label: 'sync place',
                path: '/dav/sync%20place',
              ),
              RemoteBreadcrumbView(
                label: '中文',
                path: '/dav/sync%20place/%E4%B8%AD%E6%96%87',
              ),
            ],
            entries: [],
          ),
          onFolder: (path) => requested = path,
          onVault: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('dav'), findsNothing);
    expect(find.text('sync place'), findsOneWidget);
    expect(find.text('中文'), findsOneWidget);
    await tester.tap(find.text('sync place'));
    await tester.pumpAndSettle();
    expect(requested, '/dav/sync%20place');
  });

  testWidgets('CreateVaultForm 通用错误使用 Toast，重名错误返回第二步并在名称框行内提示', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(
        CreateVaultForm(
          host: host,
          remoteConnections: const [],
          onCancel: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final beforeTop = tester
        .getTopLeft(find.byKey(const Key('create-dest-local')))
        .dy;

    await tester.pumpWidget(
      wrap(
        CreateVaultForm(
          host: host,
          error: '创建失败，请检查权限',
          errorCode: OpenErrorView.permissionDenied,
          errorSeq: 1,
          remoteConnections: const [],
          onCancel: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-floating-error')), findsNothing);
    expect(find.byType(KStatusToast), findsOneWidget);
    expect(find.text('创建失败，请检查权限'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('create-dest-local'))).dy,
      beforeTop,
    );

    await tester.tap(find.byKey(const Key('create-dest-local')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('create-name')), '重复库');
    await tester.enterText(find.byKey(const Key('create-password')), 'pw-123');
    await tester.enterText(find.byKey(const Key('create-confirm')), 'pw-123');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-step2-next')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-key-mode-none')), findsOneWidget);

    await tester.pumpWidget(
      wrap(
        CreateVaultForm(
          host: host,
          error: '文件已存在，请更换文件名',
          errorCode: OpenErrorView.alreadyExists,
          errorSeq: 2,
          remoteConnections: const [],
          onCancel: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-name')), findsOneWidget);
    expect(find.text('该位置已存在同名密码库，请修改名称或更换保存位置'), findsOneWidget);
    expect(find.byKey(const Key('create-floating-error')), findsNothing);
  });

  testWidgets('RemoteFolderPick 展示解码后路径并提交编码协议路径', (tester) async {
    const conn = ConnectionSummaryView(
      id: 'dav-1',
      kind: ConnectionKindView.webDav,
      displayName: '坚果云',
      authExpired: false,
    );
    const pick = RemoteFolderPick(
      connection: conn,
      folderPath:
          '/dav/%E6%88%91%E7%9A%84%E5%9D%9A%E6%9E%9C%E4%BA%91/sync%20place',
      displayPath: '/我的坚果云/sync place',
    );
    await tester.pumpWidget(
      wrap(
        CreateVaultForm(
          host: makeHost(tester),
          remoteConnections: const [conn],
          initialDestination: pick,
          onPickRemoteFolder: (_) async => pick,
          onCancel: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('坚果云 · /我的坚果云/sync place'), findsOneWidget);
    expect(find.textContaining('%E6'), findsNothing);
    expect(find.textContaining('/dav/'), findsNothing);

    await tester.tap(find.byKey(const Key('create-change-location')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-dest-dav-1')), findsOneWidget);
    expect(find.textContaining('%E6'), findsNothing);
    await tester.tap(find.byKey(const Key('create-dest-dav-1')));
    await tester.pumpAndSettle();
    expect(find.text('坚果云 · /我的坚果云/sync place'), findsOneWidget);
    expect(find.textContaining('%E6'), findsNothing);
  });

  testWidgets('KRemoteBrowser 切换目录时延迟 180ms 显示 loading', (tester) async {
    const conn = ConnectionSummaryView(
      id: 'dav-1',
      kind: ConnectionKindView.webDav,
      displayName: '坚果云',
      authExpired: false,
    );
    const existingView = RemoteBrowseView(
      connectionId: 'dav-1',
      folderPath: '/dav/',
      displayPath: '/',
      breadcrumbs: [RemoteBreadcrumbView(label: '坚果云', path: '/')],
      entries: [
        RemoteEntryView(
          path: '/dav/sync%20place',
          displayName: 'sync place',
          kind: RemoteEntryKindView.folder,
        ),
      ],
    );
    Widget buildBrowser({required bool loading}) => wrap(
      KRemoteBrowser(
        connection: conn,
        view: existingView,
        loading: loading,
        onFolder: (_) {},
        onVault: (_) {},
      ),
    );
    await tester.pumpWidget(buildBrowser(loading: false));
    await tester.pump();
    expect(find.text('sync place'), findsOneWidget);
    expect(find.byKey(const Key('remote-loading')), findsNothing);

    await tester.pumpWidget(buildBrowser(loading: true));
    await tester.pump();
    expect(find.text('sync place'), findsOneWidget);
    expect(find.byKey(const Key('remote-loading')), findsNothing);

    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('remote-loading')), findsOneWidget);

    await tester.pumpWidget(buildBrowser(loading: false));
    await tester.pump();
    expect(find.byKey(const Key('remote-loading')), findsNothing);
  });

  testWidgets('密码库与存储页展示 OneDrive 来源图标并支持过期重新授权与级联删除', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    final vOnedrive = cloudVault(
      'v-onedrive',
      '企业云库',
      kind: VaultSourceKindView.oneDrive,
      connectionId: 'od-1',
      sourceLabel: 'OneDrive',
    );
    api
      ..recent = [vOnedrive]
      ..startup = 'v-onedrive'
      ..phase = AccessPhase.unlocked
      ..connections = const [
        ConnectionSummaryView(
          id: 'od-1',
          kind: ConnectionKindView.oneDrive,
          displayName: 'OneDrive',
          subtitle: 'synthetic@contoso.test',
          authExpired: true,
        ),
      ];
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(AppSettingsPage(host: host, platform: const _TestPlatform())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-category-vaults')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('settings-vault-source-v-onedrive')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-category-storage')));
    await tester.pumpAndSettle();
    expect(find.text('synthetic@contoso.test'), findsOneWidget);
    expect(
      find.byKey(const Key('settings-storage-expired-od-1')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-storage-more-od-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage-reauth-od-1')));
    await tester.pumpAndSettle();
    expect(api.reauthorizations, ['od-1']);
    expect(api.reauthorizedProviders, [OAuthProviderKindView.oneDrive]);

    await tester.tap(find.byKey(const Key('settings-storage-more-od-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage-delete-od-1')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('delete-affected-vault-v-onedrive')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('delete-connection-confirm')));
    await tester.pumpAndSettle();
    expect(api.deletions, ['od-1']);
  });

  testWidgets('移除密码库确认：与删除存储统一垃圾桶圆标和内嵌摘要卡，文案保持精简', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    final current = localVault('v-current', '个人主库');
    api
      ..recent = [current]
      ..startup = 'v-current'
      ..phase = AccessPhase.unlocked;
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(AppSettingsPage(host: host, platform: const _TestPlatform())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-category-vaults')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-vault-more-v-current')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-vault-remove-v-current')));
    await tester.pumpAndSettle();

    final confirmFinder = find.byKey(
      const Key('settings-vault-remove-confirm-v-current'),
    );
    expect(confirmFinder, findsOneWidget);
    final confirm = tester.widget<KConfirmation>(confirmFinder);
    expect(confirm.glyph, Glyph.trash);
    expect(confirm.subject, isNull);
    expect(confirm.detail, isNull);
    final footnote = find.text('不删除本机文件');
    expect(footnote, findsOneWidget);
    final itemRow = find.byKey(const Key('remove-vault-item-v-current'));
    expect(itemRow, findsOneWidget);
    expect(
      tester.getTopLeft(footnote).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(itemRow).dy),
    );
    expect(
      find.descendant(of: itemRow, matching: find.text('当前')),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(KButton, '移除'));
    await tester.pumpAndSettle();
    expect(
      api.intents.any(
        (intent) =>
            intent.kind == AccessIntentKind.forgetRecent &&
            intent.id == 'v-current',
      ),
      isTrue,
    );
  });

  testWidgets('设置页 OAuth 重新授权抛出 RemoteErrorView 时弹出本地化错误提示', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    api
      ..connections = const [
        ConnectionSummaryView(
          id: 'od-1',
          kind: ConnectionKindView.oneDrive,
          displayName: 'OneDrive',
          subtitle: 'synthetic@contoso.test',
          authExpired: true,
        ),
      ]
      ..onedriveReply = () async {
        throw RemoteErrorView.busy;
      };
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(AppSettingsPage(host: host, platform: const _TestPlatform())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-category-storage')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage-more-od-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage-reauth-od-1')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('连接正在使用，请稍后重试'), findsOneWidget);
    expect(api.reauthorizations, ['od-1']);
  });

  testWidgets('设置页 OAuth 重新授权抛出未知异常时弹出兜底错误提示', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    api
      ..connections = const [
        ConnectionSummaryView(
          id: 'od-1',
          kind: ConnectionKindView.oneDrive,
          displayName: 'OneDrive',
          subtitle: 'synthetic@contoso.test',
          authExpired: true,
        ),
      ]
      ..onedriveReply = () async {
        throw Exception('synthetic');
      };
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(AppSettingsPage(host: host, platform: const _TestPlatform())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-category-storage')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage-more-od-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage-reauth-od-1')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('重新授权失败，请稍后重试'), findsOneWidget);
    expect(api.reauthorizations, ['od-1']);
  });

  testWidgets('锁定态设置页隐藏密码库与存储分类', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1100, 760);
    addTearDown(tester.view.reset);
    final vLocal = localVault('v-local', '个人主库');
    api
      ..recent = [vLocal]
      ..startup = 'v-local'
      ..phase = AccessPhase.locked;
    final host = makeHost(tester);
    await tester.pumpWidget(
      wrap(AppSettingsPage(host: host, platform: const _TestPlatform())),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-category-vaults')), findsNothing);
    expect(find.byKey(const Key('settings-category-storage')), findsNothing);
    expect(find.byKey(const Key('settings-locked-notice')), findsOneWidget);
  });
}
