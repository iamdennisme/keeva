// Headless promotional screenshot renderer for open-source documentation.
// Uses strictly synthetic .example data and never requests revealed values.
// Run via `make showcase` (or `make shots` with SHOTS_DIR set).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show EventChannel, MethodChannel;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64Util;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/generator.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/totp.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart'
    show KAmbientCanvas, KFocusVisibility, KWindowChrome;
import 'package:material_ui/material_ui.dart';

import '../test/support/credentials_fixture.dart';
import '../test/support/remote_fixture.dart';
import '../test/support/remote_harness.dart';
import '../test/support/workspace_harness.dart';

import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_shell.dart';

import 'shot_fonts.dart';
import '../test/support/l10n_test_helper.dart';

const _destination = String.fromEnvironment('SHOTS_DIR');

const _showcaseLocaleArg = String.fromEnvironment(
  'SHOWCASE_LOCALE',
  defaultValue: 'zh',
);
final _isEnglishShowcase = _showcaseLocaleArg.toLowerCase().startsWith('en');
final _showcaseLocale = _isEnglishShowcase ? kTestLocaleEn : kTestLocaleZh;
String _sc(String zh, String en) => _isEnglishShowcase ? en : zh;

const _desktopSize = Size(1240, 760);
const _mobileSize = Size(412, 915);

const _macosInsets = WindowInsets(
  topInset: 28,
  extendsIntoTitlebar: true,
  controlRects: [
    Rect.fromLTWH(12, 8, 12, 12),
    Rect.fromLTWH(32, 8, 12, 12),
    Rect.fromLTWH(52, 8, 12, 12),
  ],
);

const _winInsets = WindowInsets(
  topInset: 32,
  extendsIntoTitlebar: true,
  isMaximized: false,
  controlRects: [Rect.fromLTWH(1240 - 138, 0, 138, 32)],
);

Future<void> _loadFonts() => loadShotFonts(
  includeMenlo: true,
  includeBundledLatin: true,
  includeBundledHan: true,
  includeBundledMono: true,
  errorMessage: 'FONT_LATIN / FONT_HAN 未设置；请用 make showcase 运行。',
);

