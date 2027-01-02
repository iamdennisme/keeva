import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:material_ui/material_ui.dart'
    show Divider, Size, Key, PageStorageKey, Text, Row, Offset;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/pages/workspace_navigation_items.dart'
    show findGroupAncestorIds, flattenNavigationGroups, flattenRecycleGroups;
import 'package:keeva/pages/workspace_structure.dart'
    show structureConfirmationDetail;
import 'package:keeva/src/rust/api/vault.dart'
    show GroupNodeView, RemoveMenuKindView;
import 'package:keeva/src/rust/api/menu.dart';
import 'package:keeva/src/rust/api/migration.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/api/workspace_structure.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart'
    show KBreakpoint, KSpace, KControlMetrics, KControlShared, KPopover;
import 'package:keeva/ui/ui.dart'
    show
        KButton,
        KButtonKind,
        KButtonLayout,
        KConfirmation,
        KDialogShell,
        KGlassSurface,
        KMenuRow,
        KUi;

import 'support/structure_fixture.dart';
import 'support/workspace_fixture.dart';
import 'support/workspace_harness.dart';

class _StructureFixture extends WorkspaceStructureFixture {
  bool recycleEnabled = true;
  bool failDestination = false;

  @override
  StructureDestinationPageView
  crateApiWorkspaceStructureWorkspaceStructureDestinations({
    required String session,
    required BigInt reference,
    String? parent,
  }) {
    if (failDestination) {
      throw const StructureIssueView(
        kind: StructureIssueKindView.illegalDestination,
      );
    }
    return super.crateApiWorkspaceStructureWorkspaceStructureDestinations(
      session: session,
      reference: reference,
      parent: parent,
    );
  }

  @override
  BrowsePageView crateApiWorkspaceWorkspaceBrowse({
    required String session,
    required BrowseScopeView scope,
    required String query,
    required BrowseOrderView order,
    required bool descending,
    String? selectedId,
  }) {
    final page = super.crateApiWorkspaceWorkspaceBrowse(
      session: session,
      scope: scope,
      query: query,
      order: order,
      descending: descending,
      selectedId: selectedId,
    );
    if (recycleEnabled) return page;
    GroupNodeView withPermGroup(GroupNodeView group) => GroupNodeView(
      id: group.id,
      name: group.name,
      children: [for (final child in group.children) withPermGroup(child)],
      entryCount: group.entryCount,
      removeMenu: RemoveMenuKindView.deletePermanently,
    );
    return BrowsePageView(
      totpEntries: 0,
      groups: [for (final group in page.groups) withPermGroup(group)],
      entries: [
        for (final entry in page.entries)
          BrowseEntryView(
            id: entry.id,
            title: entry.title,
            username: entry.username,
            groupId: entry.groupId,
            groupName: entry.groupName,
            favorite: entry.favorite,
            safeNote: entry.safeNote,
            template: entry.template,
            recycled: entry.recycled,
            iconId: entry.iconId,
            customIconId: entry.customIconId,
            createdAt: entry.createdAt,
            modifiedAt: entry.modifiedAt,
            titleSection: entry.titleSection,
            glyph: entry.glyph,
            toneSlot: entry.toneSlot,
            removeMenu: RemoveMenuKindView.deletePermanently,
            hasPasskey: false,
          ),
      ],
      total: page.total,
      selectedMatches: page.selectedMatches,
      scopeName: page.scopeName,
      parentScope: page.parentScope,
      inRecycle: page.inRecycle,
      totalEntries: page.totalEntries,
      favoriteEntries: page.favoriteEntries,
      showSections: page.showSections,
      removeMenu: RemoveMenuKindView.deletePermanently,
      passkeyEntries: 0,
    );
  }

