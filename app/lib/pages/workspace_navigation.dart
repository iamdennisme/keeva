import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_structure.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'workspace_models.dart';
import 'workspace_navigation_items.dart';
import 'workspace_navigation_rows.dart';
import 'workspace_navigation_vault.dart';
import 'workspace_structure.dart';

export 'workspace_navigation_rows.dart' show WorkspaceTagSheet;

/// Workspace sidebar / navigation rail / drawer pane backed by a virtualized
/// flat [ListView.builder] over visible navigation items.
class WorkspaceNavigationPane extends StatefulWidget {
  const WorkspaceNavigationPane({
    super.key,
    required this.model,
    required this.controls,
    required this.actions,
  });

  final WorkspaceNavigationModel model;
  final WorkspaceNavigationControls controls;
  final WorkspaceNavigationActions actions;

  @override
  State<WorkspaceNavigationPane> createState() =>
      _WorkspaceNavigationPaneState();
}

class _WorkspaceNavigationPaneState extends State<WorkspaceNavigationPane> {
  final _groupCache = WorkspaceNavigationCache();
  final Set<String> _expandedGroups = {};
  bool _recycleExpanded = false;
  String? _seededRootId;
  BrowseScopeView? _lastScope;
  int _expandVersion = 0;

  @override
  void initState() {
    super.initState();
    _syncExpansion();
  }

  @override
  void didUpdateWidget(WorkspaceNavigationPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncExpansion();
  }

  /// Seeds the default expansion (level 1 open) once per vault tree. Then it
  /// opens the ancestors of the selected group, so the selection stays visible.
  void _syncExpansion() {
    final model = widget.model;
    final root = model.rootGroup;
    if (root == null) return;
    var changed = false;
    if (_seededRootId != root.id) {
      _seededRootId = root.id;
      _lastScope = null;
      _expandedGroups.clear();
      _recycleExpanded = false;
      for (final group in root.children) {
        if (group.children.isNotEmpty) _expandedGroups.add(group.id);
      }
      changed = true;
    }
    final scope = model.scope;
    if (_lastScope != scope) {
      _lastScope = scope;
      if (scope.kind == ScopeKindView.group && scope.value != null) {
        final found = findGroupAncestorIds(
          root,
          model.recycleGroups,
          scope.value!,
        );
        if (found != null) {
          for (final id in found.ancestorIds) {
            changed = _expandedGroups.add(id) || changed;
          }
          if (_recycleExpanded != found.inRecycle) {
            _recycleExpanded = found.inRecycle;
            changed = true;
          }
        }
      } else if (scope.kind != ScopeKindView.recycle && _recycleExpanded) {
        _recycleExpanded = false;
        changed = true;
      }
    }
    if (changed) _expandVersion++;
  }

  void _toggleGroup(String id) => setState(() {
    if (!_expandedGroups.remove(id)) _expandedGroups.add(id);
    _expandVersion++;
  });

  void _toggleRecycle() => setState(() {
    _recycleExpanded = !_recycleExpanded;
    _expandVersion++;
  });