ThemeData _appearance(
  KColorStyle style,
  Brightness brightness, {
  TargetPlatform platform = TargetPlatform.macOS,
}) {
  final isMobile = platform == TargetPlatform.android;
  return keevaTheme(
    brightness: brightness,
    highContrast: false,
    style: style,
    surfaceMaterial: KSurfaceMaterial.liquid,
    iconPack: KIconPack.mingcute,
    fontFamily: isMobile ? kBundledLatinFontFamily : 'ShotLatin',
    fontFamilyFallback: isMobile
        ? const [kBundledFontFamily, 'ShotHan']
        : const ['ShotHan', kBundledFontFamily],
    platform: platform,
  );
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_destination/showcase-$name.png')
          .writeAsBytes(png!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
}

Future<GlobalKey> _mountUnlock(
  WidgetTester tester, {
  required Size size,
  required ThemeData theme,
  required AccessView view,
  String? passwordText,
  WindowInsets? insets,
}) async {
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = size * 2;
  addTearDown(tester.view.reset);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: _showcaseLocale,
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) {
          final inner = KFocusVisibility(child: child!);
          if (insets == null) return inner;
          return KWindowChrome.host(insets: insets, child: inner);
        },
        home: Scaffold(
          body: KAmbientCanvas(
            child: SafeArea(
              child: UnlockPage(view: view, onIntent: (_) {}, onCreate: () {}),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (passwordText != null) {
    await tester.enterText(find.byKey(const Key('password')), passwordText);
    await tester.pumpAndSettle();
  }
  return boundary;
}

Future<GlobalKey> _mountShowcaseWorkspace(
  WidgetTester tester,
  _ShowcaseWorkspaceApi api, {
  required Size size,
  required ThemeData theme,
  TargetPlatform? inputPlatform,
  WindowInsets? insets,
  bool windowsChrome = false,
}) async {
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = size * 2;
  addTearDown(tester.view.reset);
  final row = VaultSummary(
    sourceKind: VaultSourceKindView.local,
    id: 'workspace-a',
    displayName: _sc('个人密码库', 'Personal Vault'),
    fileName: 'workspace.kdbx',
    directory: '/synthetic',
    kdbxMinor: 1,
    readOnly: false,
    canRevealInFileManager: true,
  );
  api
    ..recent = [row]
    ..startup = row.id
    ..phase = AccessPhase.unlocked;
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('keeva/ui/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  const platform = PlatformChannel();
  final host = EffectHost(
    platform,
    observeSystemEvents: true,
    observeFileDrops: false,
    attachUiFn: api.uiHub.attach,
    detachUiFn: api.uiHub.detach,
  );
  addTearDown(host.dispose);
  final boundary = GlobalKey();
  final effectivePlatform =
      inputPlatform ??
      (windowsChrome ? TargetPlatform.windows : TargetPlatform.macOS);
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: _showcaseLocale,
        debugShowCheckedModeBanner: false,
        theme: theme.copyWith(platform: effectivePlatform),
        builder: (context, child) {
          final inner = KFocusVisibility(child: child!);
          if (insets == null) return inner;
          if (windowsChrome) {
            return KWindowChrome.host(
              insets: insets,
              onWindowControl: (_) {},
              child: inner,
            );
          }
          return KWindowChrome.host(insets: insets, child: inner);
        },
        home: AppShell(host: host, platform: platform),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return boundary;
}

final _showcaseGroups = GroupNodeView(
  id: 'root',
  name: _sc('个人密码库', 'Personal Vault'),
  entryCount: 0,
  removeMenu: RemoveMenuKindView.moveToRecycle,
  children: [
    GroupNodeView(
      id: 'work',
      name: _sc('工作', 'Work'),
      entryCount: 1,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      children: [],
    ),
    GroupNodeView(
      id: 'dev',
      name: _sc('开发', 'Engineering'),
      entryCount: 1,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      children: [
        GroupNodeView(
          id: 'infra',
          name: _sc('基础设施', 'Infrastructure'),
          entryCount: 2,
          removeMenu: RemoveMenuKindView.moveToRecycle,
          children: [],
        ),
      ],
    ),
    GroupNodeView(
      id: 'home',
      name: _sc('个人', 'Personal'),
      entryCount: 2,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      children: [],
    ),
    GroupNodeView(
      id: 'finance',
      name: _sc('财务', 'Finance'),
      entryCount: 1,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      children: [],
    ),
  ],
);

final _showcaseEntries = [
  BrowseEntryView(
    id: 'github',
    iconId: 30,
    title: 'GitHub',
    username: 'alex@dev.example',
    groupId: 'dev',
    groupName: _sc('开发', 'Engineering'),
    modifiedAt: 1794355200,
    favorite: true,
    recycled: false,
    safeNote: false,
    titleSection: 'G',
    glyph: EntryGlyphKindView.terminal,
    toneSlot: 0,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: true,
  ),
  BrowseEntryView(
    id: 'cloudflare',
    iconId: 0,
    title: _sc('Cloudflare 控制台', 'Cloudflare Dashboard'),
    username: 'ops@atlas.example',
    groupId: 'infra',
    groupName: _sc('基础设施', 'Infrastructure'),
    modifiedAt: 1794268800,
    favorite: true,
    recycled: false,
    safeNote: false,
    titleSection: 'C',
    glyph: EntryGlyphKindView.key,
    toneSlot: 1,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'linear',
    iconId: 19,
    title: _sc('Linear 工作空间', 'Linear Workspace'),
    username: 'alex@studio.example',
    groupId: 'work',
    groupName: _sc('工作', 'Work'),
    modifiedAt: 1794182400,
    favorite: true,
    recycled: false,
    safeNote: false,
    titleSection: 'L',
    glyph: EntryGlyphKindView.key,
    toneSlot: 2,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: true,
  ),
  BrowseEntryView(
    id: 'stripe',
    iconId: 37,
    title: _sc('Stripe 结算后台', 'Stripe Billing'),
    username: 'billing@studio.example',
    groupId: 'finance',
    groupName: _sc('财务', 'Finance'),
    modifiedAt: 1794096000,
    favorite: false,
    recycled: false,
    safeNote: false,
    titleSection: 'S',
    glyph: EntryGlyphKindView.card,
    toneSlot: 0,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'ssh-prod',
    iconId: 23,
    title: _sc('生产集群 SSH', 'Production SSH'),
    username: 'deploy@node-01.example',
    groupId: 'infra',
    groupName: _sc('基础设施', 'Infrastructure'),
    modifiedAt: 1794009600,
    favorite: false,
    recycled: false,
    safeNote: false,
    titleSection: _sc('S', 'P'),
    glyph: EntryGlyphKindView.terminal,
    toneSlot: 1,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'home-wifi',
    iconId: 8,
    title: _sc('家庭 Wi-Fi 6E', 'Home Wi-Fi 6E'),
    username: 'Studio-5G',
    groupId: 'home',
    groupName: _sc('个人', 'Personal'),
    modifiedAt: 1793923200,
    favorite: false,
    recycled: false,
    safeNote: false,
    titleSection: _sc('J', 'H'),
    glyph: EntryGlyphKindView.wifi,
    toneSlot: 2,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'recovery-note',
    iconId: 44,
    title: _sc('离线恢复备忘', 'Offline Recovery Note'),
    groupId: 'home',
    groupName: _sc('个人', 'Personal'),
    modifiedAt: 1793836800,
    favorite: false,
    recycled: false,
    safeNote: true,
    titleSection: _sc('L', 'O'),
    glyph: EntryGlyphKindView.note,
    toneSlot: 0,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
];

const _orderedShowcaseEntries = [
  // Cloudflare, GitHub, 家庭 Wi-Fi 6E (J), Linear, 离线恢复备忘 (L), 生产集群 SSH (S), Stripe (S)
  // Using stable indexes directly from _showcaseEntries.
  1, 0, 5, 2, 6, 4, 3,
];

final _totpShowcaseEntries = [
  BrowseEntryView(
    id: 'github',
    iconId: 30,
    title: 'GitHub',
    username: 'alex@dev.example',
    groupId: 'dev',
    groupName: _sc('开发', 'Engineering'),
    modifiedAt: 1794355200,
    favorite: true,
    recycled: false,
    safeNote: false,
    titleSection: 'G',
    glyph: EntryGlyphKindView.terminal,
    toneSlot: 0,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: true,
  ),
  BrowseEntryView(
    id: 'cloudflare',
    iconId: 0,
    title: _sc('Cloudflare 控制台', 'Cloudflare Dashboard'),
    username: 'ops@atlas.example',
    groupId: 'infra',
    groupName: _sc('基础设施', 'Infrastructure'),
    modifiedAt: 1794268800,
    favorite: true,
    recycled: false,
    safeNote: false,
    titleSection: 'C',
    glyph: EntryGlyphKindView.key,
    toneSlot: 1,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'aws-console',
    iconId: 23,
    title: 'AWS 控制台',
    username: 'admin@cloud.example',
    groupId: 'infra',
    groupName: '基础设施',
    modifiedAt: 1794182400,
    favorite: false,
    recycled: false,
    safeNote: false,
    titleSection: 'A',
    glyph: EntryGlyphKindView.terminal,
    toneSlot: 2,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'npm-registry',
    iconId: 19,
    title: 'npm Registry',
    groupId: 'dev',
    groupName: '开发',
    modifiedAt: 1794096000,
    favorite: false,
    recycled: false,
    safeNote: false,
    titleSection: 'N',
    glyph: EntryGlyphKindView.key,
    toneSlot: 0,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
];

class _ShowcaseWorkspaceApi extends CredentialsFixture {
  _ShowcaseWorkspaceApi(this._remote);

  final _ShowcaseRemoteApi _remote;
  int _genSerial = 0;
  bool totpMode = false;

  @override
  List<ConnectionSummaryView> crateApiRemoteListConnections() =>
      _remote.crateApiRemoteListConnections();

  @override
  RemoteBrowseView? crateApiRemoteRemoteBrowse() =>
      _remote.crateApiRemoteRemoteBrowse();

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteBrowseRemoteFolder({
    required String connectionId,
    required String folderPath,
  }) => _remote.crateApiRemoteBrowseRemoteFolder(
    connectionId: connectionId,
    folderPath: folderPath,
  );

  @override
  RemoteErrorView crateApiRemoteRemoteErrorForUnavailable({
    required UnavailableReasonView reason,
  }) => _remote.crateApiRemoteRemoteErrorForUnavailable(reason: reason);

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteOpenRemoteVault({
    required String connectionId,
    required String path,
    String? fileId,
    BigInt? nowMs,
  }) => _remote.crateApiRemoteOpenRemoteVault(
    connectionId: connectionId,
    path: path,
    fileId: fileId,
    nowMs: nowMs,
  );

  @override
  WorkspaceStartView crateApiWorkspaceWorkspaceStart({int? navigationDepth}) =>
      WorkspaceStartView(
        totpEntries: _totpShowcaseEntries.length,
        session: 'showcase-session',
        groups: _showcaseGroups,
        recycleGroups: const [],
        tags: [
          _sc('开发', 'Dev'),
          _sc('通行密钥', 'Passkey'),
          _sc('运维', 'Ops'),
          _sc('团队', 'Team'),
        ],
        scope: totpMode
            ? const BrowseScopeView(kind: ScopeKindView.totp)
            : const BrowseScopeView(kind: ScopeKindView.all),
        writeRestriction: null,
        weakRemoteVersion: false,
        totalEntries: _showcaseEntries.length,
        favoriteEntries: 3,
        passkeyEntries: 2,
      );

  @override
  BrowsePageView crateApiWorkspaceWorkspaceBrowse({
    required String session,
    required BrowseScopeView scope,
    required String query,
    required BrowseOrderView order,
    required bool descending,
    String? selectedId,
  }) {
    final isTotp = scope.kind == ScopeKindView.totp;
    final list = isTotp
        ? _totpShowcaseEntries
        : [for (final idx in _orderedShowcaseEntries) _showcaseEntries[idx]];
    return BrowsePageView(
      totpEntries: _totpShowcaseEntries.length,
      inRecycle: false,
      groups: const [],
      entries: list,
      total: list.length,
      selectedMatches:
          selectedId != null && list.any((e) => e.id == selectedId),
      totalEntries: _showcaseEntries.length,
      favoriteEntries: 3,
      showSections: !isTotp,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      passkeyEntries: 2,
    );
  }

  @override
  EntryDetailView crateApiWorkspaceWorkspaceEntry({
    required String session,
    required String id,
  }) {
    if (id == 'github') {
      return EntryDetailView(
        totpOnly: false,
        id: 'github',
        fields: const [
          FieldViewDto(
            key: 'Title',
            role: FieldRoleView.title,
            protected: false,
            value: 'GitHub',
          ),
          FieldViewDto(
            key: 'UserName',
            role: FieldRoleView.username,
            protected: false,
            value: 'alex@dev.example',
          ),
          FieldViewDto(
            key: 'Password',
            role: FieldRoleView.password,
            protected: true,
          ),
          FieldViewDto(
            key: 'URL',
            role: FieldRoleView.url,
            protected: false,
            value: 'https://github.example',
          ),
        ],
        tags: [_sc('开发', 'Dev'), _sc('通行密钥', 'Passkey')],
        passkey: const PasskeySummaryView(
          rpId: 'github.example',
          username: 'alex@dev.example',
          userDisplayName: 'Alex Chen',
          credentialId: 'pk-demo-github-01',
        ),
        modifiedAt: 1794355200,
      );
    }
    if (id == 'npm-registry') {
      return EntryDetailView(
        totpOnly: true,
        id: 'npm-registry',
        fields: const [
          FieldViewDto(
            key: 'Title',
            role: FieldRoleView.title,
            protected: false,
            value: 'npm Registry',
          ),
        ],
        tags: [_sc('仅验证码', 'OTP Only')],
        modifiedAt: 1794096000,
      );
    }
    if (id == 'aws-console') {
      return EntryDetailView(
        totpOnly: false,
        id: 'aws-console',
        fields: [
          FieldViewDto(
            key: 'Title',
            role: FieldRoleView.title,
            protected: false,
            value: _sc('AWS 控制台', 'AWS Console'),
          ),
          const FieldViewDto(
            key: 'UserName',
            role: FieldRoleView.username,
            protected: false,
            value: 'admin@cloud.example',
          ),
          const FieldViewDto(
            key: 'Password',
            role: FieldRoleView.password,
            protected: true,
          ),
          const FieldViewDto(
            key: 'URL',
            role: FieldRoleView.url,
            protected: false,
            value: 'https://aws.example',
          ),
        ],
        tags: [_sc('运维', 'Ops')],
        modifiedAt: 1794182400,
      );
    }
    final row = _showcaseEntries.firstWhere(
      (e) => e.id == id,
      orElse: () => _showcaseEntries.first,
    );
    return EntryDetailView(
      totpOnly: false,
      id: row.id,
      fields: [
        FieldViewDto(
          key: 'Title',
          role: FieldRoleView.title,
          protected: false,
          value: row.title,
        ),
        if (!row.safeNote) ...[
          FieldViewDto(
            key: 'UserName',
            role: FieldRoleView.username,
            protected: false,
            value: row.username,
          ),
          const FieldViewDto(
            key: 'Password',
            role: FieldRoleView.password,
            protected: true,
          ),
        ],
        FieldViewDto(
          key: 'Notes',
          role: FieldRoleView.notes,
          protected: false,
          value: _sc(
            '仅用于开源界面演示的示例条目。',
            'Synthetic demo entry for open-source screenshots.',
          ),
        ),
      ],
      notes: _sc(
        '仅用于开源界面演示的示例条目。',
        'Synthetic demo entry for open-source screenshots.',
      ),
      tags: [_sc('团队', 'Team')],
      modifiedAt: row.modifiedAt,
    );
  }

  TotpCodeView? _totpCodeFor(String id) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return switch (id) {
      'github' => TotpCodeView(
        digits: 8,
        period: 30,
        code: '48291304',
        validUntilMs: PlatformInt64Util.from(nowMs + 19800),
      ),
      'cloudflare' => TotpCodeView(
        digits: 6,
        period: 30,
        code: '917304',
        validUntilMs: PlatformInt64Util.from(nowMs + 12800),
      ),
      'aws-console' => TotpCodeView(
        digits: 6,
        period: 30,
        code: '205841',
        validUntilMs: PlatformInt64Util.from(nowMs + 3800),
      ),
      'npm-registry' => TotpCodeView(
        digits: 6,
        period: 30,
        code: '751028',
        validUntilMs: PlatformInt64Util.from(nowMs + 24800),
      ),
      _ => null,
    };
  }

  @override
  TotpCodeView? crateApiTotpWorkspaceReadTotp({
    required String session,
    required String id,
  }) => totpMode
      ? _totpCodeFor(id)
      : (id == 'github'
            ? TotpCodeView(
                digits: 6,
                period: 30,
                code: '482619',
                validUntilMs: PlatformInt64Util.from(
                  DateTime.now().millisecondsSinceEpoch + 19000,
                ),
              )
            : null);

  @override
  List<EntryTotpCodeView> crateApiTotpWorkspaceReadTotpCodes({
    required String session,
    required List<String> ids,
  }) => [
    for (final id in ids)
      if (_totpCodeFor(id) case final code?)
        EntryTotpCodeView(id: id, code: code),
  ];

  @override
  GeneratorCandidateView crateApiGeneratorGeneratorGenerateRandom({
    String? session,
    required int length,
    required int classes,
    required bool excludeSimilar,
    required String excluded,
  }) => GeneratorCandidateView(
    id: BigInt.from(++_genSerial),
    value: r'V7#kP2$mN9@xR4!qL8&wZ5*c',
    entropyBits: 148,
  );

  @override
  GeneratorCandidateView crateApiGeneratorGeneratorGeneratePhrase({
    String? session,
    required int words,
    required GeneratorSeparatorView separator,
  }) => GeneratorCandidateView(
    id: BigInt.from(++_genSerial),
    value: 'amber-cobalt-harbor-lantern-quartz-voyage',
    entropyBits: 78,
  );
}

const _nextcloudWebdav = ConnectionSummaryView(
  id: 'nextcloud-webdav',
  kind: ConnectionKindView.webDav,
  displayName: 'Nextcloud WebDAV',
  authExpired: false,
);

const _dropboxConnection = ConnectionSummaryView(
  id: 'dropbox-demo',
  kind: ConnectionKindView.dropbox,
  displayName: 'Dropbox',
  authExpired: false,
);

class _ShowcaseRemoteApi extends RemoteFixture {
  void resetShowcaseRemote() {
    resetRemote();
    connections = const [_nextcloudWebdav, _dropboxConnection];
    recent = const [];
    startup = null;
    folder = null;
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteBrowseRemoteFolder({
    required String connectionId,
    required String folderPath,
  }) async {
    folderRequests.add((connectionId: connectionId, folderPath: folderPath));
    folder = RemoteBrowseView(
      connectionId: connectionId,
      folderPath: folderPath,
      displayPath: folderPath,
      breadcrumbs: folderPath == '/'
          ? const [RemoteBreadcrumbView(label: '根目录', path: '/')]
          : const [
              RemoteBreadcrumbView(label: '根目录', path: '/'),
              RemoteBreadcrumbView(label: '团队', path: '/团队'),
            ],
      entries: folderPath == '/'
          ? const [
              RemoteEntryView(
                path: '/团队',
                displayName: '团队',
                kind: RemoteEntryKindView.folder,
              ),
              RemoteEntryView(
                path: '/Personal.kdbx',
                displayName: 'Personal.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-personal-kdbx',
              ),
            ]
          : const [
              RemoteEntryView(
                path: '/团队/归档',
                displayName: '归档',
                kind: RemoteEntryKindView.folder,
              ),
              RemoteEntryView(
                path: '/团队/备份',
                displayName: '备份',
                kind: RemoteEntryKindView.folder,
              ),
              RemoteEntryView(
                path: '/团队/Personal.kdbx',
                displayName: 'Personal.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-personal-kdbx',
              ),
              RemoteEntryView(
                path: '/团队/Team-Infra.kdbx',
                displayName: 'Team-Infra.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-infra-kdbx',
              ),
              RemoteEntryView(
                path: '/团队/Security-Ops.kdbx',
                displayName: 'Security-Ops.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-security-ops-kdbx',
              ),
              RemoteEntryView(
                path: '/团队/Shared-Clients.kdbx',
                displayName: 'Shared-Clients.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-shared-clients-kdbx',
              ),
              RemoteEntryView(
                path: '/团队/Finance-2026.kdbx',
                displayName: 'Finance-2026.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-finance-2026-kdbx',
              ),
              RemoteEntryView(
                path: '/团队/Cloud-Keys.kdbx',
                displayName: 'Cloud-Keys.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-cloud-keys-kdbx',
              ),
              RemoteEntryView(
                path: '/团队/Release-Signing.kdbx',
                displayName: 'Release-Signing.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-release-signing-kdbx',
              ),
              RemoteEntryView(
                path: '/团队/Staging-DB.kdbx',
                displayName: 'Staging-DB.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'demo-team-staging-db-kdbx',
              ),
            ],
    );
    return remoteOutcome(
      navigation: RemoteSubmitNavigationView.browser(
        connectionId: connectionId,
        browseFolder: folderPath,
      ),
      remoteBrowseChanged: true,
    );
  }
}

void main() {
  final remoteApi = _ShowcaseRemoteApi();
  final workspaceApi = _ShowcaseWorkspaceApi(remoteApi);
  RustLib.initMock(api: workspaceApi);

  setUpAll(() {
    if (_destination.isEmpty) {
      throw StateError('请用 make showcase 运行');
    }
    Directory(_destination).createSync(recursive: true);
  });

  setUp(() {
    workspaceApi.resetCredentials();
    workspaceApi.workspaceWriteRestriction = null;
    workspaceApi.totpMode = false;
    remoteApi.resetShowcaseRemote();
  });

  testWidgets('桌面端 Hero 主图（浅色与深色）', (t) async {
    await t.runAsync(_loadFonts);
    for (final (name, brightness) in const [
      ('desktop-ocean-light', Brightness.light),
      ('desktop-ocean-dark', Brightness.dark),
    ]) {
      final boundary = await _mountShowcaseWorkspace(
        t,
        workspaceApi,
        size: _desktopSize,
        insets: _macosInsets,
        theme: _appearance(KColorStyle.ocean, brightness),
      );
      await tapWorkspace(t, 'entry-github');
      await t.ensureVisible(workspaceKey('workspace-copy-totp'));
      await t.pumpAndSettle();
      await _capture(t, boundary, name);
      await _unmount(t);
    }
  });

  testWidgets('移动端阅读、列表与生物识别解锁', (t) async {
    await t.runAsync(_loadFonts);
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('keeva/ui/events'),
        null,
      );
    });
    for (final (name, brightness) in const [
      ('phone-reader-light', Brightness.light),
      ('phone-reader-dark', Brightness.dark),
    ]) {
      final boundary = await _mountShowcaseWorkspace(
        t,
        workspaceApi,
        size: _mobileSize,
        inputPlatform: TargetPlatform.android,
        theme: _appearance(
          KColorStyle.ocean,
          brightness,
          platform: TargetPlatform.android,
        ),
      );
      await tapWorkspace(t, 'entry-github');
      await t.pumpAndSettle();
      await _capture(t, boundary, name);
      await _unmount(t);
    }

    final listBoundary = await _mountShowcaseWorkspace(
      t,
      workspaceApi,
      size: _mobileSize,
      inputPlatform: TargetPlatform.android,
      theme: _appearance(
        KColorStyle.emerald,
        Brightness.light,
        platform: TargetPlatform.android,
      ),
    );
    await _capture(t, listBoundary, 'phone-list-light');
    await _unmount(t);

    final mobileVault = VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: 'demo-mobile-vault',
      displayName: _sc('个人密码库', 'Personal Vault'),
      fileName: 'Personal.kdbx',
      directory: _sc('内部存储 / 密码库', 'Internal Storage / Vaults'),
      kdbxMinor: 1,
      readOnly: false,
      canRevealInFileManager: false,
    );
    final mobileAccess = AccessView(
      phase: AccessPhase.locked,
      biometric: BiometricMethod.fingerprint,
      target: mobileVault,
      recent: [mobileVault],
      actions: const [
        AccessAction(kind: AccessIntentKind.openFile, enabled: true),
        AccessAction(
          kind: AccessIntentKind.selectRecent,
          id: 'demo-mobile-vault',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.chooseKeyFile,
          id: 'demo-mobile-vault',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.unlockWithPassword,
          id: 'demo-mobile-vault',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.quickUnlock,
          id: 'demo-mobile-vault',
          enabled: true,
        ),
      ],
      autoQuickUnlockReady: false,
    );
    final unlockBoundary = await _mountUnlock(
      t,
      size: _mobileSize,
      theme: _appearance(
        KColorStyle.ocean,
        Brightness.light,
        platform: TargetPlatform.android,
      ),
      view: mobileAccess,
      passwordText: 'demo-only-password',
    );
    await _capture(t, unlockBoundary, 'phone-unlock-light');
    await _unmount(t);
  });

  testWidgets('六套液态玻璃主题预览', (t) async {
    await t.runAsync(_loadFonts);
    const presets = [
      ('theme-ocean-light', KColorStyle.ocean, Brightness.light, false),
      ('theme-violet-dark', KColorStyle.violet, Brightness.dark, false),
      ('theme-emerald-light', KColorStyle.emerald, Brightness.light, false),
      ('theme-terracotta-dark', KColorStyle.terracotta, Brightness.dark, true),
      ('theme-amber-light', KColorStyle.amber, Brightness.light, true),
      ('theme-berry-dark', KColorStyle.berry, Brightness.dark, true),
    ];
    for (final (name, style, brightness, windowsChrome) in presets) {
      final platform = windowsChrome
          ? TargetPlatform.windows
          : TargetPlatform.macOS;
      final boundary = await _mountShowcaseWorkspace(
        t,
        workspaceApi,
        size: _desktopSize,
        inputPlatform: platform,
        insets: windowsChrome ? _winInsets : _macosInsets,
        windowsChrome: windowsChrome,
        theme: _appearance(style, brightness, platform: platform),
      );
      await tapWorkspace(t, 'entry-github');
      await t.ensureVisible(workspaceKey('workspace-copy-totp'));
      await t.pumpAndSettle();
      await _capture(t, boundary, name);
      await _unmount(t);
    }
  });

  testWidgets('核心工作流：解锁、远端浏览与密码生成器', (t) async {
    await t.runAsync(_loadFonts);
    const platformChannel = MethodChannel('keeva/ui');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      platformChannel,
      (_) async => null,
    );
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        platformChannel,
        null,
      );
    });

    // 1. Desktop quick unlock with recent local + remote vaults and keyfile.
    final primaryVault = VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: 'demo-local',
      displayName: _sc('个人密码库', 'Personal Vault'),
      fileName: 'Personal.kdbx',
      directory: _sc('文稿 / 密码库', 'Documents / Vaults'),
      kdbxMinor: 1,
      readOnly: false,
      canRevealInFileManager: true,
    );
    final webdavVault = VaultSummary(
      sourceKind: VaultSourceKindView.webDav,
      sourceLabel: 'Nextcloud WebDAV',
      connectionId: 'nextcloud-webdav',
      id: 'demo-webdav',
      displayName: _sc('团队库', 'Team Vault'),
      fileName: 'Team-Infra.kdbx',
      directory: _sc('/团队', '/Team'),
      kdbxMinor: 1,
      readOnly: false,
      canRevealInFileManager: false,
    );
    final dropboxVault = VaultSummary(
      sourceKind: VaultSourceKindView.dropbox,
      sourceLabel: 'Dropbox',
      connectionId: 'dropbox-demo',
      id: 'demo-dropbox',
      displayName: _sc('归档备份', 'Archive Backup'),
      fileName: 'Archive.kdbx',
      directory: _sc('/备份', '/Backups'),
      kdbxMinor: 0,
      readOnly: true,
      canRevealInFileManager: false,
    );
    final unlockView = AccessView(
      phase: AccessPhase.locked,
      biometric: BiometricMethod.touchId,
      target: primaryVault,
      recent: [primaryVault, webdavVault, dropboxVault],
      actions: const [
        AccessAction(kind: AccessIntentKind.openFile, enabled: true),
        AccessAction(
          kind: AccessIntentKind.selectRecent,
          id: 'demo-local',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.selectRecent,
          id: 'demo-webdav',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.selectRecent,
          id: 'demo-dropbox',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.chooseKeyFile,
          id: 'demo-local',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.unlockWithPassword,
          id: 'demo-local',
          enabled: true,
        ),
        AccessAction(
          kind: AccessIntentKind.quickUnlock,
          id: 'demo-local',
          enabled: true,
        ),
      ],
      autoQuickUnlockReady: false,
    );
    final unlockBoundary = await _mountUnlock(
      t,
      size: _desktopSize,
      insets: _macosInsets,
      theme: _appearance(KColorStyle.ocean, Brightness.dark),
      view: unlockView,
      passwordText: 'demo-only-master-pass',
    );
    await _capture(t, unlockBoundary, 'unlock-dark');
    await _unmount(t);

    // 2. Built-in CSPRNG password generator modal on dark workspace.
    final genBoundary = await _mountShowcaseWorkspace(
      t,
      workspaceApi,
      size: _desktopSize,
      insets: _macosInsets,
      theme: _appearance(KColorStyle.ocean, Brightness.dark),
    );
    await tapWorkspace(t, 'workspace-generator');
    await _capture(t, genBoundary, 'generator-dark');
    await _unmount(t);

    // 3. Remote WebDAV & Dropbox browser view.
    workspaceApi
      ..recent = const []
      ..startup = null
      ..phase = AccessPhase.welcome;
    t.view
      ..devicePixelRatio = 2
      ..physicalSize = _desktopSize * 2;
    addTearDown(t.view.reset);
    const platform = RemoteTestPlatform();
    final host = EffectHost(platform, clock: () => BigInt.from(424242));
    addTearDown(host.dispose);
    final remoteBoundary = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: remoteBoundary,
        child: MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: _showcaseLocale,
          debugShowCheckedModeBanner: false,
          theme: _appearance(KColorStyle.ocean, Brightness.light),
          builder: (context, child) => KWindowChrome.host(
            insets: _macosInsets,
            child: KFocusVisibility(child: child!),
          ),
          home: AppShell(host: host, platform: platform),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tapRemote(t, 'open');
    await tapRemote(t, 'connection-${_nextcloudWebdav.id}');
    await tapRemote(t, 'remote-entry-/团队');
    await _capture(t, remoteBoundary, 'remote-light');
    await _unmount(t);
  });

  testWidgets('独立 TOTP 验证码视图预览（桌面与移动）', (t) async {
    await t.runAsync(_loadFonts);
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('keeva/ui/events'),
        null,
      );
    });
    workspaceApi.totpMode = true;

    final desktopBoundary = await _mountShowcaseWorkspace(
      t,
      workspaceApi,
      size: _desktopSize,
      insets: _macosInsets,
      theme: _appearance(KColorStyle.ocean, Brightness.dark),
    );
    await tapWorkspace(t, 'entry-github');
    await t.pumpAndSettle();
    await _capture(t, desktopBoundary, 'totp-desktop-dark');
    await _unmount(t);

    final phoneBoundary = await _mountShowcaseWorkspace(
      t,
      workspaceApi,
      size: _mobileSize,
      inputPlatform: TargetPlatform.android,
      theme: _appearance(
        KColorStyle.ocean,
        Brightness.light,
        platform: TargetPlatform.android,
      ),
    );
    await _capture(t, phoneBoundary, 'totp-phone-light');
    await _unmount(t);
  });
}