  @override
  LibrarySettingsView crateApiWorkspaceSaveWorkspaceLibrarySettings({
    required String session,
  }) => recycleEnabled
      ? super.crateApiWorkspaceSaveWorkspaceLibrarySettings(session: session)
      : const LibrarySettingsView(
          historyEnabled: true,
          recycleEnabled: false,
          kdbxVersion: KdbxVersionView(major: 4, minor: 1),
          kdfKind: KdfKindView.argon2Id,
        );

  @override
  StructurePreviewView crateApiWorkspaceStructureWorkspacePreviewStructure({
    required String session,
    required StructureIntentView intent,
  }) {
    final preview = super.crateApiWorkspaceStructureWorkspacePreviewStructure(
      session: session,
      intent: intent,
    );
    if (intent.kind != StructureIntentKindView.remove ||
        intent.object?.id != 'retired') {
      return preview;
    }
    return StructurePreviewView(
      reference: preview.reference,
      action: StructureActionView.deletePermanently,
      needsConfirmation: true,
      destination: StructureDestinationKindView.none,
      name: recycledWorkspaceEntry.title,
    );
  }
}

void main() {
  final api = _StructureFixture();
  RustLib.initMock(api: api);
  setUp(api.resetStructure);

  Future<void> rightClick(WidgetTester t, String key) async {
    final row = workspaceKey(key);
    await t.ensureVisible(row);
    await t.tap(
      row,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await t.pumpAndSettle();
  }

  for (final size in [const Size(320, 844), const Size(1280, 800)]) {
    testWidgets('可写分组在 $size 的顶栏或浮动新建布局正确', (t) async {
      await mountWorkspace(t, api, size: size, textScale: 1.3);
      if (size.width == 320) await tapWorkspace(t, 'workspace-drawer');
      await tapWorkspace(t, 'group-work');
      final actions = t.getRect(workspaceKey('workspace-group-actions'));
      final create = t.getRect(workspaceKey('workspace-new-entry'));
      if (size.width >= KBreakpoint.medium) {
        expect(create.left - actions.right, KSpace.sm);
      } else {
        expect(create.bottom, greaterThan(actions.bottom));
        expect(create.right, lessThanOrEqualTo(size.width));
        expect(create.height, greaterThanOrEqualTo(KControlShared.fabHeight));
      }
    });
  }

  testWidgets('点击外部取消新建分组但不取消永久删除确认', (t) async {
    await mountWorkspace(t, api, size: const Size(1280, 800));
    await tapWorkspace(t, 'workspace-new-group');
    expect(workspaceKey('workspace-structure-name'), findsOneWidget);
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    expect(workspaceKey('workspace-structure-name'), findsNothing);
    expect(api.committed, isEmpty);

    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await mountWorkspace(t, api);
    await rightClick(t, 'entry-retired');
    await tapWorkspace(t, 'workspace-entry-remove');
    expect(find.byType(KConfirmation), findsOneWidget);
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    expect(find.byType(KConfirmation), findsOneWidget);
    expect(api.committed, isEmpty);
    await t.tap(find.widgetWithText(KButton, '取消'));
    await t.pumpAndSettle();
  });

  testWidgets('右键菜单用被点击条目，保留当前阅读，并复用移动预览', (t) async {
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    await rightClick(t, 'entry-aurora');
    expect(api.previews, isEmpty);
    final move = workspaceKey('workspace-entry-move');
    final menu = find
        .ancestor(of: move, matching: find.byType(KGlassSurface))
        .first;
    expect(t.getSize(move).height, KPopover.contextRow);
    expect(t.getSize(menu).width, KPopover.contextWidth);
    await tapWorkspace(t, 'workspace-entry-move');
    expect(api.previews.single.object?.id, 'aurora');
    expect(api.previews.single.kind, StructureIntentKindView.move);
    await tapWorkspace(t, 'workspace-structure-cancel');
    await tapWorkspace(t, 'copy-Password');
    expect(api.copiedFields.single, ('synthetic', 'Password'));
    await tapWorkspace(t, 'workspace-entry-actions');
    await tapWorkspace(t, 'workspace-entry-move');
    expect(api.previews.last.object?.id, 'synthetic');
    expect(api.previews.last.kind, StructureIntentKindView.move);
  });

  testWidgets('关闭回收站后，条目和分组菜单显示永久删除', (t) async {
    api.recycleEnabled = false;
    addTearDown(() => api.recycleEnabled = true);
    api.browseReply = (_) => workspacePage(groups: workspaceRoot.children);
    await mountWorkspace(t, api);
    await rightClick(t, 'entry-synthetic');
    expect(find.text('永久删除…').hitTestable(), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await rightClick(t, 'workspace-child-work');
    expect(find.text('永久删除…').hitTestable(), findsOneWidget);
    expect(api.previews, isEmpty);
    expect(api.committed, isEmpty);
  });

  testWidgets('分组右键同样把该分组引用交给 Rust', (t) async {
    api.browseReply = (_) => workspacePage(groups: workspaceRoot.children);
    await mountWorkspace(t, api);
    await rightClick(t, 'workspace-child-work');
    await t.tap(find.text('移动…'));
    await t.pumpAndSettle();
    expect(api.previews.single.object?.kind, StructureObjectKindView.group);
    expect(api.previews.single.object?.id, 'work');
  });

  testWidgets('收起侧栏保留新建分组，输入名称后才可创建', (t) async {
    await mountWorkspace(t, api, size: const Size(1120, 760));
    expect(workspaceKey('workspace-vault-read-only'), findsNothing);
    expect(
      t.getCenter(workspaceKey('workspace-new-group')).dx,
      t.getCenter(workspaceKey('group-all')).dx,
    );
    await tapWorkspace(t, 'workspace-new-group');
    expect(
      t.widget<KDialogShell>(find.byType(KDialogShell)).showClose,
      isFalse,
    );
    final create = find.widgetWithText(KButton, '创建');
    expect(t.widget<KButton>(create).onPressed, isNull);
    expect(
      t.getTopLeft(create).dy -
          t.getBottomLeft(workspaceKey('workspace-structure-name')).dy,
      KSpace.lg,
    );
    await t.enterText(workspaceKey('workspace-structure-name'), '合成分组');
    await t.pumpAndSettle();
    await t.tap(create);
    await t.pumpAndSettle();
    expect(api.previews.single.kind, StructureIntentKindView.createGroup);
    expect(api.previews.single.name, '合成分组');
    expect(api.committed, hasLength(1));
  });

  testWidgets('永久删除前单独显示对象名称和后果', (t) async {
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await mountWorkspace(t, api);
    await rightClick(t, 'entry-retired');
    final remove = t.widget<KMenuRow>(workspaceKey('workspace-entry-remove'));
    expect(remove.label, '永久删除…');
    expect(remove.destructive, isTrue);
    await tapWorkspace(t, 'workspace-entry-remove');
    final confirm = t.widget<KConfirmation>(find.byType(KConfirmation));
    expect(confirm.title, '永久删除「${recycledWorkspaceEntry.title}」？');
    expect(confirm.subject, isNull);
    expect(confirm.detail, '历史版本和附件也会一并移除，无法恢复。');
    expect(api.committed, isEmpty);
    await t.tap(find.widgetWithText(KButton, '取消'));
    await t.pumpAndSettle();
    expect(api.cancelled, [BigInt.from(27)]);
  });

  testWidgets('永久删除确认框随左右安全区变化', (t) async {
    const size = Size(390, 844);
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await mountWorkspace(t, api, size: size);
    await tapWorkspace(t, 'entry-retired');
    await tapWorkspace(t, 'workspace-entry-actions');
    await tapWorkspace(t, 'workspace-entry-remove');
    final panel = find.descendant(
      of: find.byType(KConfirmation),
      matching: find.byType(KGlassSurface),
    );
    for (final padding in [
      const FakeViewPadding(left: 60),
      const FakeViewPadding(right: 60),
    ]) {
      t.view
        ..padding = padding
        ..viewPadding = padding;
      await t.pumpAndSettle();
      final bounds = t.getRect(panel);
      expect(bounds.left, padding.left + KSpace.xl);
      expect(size.width - bounds.right, padding.right + KSpace.xl);
      expect(
        find.widgetWithText(KButton, '永久删除').hitTestable(),
        findsOneWidget,
      );
    }
    await t.tap(find.widgetWithText(KButton, '取消'));
    await t.pumpAndSettle();
    expect(api.cancelled, [BigInt.from(27)]);
    expect(api.committed, isEmpty);
  });

  testWidgets('恢复成功后提示 Rust 已确认的原分组', (t) async {
    api.restoreDestination = const StructureDestinationChoiceView(
      id: 'original',
      name: '已确认原分组',
      isRoot: false,
      canSelect: true,
      hasChildren: false,
    );
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-retired');
    await tapWorkspace(t, 'workspace-entry-restore');
    expect(api.committed.single.decision.destination, isNull);
    expect(find.text('已恢复到「已确认原分组」'), findsOneWidget);
  });

  testWidgets('原分组不可用时只提示已经确认的新位置', (t) async {
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-retired');
    await tapWorkspace(t, 'workspace-entry-restore');
    expect(api.committed, isEmpty);
    await tapWorkspace(t, 'workspace-structure-target-work');
    expect(api.committed, isEmpty);
    await tapWorkspace(t, 'workspace-structure-select');
    expect(api.committed.single.decision.destination, 'work');
    expect(find.text('已恢复到「工作」'), findsOneWidget);
  });

  testWidgets('Windows 顶栏不显示撤销与重做按钮，快捷键仍调用结构历史', (t) async {
    api.menuItems = const [
      BoundMenuItemView(
        visible: true,
        id: 'undo',
        action: MenuItemActionView.undo,
        enabled: true,
        reference: 'R-structure-undo',
      ),
    ];
    api.menuResults['R-structure-undo'] = () =>
        const MenuResultView(command: MenuItemActionView.undo);
    await mountWorkspace(t, api, inputPlatform: TargetPlatform.windows);
    await rightClick(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-entry-remove');
    expect(workspaceKey('workspace-structure-history'), findsNothing);
    expect(workspaceKey('workspace-structure-undo'), findsNothing);
    expect(workspaceKey('workspace-structure-redo'), findsNothing);
    expect(
      find.descendant(of: workspaceKey('k-toast'), matching: find.text('撤销')),
      findsOneWidget,
    );

    await searchWorkspace(t, 'atlas');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(api.undoRequests, isEmpty);
    await tapWorkspace(t, 'entry-aurora');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(api.undoRequests.single, (
      BigInt.from(84),
      StructureUndoDirectionView.undo,
    ));
    expect(api.menuExecutions.map((item) => item.reference), [
      'R-structure-undo',
    ]);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('搜索范围变化会关闭旧行菜单，不能继续提交选项', (t) async {
    api.browseReply = (call) => workspacePage(
      entries: call.query.isEmpty ? workspaceRows : [workspaceRows[1]],
    );
    await mountWorkspace(t, api);
    await rightClick(t, 'entry-synthetic');
    expect(workspaceKey('workspace-entry-move'), findsOneWidget);
    await searchWorkspace(t, 'aurora');
    expect(workspaceKey('workspace-entry-move'), findsNothing);
    expect(api.previews, isEmpty);
    await rightClick(t, 'entry-aurora');
    await tapWorkspace(t, 'workspace-entry-move');
    expect(api.previews.single.object?.id, 'aurora');
  });

  testWidgets('手机从条目打开移动目标，取消时归还原命令', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844));
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-entry-actions');
    await tapWorkspace(t, 'workspace-entry-move');
    expect(find.text('移动条目'), findsOneWidget);
    expect(
      t.getSize(workspaceKey('workspace-structure-target-ops')).height,
      KControlShared.sheetOptionHeight,
    );
    final current = find.text('工作').hitTestable();
    expect(
      t.getCenter(workspaceKey('workspace-structure-parent')).dy,
      closeTo(t.getCenter(current).dy, 1),
    );
    final picker = t.widget<KDialogShell>(find.byType(KDialogShell));
    expect(picker.trailing?.key, const Key('workspace-structure-cancel'));
    expect(picker.footer?.key, const Key('workspace-structure-select'));
    expect(api.destinationRequests, [null]);
    expect(
      t.widget<KButton>(workspaceKey('workspace-structure-select')).onPressed,
      isNull,
    );
    await tapWorkspace(t, 'workspace-structure-cancel');
    expect(api.previews.single.object?.id, 'synthetic');
    expect(api.previews.single.kind, StructureIntentKindView.move);
    expect(api.cancelled, [BigInt.from(27)]);
    expect(workspaceKey('copy-Password'), findsOneWidget);
  });

  for (final insidePicker in [false, true]) {
    testWidgets('移动位置提示采用触控错误样式（已打开选择器=$insidePicker）', (t) async {
      await mountWorkspace(t, api, size: const Size(390, 844));
      await tapWorkspace(t, 'entry-synthetic');
      await tapWorkspace(t, 'workspace-entry-actions');
      api.failDestination = !insidePicker;
      addTearDown(() => api.failDestination = false);
      await tapWorkspace(t, 'workspace-entry-move');
      if (insidePicker) {
        api.failDestination = true;
        await tapWorkspace(t, 'workspace-structure-parent');
      }
      final issue = find.text('请选择可用的目标分组');
      final ui = KUi.of(t.element(issue));
      final style = t.widget<Text>(issue).style;
      expect(style?.color, ui.colors.error);
      expect(style?.fontSize, ui.type.caption.size);
      if (!insidePicker) {
        expect(find.text('操作失败'), findsOneWidget);
        api.failDestination = false;
        await t.tap(find.text('重试读取分组'));
        await t.pumpAndSettle();
        expect(workspaceKey('workspace-structure-select'), findsOneWidget);
      }
    });
  }

  testWidgets('桌面移动条目提交 Rust 返回的目标和命令引用', (t) async {
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-entry-actions');
    await tapWorkspace(t, 'workspace-entry-move');
    await tapWorkspace(t, 'workspace-structure-parent');
    expect(api.destinationRequests, [null, 'root']);
    final root = t.getRect(find.text('密码库根目录'));
    final group = workspaceKey('workspace-structure-target-work');
    final header = t.getRect(
      find.ancestor(of: find.text('密码库根目录'), matching: find.byType(Row)).first,
    );
    expect(root.left, t.getTopLeft(group).dx);
    expect(header.height, KControlMetrics.touch.target);
    expect(t.getSize(group).height, KControlShared.moveGroupRow);
    expect(t.getTopLeft(group).dy - header.bottom, KSpace.xs);
    await tapWorkspace(t, 'workspace-structure-target-work');
    await tapWorkspace(t, 'workspace-structure-target-ops');
    await tapWorkspace(t, 'workspace-structure-select');
    expect(api.committed.single.reference, BigInt.from(27));
    expect(api.committed.single.decision.destination, 'ops');
    expect(api.cancelled, isEmpty);
    expect(find.text('已移动'), findsOneWidget);
  });

  testWidgets('永久删除历史版本需要确认，并且只提交所选版本', (t) async {
    await mountWorkspace(t, api);
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-history');
    await tapWorkspace(t, 'history-version-1');
    await tapWorkspace(t, 'workspace-history-actions');
    await tapWorkspace(t, 'workspace-history-delete');
    expect(api.deleted, isEmpty);
    expect(find.text('永久删除此历史版本？'), findsOneWidget);
    await t.tap(find.text('永久删除'));
    await t.pumpAndSettle();
    expect(api.deleted.single, ('synthetic', 'older', true));
    expect(workspaceKey('history-version-1'), findsNothing);
    expect(workspaceKey('history-version-0'), findsOneWidget);
  });

  testWidgets('移入回收站后，通知提供撤销按钮', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844));
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-entry-actions');
    await tapWorkspace(t, 'workspace-entry-remove');
    expect(workspaceKey('entry-synthetic'), findsNothing);
    expect(find.text('已移入回收站'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);
  });

  testWidgets('保存进行中显示居中加载指示器且无禁用取消按钮，完成后消失', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844));
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-entry-actions');
    api.commitGate = Completer<void>();
    await t.tap(workspaceKey('workspace-entry-remove'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('正在移入回收站…'), findsOneWidget);
    expect(find.text('请稍候'), findsNothing);
    expect(
      find.byKey(const Key('workspace-structure-saving-spinner')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('workspace-structure-cancel')), findsNothing);
    api.commitGate!.complete();
    await t.pumpAndSettle();
    expect(
      find.byKey(const Key('workspace-structure-saving-spinner')),
      findsNothing,
    );
    expect(workspaceKey('entry-synthetic'), findsNothing);
  });

  testWidgets('手机新建分组后的通知避让右下角新建悬浮按钮', (t) async {
    await mountWorkspace(t, api, size: const Size(390, 844));
    await tapWorkspace(t, 'workspace-drawer');
    await tapWorkspace(t, 'workspace-new-group');
    await t.enterText(workspaceKey('workspace-structure-name'), '合成分组');
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(KButton, '创建'));
    await t.pumpAndSettle();
    final toast = t.getRect(find.byKey(const Key('k-toast')));
    final fab = t.getRect(workspaceKey('workspace-new-entry'));
    expect(toast.bottom, lessThanOrEqualTo(fab.top));
    expect(toast.overlaps(fab), isFalse);
    expect(find.text('撤销'), findsNothing);
  });

  testWidgets('不支持条件发布时，整理和历史删除保持隐藏', (t) async {
    api.undoAvailable = true;
    api.workspaceWriteRestriction =
        WriteRestrictionView.safePublicationUnavailable;
    await mountWorkspace(t, api);
    expect(workspaceKey('workspace-structure-undo'), findsNothing);
    expect(workspaceKey('workspace-structure-redo'), findsNothing);
    await rightClick(t, 'entry-synthetic');
    expect(workspaceKey('workspace-entry-move'), findsNothing);
    await tapWorkspace(t, 'entry-synthetic');
    expect(workspaceKey('workspace-new-group'), findsNothing);
    expect(workspaceKey('workspace-entry-actions'), findsNothing);
    await tapWorkspace(t, 'workspace-history');
    expect(workspaceKey('workspace-history-actions'), findsNothing);
  });

  testWidgets('展开侧栏把「新建分组」收在底栏上方，无分组时不渲染多余分隔线', (t) async {
    await mountWorkspace(t, api, size: const Size(1280, 800));
    expect(find.text('分组'), findsNothing);
    final newGroup = workspaceKey('workspace-new-group');
    expect(newGroup, findsOneWidget);
    final work = t.getRect(workspaceKey('group-work'));
    final recycle = t.getRect(workspaceKey('workspace-recycle'));
    final rule = t.getRect(workspaceKey('workspace-navigation-footer-rule'));
    final newGroupRect = t.getRect(newGroup);
    expect(newGroupRect.top, greaterThanOrEqualTo(recycle.bottom));
    expect(newGroupRect.bottom, lessThanOrEqualTo(rule.top));
    expect(newGroupRect.left, closeTo(work.left, 1));
    await tapWorkspace(t, 'workspace-new-group');
    expect(workspaceKey('workspace-structure-name'), findsOneWidget);

    api.workspaceGroupsRoot = const GroupNodeView(
      id: 'root',
      name: '合成密码库',
      entryCount: 0,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      children: [],
    );
    addTearDown(() => api.workspaceGroupsRoot = workspaceRoot);
    await mountWorkspace(t, api, size: const Size(1280, 800));
    expect(workspaceKey('workspace-recycle'), findsOneWidget);
    expect(workspaceKey('workspace-new-group'), findsOneWidget);
    final navList = find.byKey(const PageStorageKey('navigation'));
    expect(
      find.descendant(of: navList, matching: find.byType(Divider)),
      findsOneWidget,
    );
  });

  testWidgets('紧凑顶栏和分组菜单不再显示撤销与重做按钮', (t) async {
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.group,
      value: 'work',
    );
    addTearDown(
      () => api.initialWorkspaceScope = const BrowseScopeView(
        kind: ScopeKindView.all,
      ),
    );
    await mountWorkspace(t, api, size: const Size(390, 844));
    await tapWorkspace(t, 'entry-synthetic');
    await tapWorkspace(t, 'workspace-entry-actions');
    await tapWorkspace(t, 'workspace-entry-remove');
    expect(workspaceKey('workspace-structure-history'), findsNothing);
    expect(workspaceKey('workspace-structure-undo'), findsNothing);
    expect(workspaceKey('workspace-structure-redo'), findsNothing);
    await tapWorkspace(t, 'workspace-group-actions');
    expect(
      find.descendant(
        of: find.byType(KGlassSurface),
        matching: find.byKey(const Key('workspace-structure-undo')),
      ),
      findsNothing,
    );
  });

  testWidgets('回收站胶囊危险按钮触发清空回收站确认', (t) async {
    api.initialWorkspaceScope = const BrowseScopeView(
      kind: ScopeKindView.recycle,
    );
    api.browseReply = (_) =>
        workspacePage(entries: [recycledWorkspaceEntry], inRecycle: true);
    await mountWorkspace(t, api);
    final emptyButton = t.widget<KButton>(
      workspaceKey('workspace-empty-recycle'),
    );
    expect(emptyButton.kind, KButtonKind.danger);
    expect(emptyButton.layout, KButtonLayout.compact);
    expect(emptyButton.capsule, isTrue);
    await tapWorkspace(t, 'workspace-empty-recycle');
    expect(api.previews.single.kind, StructureIntentKindView.emptyRecycle);
  });

  group('structureConfirmationDetail', () {
    StructurePreviewView preview(
      StructureActionView action, {
      int? groups,
      int? entries,
    }) => StructurePreviewView(
      reference: BigInt.one,
      action: action,
      impact: groups == null && entries == null
          ? null
          : StructureImpactView(
              groups: BigInt.from(groups ?? 0),
              entries: BigInt.from(entries ?? 0),
            ),
      needsConfirmation: true,
      destination: StructureDestinationKindView.none,
    );

    test('covers trash branches without printing zero counts', () {
      expect(
        structureConfirmationDetail(preview(StructureActionView.trash)),
        '可从回收站恢复',
      );
      expect(
        structureConfirmationDetail(
          preview(StructureActionView.trash, groups: 0, entries: 0),
        ),
        '可从回收站恢复',
      );
      expect(
        structureConfirmationDetail(
          preview(StructureActionView.trash, groups: 2, entries: 3),
        ),
        '内含 2 个分组和 3 个条目，清空前可从回收站恢复。',
      );
      final groupsOnly = structureConfirmationDetail(
        preview(StructureActionView.trash, groups: 2, entries: 0),
      );
      expect(groupsOnly, '内含 2 个分组，清空前可从回收站恢复。');
      expect(groupsOnly, isNot(contains('0 个')));

      final entriesOnly = structureConfirmationDetail(
        preview(StructureActionView.trash, groups: 0, entries: 5),
      );
      expect(entriesOnly, '内含 5 个条目，清空前可从回收站恢复。');
      expect(entriesOnly, isNot(contains('0 个')));
    });

    test(
      'covers permanent delete and empty recycle branches without zero counts',
      () {
        for (final action in [
          StructureActionView.deletePermanently,
          StructureActionView.emptyRecycle,
        ]) {
          final expected = action == StructureActionView.emptyRecycle
              ? '回收站内的全部内容将无法恢复。'
              : '删除后无法恢复。';
          expect(structureConfirmationDetail(preview(action)), expected);
          expect(
            structureConfirmationDetail(preview(action, groups: 0, entries: 0)),
            expected,
          );

          final prefix = action == StructureActionView.emptyRecycle
              ? '共'
              : '内含';
          final suffix = action == StructureActionView.emptyRecycle
              ? '清空后无法恢复。'
              : '删除后无法恢复。';
          final both = structureConfirmationDetail(
            preview(action, groups: 1, entries: 2),
          );
          expect(both, '$prefix 1 个分组和 2 个条目，$suffix');

          final entriesOnly = structureConfirmationDetail(
            preview(action, groups: 0, entries: 4),
          );
          expect(entriesOnly, '$prefix 4 个条目，$suffix');
          expect(entriesOnly, isNot(contains('0 个')));

          final groupsOnly = structureConfirmationDetail(
            preview(action, groups: 3, entries: 0),
          );
          expect(groupsOnly, '$prefix 3 个分组，$suffix');
          expect(groupsOnly, isNot(contains('0 个')));
        }
        expect(
          structureConfirmationDetail(
            preview(
              StructureActionView.deletePermanently,
              groups: 0,
              entries: 1,
            ),
            objectKind: StructureObjectKindView.entry,
          ),
          '历史版本和附件也会一并移除，无法恢复。',
        );
        expect(
          structureConfirmationDetail(
            preview(
              StructureActionView.deletePermanently,
              groups: 0,
              entries: 1,
            ),
            objectKind: StructureObjectKindView.group,
          ),
          '内含 1 个条目，删除后无法恢复。',
        );
      },
    );

    test('flattenNavigationGroups 与 findGroupAncestorIds 无深度上限遍历活动树和回收站', () {
      GroupNodeView g(
        String id,
        String name, [
        List<GroupNodeView> c = const [],
      ]) => GroupNodeView(
        id: id,
        name: name,
        children: c,
        entryCount: 0,
        removeMenu: RemoveMenuKindView.moveToRecycle,
      );
      final root = g('root', 'Root', [
        g('g0', 'Work', [
          g('g0-0', 'Ops', [
            g('g0-0-0', 'Prod', [g('g0-0-0-0', 'Deep')]),
          ]),
        ]),
      ]);
      final expanded = flattenNavigationGroups(
        root,
        expanded: true,
        expandedGroupIds: const {'g0', 'g0-0', 'g0-0-0'},
      );
      expect(expanded.map((i) => (i.group.id, i.depth)), [
        ('g0', 0),
        ('g0-0', 1),
        ('g0-0-0', 2),
        ('g0-0-0-0', 3),
      ]);
      final deleted = [
        g('r1', 'Old', [
          g('r1a', 'Nested', [g('r1a1', 'Leaf')]),
        ]),
      ];
      expect(
        flattenRecycleGroups(
          deleted,
          recycleExpanded: true,
          expandedGroupIds: const {'r1', 'r1a'},
        ).map((i) => i.group.id),
        ['r1', 'r1a', 'r1a1'],
      );
      final active = findGroupAncestorIds(root, deleted, 'g0-0-0-0')!;
      expect(active.inRecycle, isFalse);
      expect(active.ancestorIds, ['g0', 'g0-0', 'g0-0-0']);
      final recycled = findGroupAncestorIds(root, deleted, 'r1a1')!;
      expect(recycled.inRecycle, isTrue);
      expect(recycled.ancestorIds, ['r1', 'r1a']);
      expect(findGroupAncestorIds(root, deleted, 'missing'), isNull);
    });
  });
}
