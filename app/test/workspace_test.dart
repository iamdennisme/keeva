import 'package:keeva/src/rust/api/remote.dart';

import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/l10n/l10n.dart';
import 'package:keeva/pages/access_feedback.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/shared/core_labels.dart';
import 'package:keeva/pages/shared/entry_visuals.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/pages/workspace_controller.dart';
import 'package:keeva/pages/workspace_controller_operations.dart';
import 'package:keeva/pages/workspace_reader_fields.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/menu.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace_draft.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/ui/glyphs.dart';
import 'package:keeva/ui/ui.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/l10n_test_helper.dart';
import 'support/structure_fixture.dart';
import 'support/workspace_fixture.dart';
import 'support/workspace_harness.dart';

void main() {
  final api = AccessFixture();
  RustLib.initMock(api: api);
  setUp(() {
    api.browseReply = null;
    api.entryError = null;
    api.revealDurationMs = 30000;
    api.initialWorkspaceScope = const BrowseScopeView(kind: ScopeKindView.all);
    api.workspaceWriteRestriction =
        WriteRestrictionView.safePublicationUnavailable;
    api.workspaceQueries.clear();
    api.workspaceScopes.clear();
    api.fieldRequests.clear();
    api.copiedFields.clear();
    api.websiteRequests.clear();
    api.websiteError = null;
    api.favoriteRequests.clear();
    api.onRemember = null;
    api.onFavorite = null;
  });

  testWidgets('移动端设置路由返回后恢复键盘焦点', (t) async {
    await mountWorkspace(t, api, inputPlatform: TargetPlatform.android);
    final settings = workspaceKey('workspace-settings');
    expect(settings.hitTestable(), findsOneWidget);
    await t.tap(settings);
    await t.pumpAndSettle();
    expect(find.byType(AppSettingsPage), findsOneWidget);
    await tapWorkspace(t, 'settings-return');
    final focus = FocusManager.instance.primaryFocus;
    expect(
      focus?.context?.findAncestorWidgetOfExactType<KNavUtilityTray>(),
      isNotNull,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.byType(AppSettingsPage), findsOneWidget);
  });

  testWidgets('设置窗更新库名后，工作区刷新并保留当前查询', (t) async {
    await mountWorkspace(t, api);
    await searchWorkspace(t, 'atlas');
    final queryCount = api.workspaceQueries.length;
    final previous = api.target!;
    api.target = VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: previous.id,
      displayName: '合成改名',
      fileName: previous.fileName,
      directory: previous.directory,
      readOnly: previous.readOnly,
      canRevealInFileManager: previous.canRevealInFileManager,
    );
    api.uiHub.bumpAll();
    await t.pumpAndSettle();
    expect(api.workspaceQueries.length, greaterThan(queryCount));
    expect(api.workspaceQueries.last.query, 'atlas');
  });

  testWidgets('网址按钮交回当前条目的引用，拒绝打开时保留详情', (t) async {
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    api.websiteError = OpenErrorView.invalidWebsite;
    await tapWorkspace(t, 'workspace-open-website');
    expect(api.websiteRequests.single, ('fixture-session', 'synthetic'));
    expect(find.textContaining('网址无效'), findsOneWidget);
    expect(workspaceKey('copy-URL'), findsOneWidget);
  });

  testWidgets('点击网址文本可打开网站，回收站条目网址不可点击且不使用链接色', (t) async {
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-open-website-link');
    expect(api.websiteRequests.single, ('fixture-session', 'synthetic'));

    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await tapWorkspace(t, 'workspace-recycle');
    await tapWorkspace(t, 'entry-retired');
    expect(workspaceKey('workspace-open-website-link'), findsNothing);
    expect(workspaceKey('workspace-open-website'), findsNothing);
    final urlText = find.descendant(
      of: workspaceKey('field-URL'),
      matching: find.text('https://atlas.example'),
    );
    expect(urlText, findsOneWidget);
    final ui = KUi.of(t.element(urlText));
    expect(t.widget<Text>(urlText).style?.color, isNot(ui.colors.primary));
  });

  testWidgets('超长网址单行尾部省略并提供有界悬停预览，揭示长密码不导致操作按钮跳动', (t) async {
    final longQuery = List.filled(10, 'segmentAlphaBetaGamma0123456789').join();
    final longUrl =
        'https://auth.synthetic.example/v3/challenge/pwd?token=$longQuery';
    final longSecret = List.filled(8, 'correct-horse-battery-staple').join('-');
    var opened = 0;

    Widget buildReader({
      required String url,
      required VoidCallback? onWebsite,
      double width = 680,
    }) => MaterialApp(
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      theme: keevaTheme(brightness: Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 760)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: ReaderFieldList(
                fields: [
                  fieldView(
                    key: 'UserName',
                    role: FieldRoleView.username,
                    value: 'ops-admin',
                  ),
                  fieldView(
                    key: 'Password',
                    role: FieldRoleView.password,
                    protected: true,
                  ),
                  fieldView(key: 'URL', role: FieldRoleView.url, value: url),
                ],
                onWebsite: onWebsite,
                onReveal: (_) => RevealedFieldView(
                  value: longSecret,
                  deadlineMs: DateTime.now().millisecondsSinceEpoch + 30000,
                ),
                onCopy: (_) async =>
                    ClipboardCopyOutcomeView.copied(clearAfterMs: BigInt.zero),
              ),
            ),
          ),
        ),
      ),
    );

    await t.pumpWidget(buildReader(url: longUrl, onWebsite: () => opened++));
    final link = workspaceKey('workspace-open-website-link');
    expect(link, findsOneWidget);
    final ui = KUi.of(t.element(link));
    final bodyLineHeight = ui.line(ui.type.body);
    final paragraph = t.renderObject<RenderParagraph>(
      find.descendant(of: link, matching: find.byType(RichText)),
    );
    expect(paragraph.size.height, closeTo(bodyLineHeight, 1.0));
    final openBtnLeft = t.getTopLeft(workspaceKey('workspace-open-website')).dx;
    final linkRect = t.getRect(link);
    expect(openBtnLeft - linkRect.right, greaterThanOrEqualTo(KSpace.sm));
    expect(linkRect.width, greaterThan(360));

    final linkTip = t.widget<KTooltip>(
      find
          .descendant(
            of: workspaceKey('field-URL'),
            matching: find.byType(KTooltip),
          )
          .first,
    );
    expect(
      linkTip.message.startsWith('https://auth.synthetic.example/'),
      isTrue,
    );
    expect(linkTip.message.endsWith('…'), isTrue);
    expect(linkTip.message.characters.length, 241);

    await t.tap(link);
    await t.pump();
    expect(opened, 1);

    // 揭示多行长密码前后，右侧眼睛与复制按钮保持首行顶部对齐，不发生纵向跳动。
    final revealBtn = workspaceKey('reveal-Password');
    final topBeforeReveal = t.getTopLeft(revealBtn).dy;
    await t.tap(revealBtn);
    await t.pump();
    final secretParagraph = t.renderObject<RenderParagraph>(
      find.descendant(
        of: workspaceKey('field-Password'),
        matching: find.text(longSecret),
      ),
    );
    expect(secretParagraph.size.height, greaterThan(bodyLineHeight * 1.5));
    expect(t.getTopLeft(revealBtn).dy, closeTo(topBeforeReveal, 0.01));

    // 回收站或历史详情（onWebsite == null）下超长网址同样保持单行省略与有界提示。
    await t.pumpWidget(buildReader(url: longUrl, onWebsite: null));
    expect(t.getSize(find.text(longUrl)).height, closeTo(bodyLineHeight, 1.0));
    final plainTip = t.widget<KTooltip>(
      find
          .descendant(
            of: workspaceKey('field-URL'),
            matching: find.byType(KTooltip),
          )
          .first,
    );
    expect(plainTip.message.characters.length, 241);

    // 移动端短网址链接点击热区仅覆盖文本宽度，不铺满整行空白区域。
    await t.pumpWidget(
      buildReader(
        url: 'https://a.example',
        onWebsite: () => opened++,
        width: 390,
      ),
    );
    expect(
      t.getSize(workspaceKey('workspace-open-website-link')).width,
      lessThan(t.getSize(workspaceKey('field-URL')).width - KSpace.xxl),
    );
  });

  testWidgets('阅读字段按凭据、自定义字段、备注分组且不显示行首徽标，编辑徽标区分受保护字段', (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        theme: keevaTheme(brightness: Brightness.light),
        home: Scaffold(
          body: ReaderFieldList(
            fields: [
              fieldView(
                key: 'UserName',
                role: FieldRoleView.username,
                value: 'ops-admin',
              ),
              fieldView(
                key: 'API Token',
                role: FieldRoleView.custom,
                protected: true,
              ),
              fieldView(
                key: 'Region',
                role: FieldRoleView.custom,
                value: 'cn-east',
              ),
              fieldView(
                key: 'Notes',
                role: FieldRoleView.notes,
                value: 'internal note',
              ),
            ],
            onReveal: (_) => RevealedFieldView(
              value: 'secret',
              deadlineMs: DateTime.now().millisecondsSinceEpoch + 30000,
            ),
            onCopy: (_) async =>
                ClipboardCopyOutcomeView.copied(clearAfterMs: BigInt.zero),
          ),
        ),
      ),
    );
    expect(workspaceKey('workspace-field-card'), findsOneWidget);
    expect(workspaceKey('workspace-field-card-custom'), findsOneWidget);
    expect(workspaceKey('workspace-field-card-notes'), findsOneWidget);
    expect(find.text('自定义字段'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ReaderFieldList),
        matching: find.byType(IdentityGlyphIcon),
      ),
      findsNothing,
    );

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        theme: keevaTheme(brightness: Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              final ui = KUi.of(context);
              return Column(
                children: [
                  KeyedSubtree(
                    key: const Key('badge-protected'),
                    child: entryFieldBadge(
                      ui,
                      FieldRoleView.custom,
                      protected: true,
                    ),
                  ),
                  KeyedSubtree(
                    key: const Key('badge-plain'),
                    child: entryFieldBadge(
                      ui,
                      FieldRoleView.custom,
                      protected: false,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    final tokenIcon = t.widget<IdentityGlyphIcon>(
      find.descendant(
        of: workspaceKey('badge-protected'),
        matching: find.byType(IdentityGlyphIcon),
      ),
    );
    final regionIcon = t.widget<IdentityGlyphIcon>(
      find.descendant(
        of: workspaceKey('badge-plain'),
        matching: find.byType(IdentityGlyphIcon),
      ),
    );
    expect(tokenIcon.glyph, IdentityGlyph.key);
    expect(regionIcon.glyph, IdentityGlyph.note);
  });

  testWidgets('长备注不显示展开收起按钮，改为限高可滚动区域', (t) async {
    final longNote = List.generate(40, (i) => '第 ${i + 1} 行备注内容').join('\n');
    Widget buildReader({required bool safeNote, bool withCred = false}) =>
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          theme: keevaTheme(brightness: Brightness.light),
          home: Scaffold(
            body: ReaderFieldList(
              safeNote: safeNote,
              fields: [
                if (withCred)
                  fieldView(
                    key: 'UserName',
                    role: FieldRoleView.username,
                    value: 'ops-admin',
                  ),
                fieldView(
                  key: 'Notes',
                  role: FieldRoleView.notes,
                  value: longNote,
                ),
              ],
              onReveal: (_) => RevealedFieldView(
                value: 'secret',
                deadlineMs: DateTime.now().millisecondsSinceEpoch + 30000,
              ),
              onCopy: (_) async =>
                  ClipboardCopyOutcomeView.copied(clearAfterMs: BigInt.zero),
            ),
          ),
        );

    await t.pumpWidget(buildReader(safeNote: true));
    expect(workspaceKey('workspace-notes-toggle'), findsNothing);
    expect(find.text('展开备注'), findsNothing);
    final safeScroll = workspaceKey('workspace-notes-scroll');
    expect(safeScroll, findsOneWidget);
    expect(
      t.getSize(safeScroll).height,
      lessThanOrEqualTo(KLayout.readerSafeNoteMaxHeight),
    );

    await t.pumpWidget(buildReader(safeNote: false, withCred: true));
    expect(workspaceKey('workspace-notes-toggle'), findsNothing);
    expect(
      t.getSize(workspaceKey('workspace-notes-scroll')).height,
      lessThanOrEqualTo(KLayout.readerNotesMaxHeight),
    );
  });

  testWidgets('切换分组和标签保留查询，标签替换分组范围', (t) async {
    await mountWorkspace(t, api);
    expect(workspaceKey('reveal-Password'), findsNothing);
    await searchWorkspace(t, 'atlas');
    await tapWorkspace(t, 'group-work');
    expect(
      api.workspaceQueries.last.scope,
      const BrowseScopeView(kind: ScopeKindView.group, value: 'work'),
    );
    expect(api.workspaceQueries.last.query, 'atlas');
    final tagAnchor = t.getRect(workspaceKey('workspace-tags'));
    await tapWorkspace(t, 'workspace-tags');
    final tagOption = t.getRect(workspaceKey('workspace-tag-团队'));
    expect(tagOption.top, greaterThanOrEqualTo(tagAnchor.bottom));
    await tapWorkspace(t, 'workspace-tag-团队');
    expect(
      api.workspaceQueries.last.scope,
      const BrowseScopeView(kind: ScopeKindView.tag, value: '团队'),
    );
    expect(api.workspaceQueries.last.query, 'atlas');
    expect(api.workspaceScopes.last, api.workspaceQueries.last.scope);
    await searchWorkspace(t, '');
    expect(api.workspaceQueries.last.query, isEmpty);
    expect(api.workspaceQueries.last.scope.kind, ScopeKindView.tag);
  });

  testWidgets('收起侧栏只显示顶层分组首字，展开恢复子分组和组名', (t) async {
    await mountWorkspace(t, api);
    final work = workspaceKey('group-work');
    final fullName = find.descendant(of: work, matching: find.text('工作'));
    final initial = find.descendant(of: work, matching: find.text('工'));
    expect(fullName, findsOneWidget);
    expect(workspaceKey('group-ops'), findsNothing);
    await tapWorkspace(t, 'group-toggle-work');
    expect(workspaceKey('group-ops'), findsOneWidget);

    await tapWorkspace(t, 'workspace-drawer');
    expect(
      [
        initial.evaluate().length,
        fullName.evaluate().length,
        workspaceKey('group-ops').evaluate().length,
        workspaceKey('group-prod').evaluate().length,
      ],
      [1, 0, 0, 0],
    );

    await tapWorkspace(t, 'workspace-drawer');
    expect(initial, findsNothing);
    expect(fullName, findsOneWidget);
    expect(workspaceKey('group-ops'), findsOneWidget);
  });

  testWidgets('移动目标打开时获得焦点，Escape 取消预览', (t) async {
    final structureApi = WorkspaceStructureFixture()..resetStructure();
    RustLib.dispose();
    RustLib.initMock(api: structureApi);
    addTearDown(() {
      RustLib.dispose();
      RustLib.initMock(api: api);
    });
    await mountWorkspace(t, structureApi);
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-entry-actions');
    await tapWorkspace(t, 'workspace-entry-move');
    final cancel = workspaceKey('workspace-structure-cancel');
    expect(FocusScope.of(t.element(cancel)).hasFocus, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(cancel, findsNothing);
    expect(structureApi.cancelled, [BigInt.from(27)]);
  });

  testWidgets('侧栏是可折叠的完整树，内容区下钻后侧栏展开祖先', (t) async {
    final production =
        workspaceRoot.children.first.children.first.children.first;
    final east = production.children.single;
    api.browseReply = (call) => switch (call.scope.value) {
      'prod' => workspacePage(groups: [east], entries: [workspaceRows[3]]),
      'east' => workspacePage(entries: []),
      _ => workspacePage(),
    };
    await mountWorkspace(t, api);
    expect(workspaceKey('group-ops'), findsNothing);
    await tapWorkspace(t, 'group-toggle-work');
    expect(workspaceKey('group-ops'), findsOneWidget);
    expect(workspaceKey('group-prod'), findsNothing);
    expect(workspaceKey('workspace-back'), findsNothing);
    await tapWorkspace(t, 'group-toggle-ops');
    expect(workspaceKey('group-prod'), findsOneWidget);
    expect(workspaceKey('group-east'), findsNothing);
    expect(api.workspaceQueries.last.scope.kind, ScopeKindView.all);
    await tapWorkspace(t, 'group-prod');
    final child = workspaceKey('workspace-child-east');
    expect(
      t.getTopLeft(child).dy,
      lessThan(t.getTopLeft(workspaceKey('entry-brief')).dy),
    );
    expect(workspaceKey('group-east'), findsNothing);
    await tapWorkspace(t, 'workspace-child-east');
    expect(api.workspaceQueries.last.scope.value, 'east');
    expect(workspaceKey('group-east'), findsOneWidget);
    expect(workspaceKey('workspace-back'), findsNothing);
  });

  testWidgets('手机进入详情后返回原查询，抽屉选择范围后收起', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844), textScale: 1.3);
    expect(workspaceKey('group-all'), findsNothing);
    await searchWorkspace(t, 'atlas');
    await tapWorkspace(t, 'entry-synthetic');
    expect(workspaceKey('workspace-search'), findsNothing);
    await tapWorkspace(t, 'workspace-back');
    expect(workspaceKey('entry-synthetic'), findsOneWidget);
    final search = find.descendant(
      of: workspaceKey('workspace-search'),
      matching: find.byType(EditableText),
    );
    expect(t.widget<EditableText>(search).controller.text, 'atlas');
    expect(t.testTextInput.isVisible, isFalse);
    await tapWorkspace(t, 'workspace-drawer');
    await tapWorkspace(t, 'workspace-favorites');
    expect(api.workspaceQueries.last.scope.kind, ScopeKindView.favorites);
    expect(api.workspaceQueries.last.query, 'atlas');
    expect(workspaceKey('group-all'), findsNothing);
  });

  testWidgets('读取失败保留搜索，可原位重试，空结果可继续搜索', (t) async {
    bool fail = false;
    api.browseReply = (call) {
      if (fail) throw OpenErrorView.permissionDenied;
      return workspacePage(entries: call.query.isEmpty ? workspaceRows : []);
    };
    await mountWorkspace(t, api);
    fail = true;
    await searchWorkspace(t, 'missing');
    final attempts = api.workspaceQueries.length;
    fail = false;
    await t.tap(find.text('重试'));
    await t.pumpAndSettle();
    expect(api.workspaceQueries.length, attempts + 1);
    expect(api.workspaceQueries.last.query, 'missing');
    expect(workspaceKey('entry-synthetic'), findsNothing);
    await searchWorkspace(t, '');
    expect(workspaceKey('entry-synthetic'), findsOneWidget);
  });

  testWidgets('Rust 判定选择失效后清除详情，即使只余一个结果', (t) async {
    api.browseReply = (call) => workspacePage(
      entries: call.query.isEmpty ? workspaceRows : [workspaceRows[2]],
    );
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    expect(workspaceKey('reveal-Password'), findsOneWidget);
    await searchWorkspace(t, 'beacon');
    expect(workspaceKey('entry-beacon'), findsOneWidget);
    expect(workspaceKey('reveal-Password'), findsNothing);
    expect(find.text('尚未选择条目'), findsOneWidget);
  });

  testWidgets('遮蔽时可复制，到期及切换条目时清除已显示值', (t) async {
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    bool visible() =>
        find.text(api.revealedValue, findRichText: true).evaluate().isNotEmpty;
    expect(visible(), isFalse);
    await tapWorkspace(t, 'copy-Password');
    expect(api.copiedFields, [('synthetic', 'Password')]);
    expect(api.fieldRequests, isEmpty);
    await tapWorkspace(t, 'reveal-Password');
    expect(visible(), isTrue);
    await t.pump(const Duration(seconds: 30));
    expect(visible(), isFalse);
    await tapWorkspace(t, 'reveal-Password');
    await tapWorkspace(t, 'entry-aurora');
    expect(visible(), isFalse);
    await tapWorkspace(t, 'entry-synthetic');
    expect(visible(), isFalse);
    expect(api.fieldRequests, [
      ('synthetic', 'Password'),
      ('synthetic', 'Password'),
    ]);
  });

  testWidgets('只读库收藏操作走本机收藏入口', (t) async {
    await mountWorkspace(t, api, readOnly: true);
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-favorite');
    expect(api.favoriteRequests, [('synthetic', false)]);
  });

  testWidgets('Rust 报告无法安全发布时，库在身份区显示只读原因', (t) async {
    api.workspaceWriteRestriction =
        WriteRestrictionView.safePublicationUnavailable;
    await mountWorkspace(t, api);
    expect(find.text('只读'), findsOneWidget);
    await t.tap(
      find.byWidgetPredicate(
        (widget) => widget is KIconAction && widget.label == '密码库信息',
      ),
    );
    await t.pumpAndSettle();
    final card = workspaceKey('vault-info-panel');
    for (final value in ['4.1', '当前位置不支持保存']) {
      expect(
        find.descendant(of: card, matching: find.text(value)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('workspace.kdbx'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('synthetic')),
      findsOneWidget,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(card, findsNothing);
  });

  testWidgets('手动切换侧栏后可打开和关闭库信息', (t) async {
    await mountWorkspace(t, api);
    final trigger = workspaceKey('workspace-library-info');
    final panel = workspaceKey('vault-info-panel');
    for (var i = 0; i < 2; i++) {
      await tapWorkspace(t, 'workspace-drawer');
      await tapWorkspace(t, 'workspace-library-info');
      expect(panel, findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(panel, findsNothing);
      expect(t.widget<KIconAction>(trigger).focusNode!.hasFocus, isTrue);
    }
  });

  testWidgets('库信息打开时跨过侧栏断点可关闭并重开', (t) async {
    await mountWorkspace(t, api);
    final panel = workspaceKey('vault-info-panel');
    await tapWorkspace(t, 'workspace-library-info');
    expect(api.menuContexts.last.modal, isTrue);
    t.view.physicalSize = const Size(1120, 760);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(api.menuContexts.last.modal, isFalse);
    await tapWorkspace(t, 'workspace-library-info');
    expect(panel, findsOneWidget);
    expect(api.menuContexts.last.modal, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(api.menuContexts.last.modal, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('手机库信息卡跟随抽屉关闭', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844), textScale: 1.3);
    await tapWorkspace(t, 'workspace-drawer');
    await tapWorkspace(t, 'workspace-library-info');
    final card = workspaceKey('vault-info-panel');
    expect(t.getRect(card).right, lessThan(390));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(card, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('收起侧栏时仍标记只读，库信息可原位打开', (t) async {
    final semantics = t.ensureSemantics();
    try {
      await mountWorkspace(t, api, size: const Size(1120, 760));

      final status = workspaceKey('workspace-vault-read-only');
      final info = workspaceKey('workspace-library-info');
      expect(find.bySemanticsLabel('个人密码库，只读'), findsOneWidget);
      expect(t.getCenter(status).dy, lessThan(t.getTopLeft(info).dy));
      await tapWorkspace(t, 'workspace-library-info');
      expect(find.text('当前位置不支持保存'), findsOneWidget);
      expect(
        find.descendant(
          of: workspaceKey('vault-info-panel'),
          matching: find.text('当前库设置'),
        ),
        findsNothing,
      );
      expect(workspaceKey('workspace-new-entry'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  test('新建与远端错误映射返回准确提示', () {
    expect(errorText(OpenErrorView.networkUnavailable), '无法连接远端，请检查网络后重试');
    expect(errorText(OpenErrorView.tlsFailed), '无法建立安全连接，请检查服务器证书');
    expect(
      errorText(OpenErrorView.invalidResponse),
      '远端服务器返回了无法处理的响应，请检查服务端配置',
    );
    expect(
      createFailureText(OpenErrorView.permissionDenied, null),
      '没有写入权限或连接授权已失效，请检查权限或重新授权',
    );
    expect(createFailureText(OpenErrorView.io, null), '创建密码库失败，请检查目标位置后重试');
    expect(
      createFailureText(OpenErrorView.unsupported, null),
      '当前位置或服务器不支持此保存操作',
    );
  });

  testWidgets('手机图形居中且小于热区，两个字段操作各有独立入口', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844));
    await tapWorkspace(t, 'entry-synthetic');
    final reveal = workspaceKey('reveal-Password');
    final copy = workspaceKey('copy-Password');
    final glyph = find.descendant(of: reveal, matching: find.byType(GlyphIcon));
    expect(t.getSize(glyph).width, lessThan(t.getSize(reveal).width));
    expect(t.getCenter(glyph), t.getCenter(reveal));
    expect(t.getRect(copy).overlaps(t.getRect(reveal)), isFalse);
    expect(t.getSize(copy), t.getSize(reveal));
  });

  testWidgets('排序菜单聚焦当前项，方向键循环，提交和取消后回焦', (t) async {
    await mountWorkspace(t, api);
    final trigger = workspaceKey('workspace-sort');
    expect(t.widget<KIconAction>(trigger).selected, isFalse);
    final focus = t.widget<KIconAction>(trigger).focusNode!;
    final rows = find.byType(KMenuRow);
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }

    void expectFocus(int index) => expect(
      t.widget<KMenuRow>(rows.at(index)).focusNode!.hasPrimaryFocus,
      isTrue,
    );

    await tapWorkspace(t, 'workspace-sort');
    await t.tap(find.text('修改时间'));
    await t.pumpAndSettle();
    expect(t.widget<KIconAction>(trigger).selected, isTrue);
    expect(focus.hasPrimaryFocus, isTrue);
    await press(LogicalKeyboardKey.enter);
    expectFocus(2);
    expect(
      t.getSemantics(rows.at(2)).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    await press(LogicalKeyboardKey.arrowDown);
    expectFocus(0);
    await press(LogicalKeyboardKey.arrowUp);
    expectFocus(2);
    await press(LogicalKeyboardKey.home);
    expectFocus(0);
    await press(LogicalKeyboardKey.end);
    expectFocus(2);
    await press(LogicalKeyboardKey.arrowUp);
    expectFocus(1);
    expect(
      t.getSemantics(rows.at(1)).flagsCollection.isSelected,
      Tristate.isFalse,
    );
    await press(LogicalKeyboardKey.space);
    expect(api.workspaceQueries.last.order, BrowseOrderView.created);
    expect(rows, findsNothing);
    expect(focus.hasPrimaryFocus, isTrue);
    await press(LogicalKeyboardKey.enter);
    expectFocus(1);
    await press(LogicalKeyboardKey.home);
    await press(LogicalKeyboardKey.escape);
    expect(api.workspaceQueries.last.order, BrowseOrderView.created);
    expect(rows, findsNothing);
    expect(focus.hasPrimaryFocus, isTrue);
  });

  testWidgets('点排序项提交顺序，再点同一项反转，并保留当前查询', (t) async {
    api.browseReply = (_) =>
        workspacePage(entries: [workspaceRows.first, workspaceRows.last]);
    await mountWorkspace(t, api);
    await searchWorkspace(t, 'studio');
    Future<void> sort() async {
      await tapWorkspace(t, 'workspace-sort');
      await t.tap(find.text('修改时间'));
      await t.pumpAndSettle();
    }

    await sort();
    final direction = api.workspaceQueries.last.descending;
    expect(api.workspaceQueries.last.query, 'studio');
    await sort();
    expect(api.workspaceQueries.last.order, BrowseOrderView.modified);
    expect(api.workspaceQueries.last.descending, !direction);
    expect(api.workspaceQueries.last.query, 'studio');
    await tapWorkspace(t, 'entry-home-wifi');
    await tapWorkspace(t, 'reveal-Password');
    expect(api.fieldRequests.last, ('home-wifi', 'Password'));
    t.view.physicalSize = const Size(390, 844);
    await t.pumpAndSettle();
    await tapWorkspace(t, 'workspace-back');
    expect(api.workspaceQueries.last.query, 'studio');
    final input = find.descendant(
      of: workspaceKey('workspace-search'),
      matching: find.byType(EditableText),
    );
    expect(t.widget<EditableText>(input).controller.text, 'studio');
  });

  for (final platform in const [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('缩窄再放大仍能继续阅读同一条目和查询 ($platform)', (t) async {
      api.menuItems = const [
        BoundMenuItemView(
          visible: true,
          id: 'search',
          action: MenuItemActionView.search,
          enabled: true,
          reference: 'R-search',
        ),
      ];
      api.menuResults['R-search'] = () =>
          const MenuResultView(command: MenuItemActionView.search);
      await mountWorkspace(t, api, inputPlatform: platform);
      await searchWorkspace(t, 'atlas');
      await tapWorkspace(t, 'entry-synthetic');
      t.view.physicalSize = const Size(390, 844);
      await t.pumpAndSettle();
      expect(workspaceKey('reveal-Password'), findsOneWidget);
      t.view.physicalSize = const Size(1280, 800);
      await t.pumpAndSettle();
      expect(workspaceKey('reveal-Password'), findsOneWidget);
      final input = find.descendant(
        of: workspaceKey('workspace-search'),
        matching: find.byType(EditableText),
      );
      expect(t.widget<EditableText>(input).controller.text, 'atlas');
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(t.widget<EditableText>(input).focusNode.hasFocus, isTrue);
    });
  }

  testWidgets('锁定替换工作区，并清除刚显示的字段', (t) async {
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'reveal-Password');
    bool visible() =>
        find.text(api.revealedValue, findRichText: true).evaluate().isNotEmpty;
    expect(visible(), isTrue);
    await tapWorkspace(t, 'lock');
    expect(visible(), isFalse);
    expect(workspaceKey('password'), findsOneWidget);
    expect(workspaceKey('entry-synthetic'), findsNothing);
  });
  testWidgets('相同窗口宽度下，手机触控目标大于桌面指针目标', (t) async {
    const size = Size(740, 800);
    await mountWorkspace(
      t,
      api,
      size: size,
      inputPlatform: TargetPlatform.macOS,
    );
    final pointer = t.getSize(workspaceKey('workspace-sort'));
    await mountWorkspace(
      t,
      api,
      size: size,
      inputPlatform: TargetPlatform.android,
    );
    final touch = t.getSize(workspaceKey('workspace-sort'));
    expect(touch.width, greaterThan(pointer.width));
    expect(touch.height, greaterThan(pointer.height));
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-back');
    expect(workspaceKey('entry-synthetic'), findsOneWidget);
  });
  testWidgets('详情读取失败可重试，过期的显示授权丢弃', (t) async {
    api.entryError = OpenErrorView.permissionDenied;
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    expect(workspaceKey('copy-Password'), findsNothing);
    api.entryError = null;
    await t.tap(find.text('重试'));
    await t.pumpAndSettle();
    api.revealDurationMs = -1;
    await tapWorkspace(t, 'reveal-Password');
    expect(api.fieldRequests, [('synthetic', 'Password')]);
    expect(
      find.text(api.revealedValue, findRichText: true).evaluate().isEmpty,
      isTrue,
    );
  });

  testWidgets('回收站可阅读与复制，条目菜单仅提供已接通的操作', (t) async {
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await mountWorkspace(t, api, size: const Size(390, 844));
    expect(workspaceKey('workspace-search'), findsNothing);
    expect(workspaceKey('workspace-sort'), findsNothing);
    await tapWorkspace(t, 'entry-retired');
    await tapWorkspace(t, 'copy-Password');
    expect(api.copiedFields, [('retired', 'Password')]);
    expect(api.fieldRequests, isEmpty);
    expect(workspaceKey('workspace-favorite'), findsNothing);
    await tapWorkspace(t, 'workspace-back');
    expect(workspaceKey('entry-retired'), findsOneWidget);
  });
  testWidgets('同名搜索结果给可容纳的域名和分组保留空间', (t) async {
    api.browseReply = (_) =>
        workspacePage(entries: [workspaceRows.first, atlasNamesake]);
    await mountWorkspace(t, api, size: const Size(390, 844));
    await searchWorkspace(t, 'atlas');
    // Text may be split into spans or adjacent labels. Measure what was laid out.
    final cells = find.descendant(
      of: workspaceKey('entry-atlas-east'),
      matching: find.byType(RichText),
    );
    bool hasVisibleEnd(String text) {
      for (final node in cells.evaluate()) {
        final line = node.renderObject! as RenderParagraph;
        final rendered = line.text.toPlainText();
        final from = rendered.indexOf(text);
        if (from < 0) continue;
        final end = from + text.length;
        final boxes = line.getBoxesForSelection(
          TextSelection(baseOffset: end - 1, extentOffset: end),
        );
        if (!line.didExceedMaxLines &&
            boxes.isNotEmpty &&
            boxes.last.right <= line.size.width + 1) {
          return true;
        }
      }
      return false;
    }

    expect(hasVisibleEnd('@atlas.example'), isTrue);
    expect(hasVisibleEnd('华东'), isTrue);
  });

  test('枚举标签穷尽非空，名称回退和错误抑制路由正确', () {
    for (final action in MenuItemActionView.values) {
      expect(menuItemLabel(action), isNotEmpty);
    }
    for (final kind in TemplateFieldKindView.values) {
      expect(templateFieldLabel(kind), isNotEmpty);
    }
    expect(fallbackVaultName('工作库', 'work.kdbx'), '工作库');
    expect(fallbackVaultName('  ', 'work.kdbx'), 'work.kdbx');
    expect(fallbackVaultName(null, '  '), isNotEmpty);
    expect(fallbackFileName('secret.keyx'), 'secret.keyx');
    expect(fallbackFileName('   '), isNotEmpty);
    expect(fallbackSaveName(const ['LOG']), 'keeva-diagnostics.log');
    expect(fallbackSaveName(const []), isNotEmpty);

    expect(
      workspaceOperationErrorText(DraftSaveIssueView.writeFailed),
      isNotNull,
    );
    for (final blocked in [
      DraftSaveIssueView.externalModification,
      DraftSaveIssueView.conflict,
      DraftSaveIssueView.outcomeUncertain,
    ]) {
      expect(workspaceOperationErrorText(blocked), isNotNull);
      expect(
        workspaceOperationErrorText(blocked, suppressBlockedSave: true),
        isNull,
      );
    }
    expect(workspaceOperationErrorText(StateError('unexpected')), isNotNull);

    String? toast(
      AccessIssueKind kind, {
      OpenErrorView? open,
      QuickUnlockErrorView? quick,
    }) => accessToastText(
      AccessIssue(
        serial: BigInt.one,
        kind: kind,
        openError: open,
        quickError: quick,
      ),
      'Touch ID',
    );
    expect(toast(AccessIssueKind.password), isNull);
    expect(toast(AccessIssueKind.keyFile), isNull);
    expect(
      toast(AccessIssueKind.quick, quick: QuickUnlockErrorView.cancelled),
      isNull,
    );
    expect(
      quickUnlockEnableNotice(
        QuickUnlockErrorView.cancelled,
        BiometricMethod.touchId,
      ),
      isNull,
    );
    expect(toast(AccessIssueKind.open, open: OpenErrorView.notKdbx), isNotNull);
    expect(toast(AccessIssueKind.unavailable), isNotNull);
    expect(toast(AccessIssueKind.saveFailed), isNotNull);
  });

  test('workspaceRemember 忽略过期与被覆盖失败，workspaceFavorite 不覆盖已切换选择', () async {
    final host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
    );
    addTearDown(host.dispose);
    final toasts = <String>[];
    final controller = WorkspaceController(
      host: host,
      onToast: (msg, {bool isError = false}) => toasts.add(msg),
    );
    addTearDown(controller.dispose);
    controller.initialize();

    final first = Completer<void>();
    final second = Completer<void>();
    var call = 0;
    api.onRemember = (_, _) {
      call++;
      if (call == 1) return first.future;
      if (call == 2) return second.future;
      return Future<void>.error(OpenErrorView.staleSession);
    };

    controller.navigate(const BrowseScopeView(kind: ScopeKindView.favorites));
    controller.navigate(const BrowseScopeView(kind: ScopeKindView.recycle));
    first.completeError(OpenErrorView.io);
    await Future<void>.delayed(Duration.zero);
    expect(toasts, isEmpty);

    second.completeError(OpenErrorView.io);
    await Future<void>.delayed(Duration.zero);
    expect(toasts, hasLength(1));

    controller.navigate(const BrowseScopeView(kind: ScopeKindView.all));
    await Future<void>.delayed(Duration.zero);
    expect(toasts, hasLength(1));

    final e1 = workspaceRows[0];
    final e2 = workspaceRows[1];
    controller.select(e1);
    final favGate = Completer<void>();
    api.onFavorite = (_, _, _) => favGate.future;
    final pending = controller.favorite(e1);
    expect(controller.selectionFavorite, e1.favorite);
    controller.select(e2);
    favGate.complete();
    await pending;
    expect(controller.selected?.id, e2.id);
    expect(controller.selectionFavorite, e2.favorite);
  });

  testWidgets('browse 返回 staleSession 时静默抑制错误页并在收到 Locked 推送后切回解锁页', (t) async {
    await mountWorkspace(t, api);
    api.phase = AccessPhase.locked;
    api.browseReply = (_) => throw OpenErrorView.staleSession;
    await tapWorkspace(t, 'workspace-favorites');
    expect(find.textContaining('密码库已锁定'), findsNothing);
    expect(find.text('重试'), findsNothing);

    api.uiHub.bump(access: true);
    api.uiHub.emitNotice(
      const GlobalNoticeView.locked(reason: LockReasonView.idle),
    );
    await t.pumpAndSettle();
    expect(find.byType(UnlockPage), findsOneWidget);
  });

  testWidgets('移动端只读列表底部胶囊导航居中且隐藏新建按钮，顶栏可锁定', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844));
    expect(workspaceKey('workspace-bottom-nav'), findsOneWidget);
    expect(workspaceKey('workspace-bottom-nav-all'), findsOneWidget);
    expect(workspaceKey('workspace-bottom-nav-totp'), findsOneWidget);
    expect(workspaceKey('workspace-bottom-nav-favorites'), findsOneWidget);
    expect(workspaceKey('workspace-new-entry'), findsNothing);
    expect(workspaceKey('workspace-add-totp'), findsNothing);
    expect(workspaceKey('workspace-header-lock'), findsOneWidget);
    final dockRectAll = t.getRect(workspaceKey('workspace-bottom-nav'));

    await tapWorkspace(t, 'workspace-bottom-nav-totp');
    expect(api.workspaceQueries.last.scope.kind, ScopeKindView.totp);
    expect(workspaceKey('workspace-bottom-nav'), findsOneWidget);
    expect(workspaceKey('workspace-add-totp'), findsNothing);
    expect(t.getRect(workspaceKey('workspace-bottom-nav')), dockRectAll);

    await tapWorkspace(t, 'workspace-bottom-nav-favorites');
    expect(api.workspaceQueries.last.scope.kind, ScopeKindView.favorites);
    expect(workspaceKey('workspace-add-totp'), findsNothing);
    expect(t.getRect(workspaceKey('workspace-bottom-nav')), dockRectAll);

    await tapWorkspace(t, 'workspace-bottom-nav-all');
    expect(api.workspaceQueries.last.scope.kind, ScopeKindView.all);

    await tapWorkspace(t, 'workspace-header-lock');
    await t.pumpAndSettle();
    expect(find.byType(UnlockPage), findsOneWidget);
  });

  testWidgets('移动端列表中部右滑打开侧边栏，进入条目详情后右滑不再打开侧边栏', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844));
    await t.dragFrom(const Offset(200, 420), const Offset(220, 0));
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);

    await t.dragFrom(const Offset(200, 420), const Offset(-220, 0));
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);

    await tapWorkspace(t, 'entry-synthetic');
    await t.dragFrom(const Offset(200, 420), const Offset(220, 0));
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
  });
}