  Widget _wrapAction(
    Widget action, {
    required bool pointerRail,
    double gap = 0,
  }) {
    if (!pointerRail) return action;
    final constrained = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: KIconSize.navSlot + 2 * KSpace.sm,
      ),
      child: action,
    );
    return gap > 0
        ? Padding(
            padding: EdgeInsets.only(top: gap),
            child: constrained,
          )
        : constrained;
  }

  void _openCreateGroup(String rootGroupId) => widget.actions.onOpenStructure(
    StructureRequest(
      StructureIntentView(
        kind: StructureIntentKindView.createGroup,
        group: rootGroupId,
      ),
      nameTitle: '新建分组',
    ),
  );

  Widget _buildScopeRow({
    required Key key,
    required BrowseScopeView scope,
    required String label,
    required Widget icon,
    required Color fill,
    required Color ink,
    required Color iconSolid,
    required bool pointerRail,
    int depth = 0,
    int? count,
    double railGap = 0,
    bool showDisclosureSlot = false,
    bool hasChildren = false,
    bool isExpanded = false,
    VoidCallback? onToggleExpand,
    Key? toggleKey,
    String? tooltipMessage,
  }) => _wrapAction(
    NavigationRow(
      key: key,
      label: label,
      icon: icon,
      fill: fill,
      ink: ink,
      iconSolid: iconSolid,
      rail: widget.model.rail,
      drawer: widget.model.drawer,
      depth: depth,
      group: scope.kind == ScopeKindView.group,
      count: count,
      selected: widget.model.scope == scope,
      onTap: () => widget.actions.onNavigateScope(scope),
      showDisclosureSlot: showDisclosureSlot,
      hasChildren: hasChildren,
      isExpanded: isExpanded,
      onToggleExpand: onToggleExpand,
      toggleKey: toggleKey,
      tooltipMessage: tooltipMessage,
    ),
    pointerRail: pointerRail,
    gap: railGap,
  );

  Widget _buildGroupItem(KUi ui, NavGroupItem item, bool pointerRail) {
    final c = ui.colors;
    final (fill, ink, solid) = switch (item.colorSlot) {
      0 => (c.blueC, c.onBlueC, c.blue),
      1 => (c.orangeC, c.onOrangeC, c.orange),
      2 => (c.tealC, c.onTealC, c.teal),
      _ => (c.roseC, c.onRoseC, c.rose),
    };
    final initial = widget.model.rail ? entryMonogram(item.group.name) : '';
    final scope = BrowseScopeView(
      kind: ScopeKindView.group,
      value: item.group.id,
    );
    final tree = !widget.model.rail && !widget.model.drawer;
    return _buildScopeRow(
      key: Key('group-${item.group.id}'),
      scope: scope,
      label: item.group.name,
      icon: initial.isEmpty
          ? const IdentityGlyphIcon(IdentityGlyph.folder)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                initial,
                maxLines: 1,
                style: ui
                    .style(
                      ui.type.navigation,
                      color: widget.model.scope == scope ? solid : ink,
                    )
                    .copyWith(fontWeight: KTypeTokens.semibold),
              ),
            ),
      fill: fill,
      ink: ink,
      iconSolid: solid,
      pointerRail: pointerRail,
      depth: item.depth,
      showDisclosureSlot: tree,
      hasChildren: item.hasChildren,
      isExpanded: item.isExpanded,
      onToggleExpand: tree && item.hasChildren
          ? () => _toggleGroup(item.group.id)
          : null,
      toggleKey: Key('group-toggle-${item.group.id}'),
      tooltipMessage: tree && item.depth >= kSidebarIndentCap
          ? item.fullPath
          : null,
    );
  }

  Widget _buildItem(KUi ui, NavItem item, bool pointerRail) {
    final c = ui.colors;
    switch (item) {
      case NavAllItem() ||
          NavFavoritesItem() ||
          NavTotpItem() ||
          NavPasskeyItem() ||
          NavTagsItem() ||
          NavGeneratorItem() ||
          NavRecycleItem():
        return _buildPrimaryItem(ui, item, pointerRail);
      case NavSpacerItem(:final height):
        return SizedBox(height: height);
      case NavDividerItem(
        :final dividerKey,
        :final height,
        :final useBorderThickness,
      ):
        return Divider(
          key: dividerKey,
          color: c.outline,
          height: height,
          thickness: useBorderThickness ? KStroke.border : null,
        );
      case NavPointerRailAddGroupItem() ||
          NavRailAddGroupItem() ||
          NavGroupsHeadingItem() ||
          NavGroupItem() ||
          NavNewGroupRowItem():
        return _buildGroupSectionItem(ui, item, pointerRail);
      case NavPointerRailRecycleDividerItem():
        return Padding(
          padding: const EdgeInsets.only(
            top: KSpace.sm,
            bottom: KSpace.md - KStroke.border,
          ),
          child: Divider(
            color: c.outline,
            height: KStroke.border,
            thickness: KStroke.border,
          ),
        );
    }
  }

  Widget _buildPrimaryItem(KUi ui, NavItem item, bool pointerRail) {
    final c = ui.colors;
    final model = widget.model;
    switch (item) {
      case NavAllItem(:final count):
        return _buildScopeRow(
          key: const Key('group-all'),
          scope: const BrowseScopeView(kind: ScopeKindView.all),
          label: '全部',
          icon: const IdentityGlyphIcon(IdentityGlyph.vault),
          fill: c.primaryContainer,
          ink: c.onPrimaryContainer,
          iconSolid: c.primary,
          pointerRail: pointerRail,
          count: count,
        );
      case NavFavoritesItem():
        return _buildScopeRow(
          key: const Key('workspace-favorites'),
          scope: const BrowseScopeView(kind: ScopeKindView.favorites),
          label: '收藏',
          icon: const IdentityGlyphIcon(IdentityGlyph.star),
          fill: c.roseC,
          ink: c.onRoseC,
          iconSolid: c.rose,
          pointerRail: pointerRail,
          railGap: KSpace.xs,
        );
      case NavTotpItem(:final count):
        return _buildScopeRow(
          key: const Key('workspace-totp'),
          scope: const BrowseScopeView(kind: ScopeKindView.totp),
          label: '二次验证码',
          icon: const IdentityGlyphIcon(IdentityGlyph.timer),
          fill: c.tealC,
          ink: c.onTealC,
          iconSolid: c.teal,
          pointerRail: pointerRail,
          count: count,
          railGap: KSpace.xs,
        );
      case NavPasskeyItem(:final count):
        return _buildScopeRow(
          key: const Key('workspace-passkey'),
          scope: const BrowseScopeView(kind: ScopeKindView.passkey),
          label: '通行密钥',
          icon: const GlyphIcon(Glyph.fingerprint),
          fill: c.tealC,
          ink: c.onTealC,
          iconSolid: c.teal,
          pointerRail: pointerRail,
          count: count,
          railGap: KSpace.xs,
        );
      case NavTagsItem():
        return _wrapAction(
          NavigationTagRow(
            tags: model.tags,
            scope: model.scope,
            rail: model.rail,
            drawer: model.drawer,
            onOpenTagSheet: widget.actions.onOpenTagSheet,
            onNavigateScope: widget.actions.onNavigateScope,
          ),
          pointerRail: pointerRail,
          gap: KSpace.xs,
        );
      case NavGeneratorItem(:final railGap):
        return _wrapAction(
          NavigationRow(
            key: const Key('workspace-generator'),
            label: '生成密码',
            icon: const IdentityGlyphIcon(IdentityGlyph.passwordGenerate),
            fill: c.tealC,
            ink: c.onTealC,
            rail: model.rail,
            drawer: model.drawer,
            focusNode: widget.controls.generatorFocus,
            onTap: widget.actions.onOpenGenerator,
          ),
          pointerRail: pointerRail,
          gap: railGap,
        );
      case NavRecycleItem(:final hasChildren, :final isExpanded):
        return _buildScopeRow(
          key: const Key('workspace-recycle'),
          scope: const BrowseScopeView(kind: ScopeKindView.recycle),
          label: '回收站',
          icon: const IdentityGlyphIcon(IdentityGlyph.trash),
          fill: c.roseC,
          ink: c.onRoseC,
          iconSolid: c.rose,
          pointerRail: pointerRail,
          showDisclosureSlot: hasChildren,
          hasChildren: hasChildren,
          isExpanded: isExpanded,
          onToggleExpand: hasChildren ? _toggleRecycle : null,
          toggleKey: const Key('workspace-recycle-toggle'),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildGroupSectionItem(KUi ui, NavItem item, bool pointerRail) {
    final c = ui.colors;
    switch (item) {
      case NavPointerRailAddGroupItem(:final rootGroupId):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
          child: widget.model.canWrite
              ? Center(
                  child: KIconAction(
                    key: const Key('workspace-new-group'),
                    label: '新建分组',
                    glyph: Glyph.plus,
                    onPressed: () => _openCreateGroup(rootGroupId),
                  ),
                )
              : null,
        );
      case NavRailAddGroupItem(:final rootGroupId):
        return Center(
          child: KIconAction(
            key: const Key('workspace-new-group'),
            label: '新建分组',
            glyph: Glyph.plus,
            onPressed: () => _openCreateGroup(rootGroupId),
          ),
        );
      case NavGroupsHeadingItem():
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.sm,
            vertical: KSpace.xs,
          ),
          child: Text(
            '分组',
            style: ui.style(
              KTypeTokens.settingsSection,
              color: c.onSurfaceVariant,
            ),
          ),
        );
      case NavGroupItem():
        return _buildGroupItem(ui, item, pointerRail);
      case NavNewGroupRowItem(:final rootGroupId):
        return _wrapAction(
          NavigationRow(
            key: const Key('workspace-new-group'),
            label: '新建分组',
            icon: const GlyphIcon(Glyph.plus),
            fill: c.neutralC,
            ink: c.onSurfaceVariant,
            rail: false,
            drawer: widget.model.drawer,
            group: true,
            onTap: () => _openCreateGroup(rootGroupId),
          ),
          pointerRail: pointerRail,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildDrawerFooterAction(
    KUi ui, {
    required Key key,
    required String label,
    required Glyph glyph,
    required Color fill,
    required Color border,
    required VoidCallback onTap,
    bool emphasized = false,
  }) {
    final c = ui.colors;
    final ink = emphasized ? c.onSurface : c.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(KRadius.pill),
        border: Border.all(color: border, width: KStroke.border),
      ),
      child: KListAction(
        key: key,
        label: label,
        minHeight: ui.actionExtent,
        cornerRadius: KRadius.pill,
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: KSpace.xs,
              children: [
                GlyphIcon(glyph, size: KIconSize.md, color: ink),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui
                        .style(ui.type.control, color: c.onSurface)
                        .copyWith(
                          fontWeight: emphasized ? KTypeTokens.medium : null,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDrawerSections(KUi ui, List<NavItem> items) {
    final c = ui.colors;
    final model = widget.model;
    final primary = <Widget>[];
    final groups = <Widget>[];
    final tools = <Widget>[];
    for (final item in items) {
      switch (item) {
        case NavAllItem() ||
            NavFavoritesItem() ||
            NavTotpItem() ||
            NavPasskeyItem() ||
            NavTagsItem():
          primary.add(_buildPrimaryItem(ui, item, false));
        case NavGroupItem():
          groups.add(_buildGroupItem(ui, item, false));
        case NavGeneratorItem() || NavRecycleItem():
          tools.add(_buildPrimaryItem(ui, item, false));
        default:
          break;
      }
    }
    return ListView(
      padding: EdgeInsets.zero,
      key: const PageStorageKey('navigation'),
      children: [
        if (primary.isNotEmpty) KSheetGroup(fill: c.surface, children: primary),
        if (model.hasVault && (groups.isNotEmpty || model.canWrite)) ...[
          const SizedBox(height: KSpace.md),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: KSpace.sm,
              bottom: KSpace.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '分组',
                    style: ui.style(
                      KTypeTokens.settingsSection,
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                if (model.canWrite && model.rootGroup != null)
                  KButton(
                    '新建',
                    key: const Key('workspace-new-group'),
                    glyph: Glyph.plus,
                    kind: KButtonKind.quiet,
                    layout: KButtonLayout.compact,
                    onPressed: () => _openCreateGroup(model.rootGroup!.id),
                  ),
              ],
            ),
          ),
          if (groups.isNotEmpty) KSheetGroup(fill: c.surface, children: groups),
        ],
        if (tools.isNotEmpty) ...[
          const SizedBox(height: KSpace.md),
          KSheetGroup(fill: c.surface, children: tools),
        ],
      ],
    );
  }

  List<Widget> _buildFooter(KUi ui) {
    final c = ui.colors;
    final model = widget.model;
    final rule = Divider(
      key: const Key('workspace-navigation-footer-rule'),
      color: ui.liquid || model.drawer
          ? c.outline.withValues(alpha: KStateOpacity.navigationDivider)
          : c.outline,
      thickness: KStroke.border,
      height: KStroke.border,
    );
    if (model.drawer) {
      return [
        rule,
        const SizedBox(height: KSpace.sm),
        Row(
          spacing: KSpace.sm,
          children: [
            if (widget.actions.onOpenSettings case final openSettings?)
              Expanded(
                child: _buildDrawerFooterAction(
                  ui,
                  key: const Key('workspace-settings'),
                  label: '设置',
                  glyph: Glyph.settings,
                  fill: c.surface,
                  border: c.outline,
                  onTap: openSettings,
                ),
              ),
            Expanded(
              child: _buildDrawerFooterAction(
                ui,
                key: const Key('lock'),
                label: '锁定',
                glyph: Glyph.lock,
                fill: c.containerHigh,
                border: c.outlineStrong.withValues(
                  alpha: KStateOpacity.navigationDivider,
                ),
                emphasized: true,
                onTap: widget.actions.onLock,
              ),
            ),
          ],
        ),
      ];
    }
    return [
      rule,
      const SizedBox(height: KSpace.sm),
      if (widget.actions.onOpenSettings case final openSettings?) ...[
        NavigationRow(
          key: const Key('workspace-settings'),
          label: '设置',
          icon: const GlyphIcon(Glyph.settings),
          fill: c.neutralC,
          ink: c.onNeutralC,
          rail: model.rail,
          drawer: model.drawer,
          onTap: openSettings,
        ),
        const SizedBox(height: KSpace.xs),
      ],
      NavigationRow(
        key: const Key('lock'),
        label: '锁定',
        icon: const GlyphIcon(Glyph.lock),
        fill: c.container,
        ink: c.onSurface,
        rail: model.rail,
        drawer: model.drawer,
        tonalCommand: true,
        onTap: widget.actions.onLock,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final model = widget.model;
    final rail = model.rail;
    final drawer = model.drawer;
    final pointerRail = rail && !ui.touch;
    final items = buildNavigationItems(
      rail: rail,
      drawer: drawer,
      pointerRail: pointerRail,
      hasVault: model.hasVault,
      canWrite: model.canWrite,
      totalEntries: model.totalEntries,
      totpEntries: model.totpEntries,
      passkeyEntries: model.passkeyEntries,
      rootGroup: model.rootGroup,
      groupCache: _groupCache,
      recycleGroups: model.recycleGroups,
      expandedGroupIds: _expandedGroups,
      recycleExpanded: _recycleExpanded,
      expandVersion: _expandVersion,
    );
    final chrome = KWindowChrome.directionalPaddingOf(context);
    final dragTop = drawer ? 0.0 : chrome.top;
    return KGlassSurface.workspaceSidebar(
      ui,
      drawer: drawer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (dragTop > 0)
            SizedBox(height: dragTop, child: const KWindowDragArea()),
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                (drawer ? KSpace.lg : KSpace.md) + chrome.start,
                KWindowChrome.topBarSpacing(context) - dragTop,
                drawer ? KSpace.lg : KSpace.md,
                math.max(KSpace.lg, chrome.bottom + KSpace.sm),
              ),
              child: Column(
                children: [
                  ConstrainedBox(
                    key: const Key('workspace-vault-heading'),
                    constraints: BoxConstraints(
                      minHeight: ui.metrics.settingsRow,
                    ),
                    child: Center(
                      heightFactor: 1,
                      child: WorkspaceNavigationVaultIdentity(
                        vault: model.target,
                        rail: rail,
                        writeRestriction: model.writeRestriction,
                        onVisibilityChanged:
                            widget.actions.onVaultInfoVisibilityChanged,
                      ),
                    ),
                  ),
                  if (!drawer) const SizedBox(height: KSpace.lg),
                  Expanded(
                    child: drawer
                        ? _buildDrawerSections(ui, items)
                        : ListView.builder(
                            padding: EdgeInsets.zero,
                            key: PageStorageKey(rail ? 'rail' : 'navigation'),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final built = _buildItem(
                                ui,
                                items[index],
                                pointerRail,
                              );
                              if (rail && !pointerRail && index > 0) {
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    top: KSpace.xs,
                                  ),
                                  child: built,
                                );
                              }
                              return built;
                            },
                          ),
                  ),
                  ..._buildFooter(ui),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
