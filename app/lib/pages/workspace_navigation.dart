import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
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

/// Workspace sidebar / navigation rail / drawer pane backed by Liquid Glass
/// 2x2 primary tiles, collapsible groups, and a compact bottom utility tray.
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
  bool _groupsExpanded = true;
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

  /// Keeps nested groups collapsed by default per vault tree, while opening
  /// ancestors of the active group so selection stays visible.
  void _syncExpansion() {
    final model = widget.model;
    final root = model.rootGroup;
    if (root == null) return;
    var changed = false;
    if (_seededRootId != root.id) {
      _seededRootId = root.id;
      _lastScope = null;
      _expandedGroups.clear();
      _groupsExpanded = true;
      _recycleExpanded = false;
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
          if (!found.inRecycle && !_groupsExpanded) {
            _groupsExpanded = true;
            changed = true;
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

  void _toggleGroupsSection() => setState(() {
    _groupsExpanded = !_groupsExpanded;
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

  void _openCreateGroup(AppLocalizations l, String rootGroupId) =>
      widget.actions.onOpenStructure(
        StructureRequest(
          StructureIntentView(
            kind: StructureIntentKindView.createGroup,
            group: rootGroupId,
          ),
          nameTitle: l.navNewGroup,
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

  Widget _buildRailItem(KUi ui, NavItem item, bool pointerRail) {
    final l = context.l10n;
    final c = ui.colors;
    switch (item) {
      case NavAllItem(:final count):
        return _buildScopeRow(
          key: const Key('group-all'),
          scope: const BrowseScopeView(kind: ScopeKindView.all),
          label: l.commonAll,
          icon: const IdentityGlyphIcon(IdentityGlyph.vault),
          fill: c.primaryContainer,
          ink: c.onPrimaryContainer,
          iconSolid: c.primary,
          pointerRail: pointerRail,
          count: count,
        );
      case NavFavoritesItem(:final count):
        return _buildScopeRow(
          key: const Key('workspace-favorites'),
          scope: const BrowseScopeView(kind: ScopeKindView.favorites),
          label: l.commonFavorites,
          icon: const IdentityGlyphIcon(IdentityGlyph.star),
          fill: c.roseC,
          ink: c.onRoseC,
          iconSolid: c.rose,
          pointerRail: pointerRail,
          count: count,
          railGap: KSpace.xs,
        );
      case NavTotpItem(:final count):
        return _buildScopeRow(
          key: const Key('workspace-totp'),
          scope: const BrowseScopeView(kind: ScopeKindView.totp),
          label: l.commonTotp,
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
          label: l.commonPasskey,
          icon: const GlyphIcon(Glyph.fingerprint),
          fill: c.tealC,
          ink: c.onTealC,
          iconSolid: c.teal,
          pointerRail: pointerRail,
          count: count,
          railGap: KSpace.xs,
        );
      case NavRecycleItem(:final hasChildren, :final isExpanded):
        return _buildScopeRow(
          key: const Key('workspace-recycle'),
          scope: const BrowseScopeView(kind: ScopeKindView.recycle),
          label: l.commonRecycleBin,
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
      case NavPointerRailAddGroupItem(:final rootGroupId):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
          child: widget.model.canWrite
              ? Center(
                  child: KIconAction(
                    key: const Key('workspace-new-group'),
                    label: l.navNewGroup,
                    glyph: Glyph.plus,
                    onPressed: () => _openCreateGroup(l, rootGroupId),
                  ),
                )
              : null,
        );
      case NavRailAddGroupItem(:final rootGroupId):
        return Center(
          child: KIconAction(
            key: const Key('workspace-new-group'),
            label: l.navNewGroup,
            glyph: Glyph.plus,
            onPressed: () => _openCreateGroup(l, rootGroupId),
          ),
        );
      case NavGroupItem():
        return _buildGroupItem(ui, item, pointerRail);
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
      case NavGroupsHeadingItem():
        return const SizedBox.shrink();
    }
  }

  Widget _buildPrimaryTile(
    KUi ui, {
    required Key key,
    required BrowseScopeView scope,
    required String label,
    String? semanticsLabel,
    required Widget icon,
    required Color fill,
    required Color ink,
    required Color iconSolid,
    int? count,
  }) {
    final selected = widget.model.scope == scope;
    return KNavTile(
      key: key,
      label: label,
      semanticsLabel: semanticsLabel,
      count: count,
      selected: selected,
      badge: NavigationIcon(
        fill: selected ? ui.colors.surface : fill,
        ink: selected ? iconSolid : ink,
        border: selected
            ? iconSolid.withValues(alpha: KStateOpacity.selectionRim)
            : null,
        child: icon,
      ),
      onPressed: () => widget.actions.onNavigateScope(scope),
    );
  }

  Widget _buildGroupsHeader(
    AppLocalizations l,
    KUi ui,
    String rootGroupId,
    int count,
  ) {
    final c = ui.colors;
    final drawer = widget.model.drawer;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: KSpace.xs,
        bottom: KSpace.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: _groupsExpanded ? l.navCollapseGroups : l.navExpandGroups,
              onTap: _toggleGroupsSection,
              excludeSemantics: true,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: const Key('workspace-groups-toggle'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleGroupsSection,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: drawer
                          ? KControlMetrics.touch.target
                          : KControlMetrics.pointer.target,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: KSpace.xs,
                      children: [
                        RotatedBox(
                          quarterTurns: _groupsExpanded ? 0 : 3,
                          child: GlyphIcon(
                            Glyph.chevron,
                            size: KIconSize.sm,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            l.commonGroups,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.style(
                              KTypeTokens.settingsSection,
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text(
                          '$count',
                          style: ui
                              .style(ui.type.caption, color: c.onSurfaceVariant)
                              .copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.model.canWrite)
            drawer
                ? KButton(
                    l.commonNew,
                    key: const Key('workspace-new-group'),
                    glyph: Glyph.plus,
                    kind: KButtonKind.quiet,
                    layout: KButtonLayout.compact,
                    onPressed: () => _openCreateGroup(l, rootGroupId),
                  )
                : KIconAction(
                    key: const Key('workspace-new-group'),
                    glyph: Glyph.plus,
                    label: l.navNewGroup,
                    onPressed: () => _openCreateGroup(l, rootGroupId),
                  ),
        ],
      ),
    );
  }

  Widget _buildExpandedSections(KUi ui) {
    final l = context.l10n;
    final c = ui.colors;
    final model = widget.model;
    final drawer = model.drawer;
    final root = model.rootGroup;
    final hasGroups =
        model.hasVault &&
        root != null &&
        (root.children.isNotEmpty || model.canWrite);
    final groups = hasGroups && _groupsExpanded
        ? _groupCache.groupsFor(
            root,
            expanded: !drawer,
            expandedGroupIds: _expandedGroups,
            expandVersion: _expandVersion,
          )
        : const <NavGroupItem>[];
    final treeRecycle = !drawer && model.recycleGroups.isNotEmpty;
    final recycleChildren = treeRecycle
        ? flattenRecycleGroups(
            model.recycleGroups,
            recycleExpanded: _recycleExpanded,
            expandedGroupIds: _expandedGroups,
            l10n: l,
          )
        : const <NavGroupItem>[];
    final dividerColor = ui.liquid
        ? c.outline.withValues(alpha: KStateOpacity.navigationDivider)
        : c.outline;
    return ListView(
      padding: EdgeInsets.zero,
      key: const PageStorageKey('navigation'),
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          spacing: KSpace.sm,
          children: [
            Row(
              spacing: KSpace.sm,
              children: [
                Expanded(
                  child: _buildPrimaryTile(
                    ui,
                    key: const Key('group-all'),
                    scope: const BrowseScopeView(kind: ScopeKindView.all),
                    label: l.commonAll,
                    icon: const IdentityGlyphIcon(IdentityGlyph.vault),
                    fill: c.primaryContainer,
                    ink: c.onPrimaryContainer,
                    iconSolid: c.primary,
                    count: model.totalEntries,
                  ),
                ),
                Expanded(
                  child: _buildPrimaryTile(
                    ui,
                    key: const Key('workspace-favorites'),
                    scope: const BrowseScopeView(kind: ScopeKindView.favorites),
                    label: l.commonFavorites,
                    icon: const IdentityGlyphIcon(IdentityGlyph.star),
                    fill: c.roseC,
                    ink: c.onRoseC,
                    iconSolid: c.rose,
                    count: model.favoriteEntries,
                  ),
                ),
              ],
            ),
            Row(
              spacing: KSpace.sm,
              children: [
                Expanded(
                  child: _buildPrimaryTile(
                    ui,
                    key: const Key('workspace-totp'),
                    scope: const BrowseScopeView(kind: ScopeKindView.totp),
                    label: l.navTotpShort,
                    semanticsLabel: l.commonTotp,
                    icon: const IdentityGlyphIcon(IdentityGlyph.timer),
                    fill: c.tealC,
                    ink: c.onTealC,
                    iconSolid: c.teal,
                    count: model.totpEntries,
                  ),
                ),
                Expanded(
                  child: _buildPrimaryTile(
                    ui,
                    key: const Key('workspace-passkey'),
                    scope: const BrowseScopeView(kind: ScopeKindView.passkey),
                    label: l.commonPasskey,
                    icon: const GlyphIcon(Glyph.fingerprint),
                    fill: c.tealC,
                    ink: c.onTealC,
                    iconSolid: c.teal,
                    count: model.passkeyEntries,
                  ),
                ),
              ],
            ),
          ],
        ),
        if (hasGroups) ...[
          const SizedBox(height: KSpace.md),
          _buildGroupsHeader(l, ui, root.id, root.children.length),
          for (final item in groups) _buildGroupItem(ui, item, false),
        ],
        Divider(
          color: dividerColor,
          height: KSpace.lg,
          thickness: KStroke.border,
        ),
        _buildScopeRow(
          key: const Key('workspace-recycle'),
          scope: const BrowseScopeView(kind: ScopeKindView.recycle),
          label: l.commonRecycleBin,
          icon: const IdentityGlyphIcon(IdentityGlyph.trash),
          fill: c.roseC,
          ink: c.onRoseC,
          iconSolid: c.rose,
          pointerRail: false,
          showDisclosureSlot: treeRecycle,
          hasChildren: treeRecycle,
          isExpanded: treeRecycle && _recycleExpanded,
          onToggleExpand: treeRecycle ? _toggleRecycle : null,
          toggleKey: const Key('workspace-recycle-toggle'),
        ),
        for (final item in recycleChildren) _buildGroupItem(ui, item, false),
      ],
    );
  }

  List<Widget> _buildFooter(KUi ui) {
    final l = context.l10n;
    final c = ui.colors;
    final model = widget.model;
    final items = <KNavUtilityTrayItem>[
      if (model.hasVault)
        KNavUtilityTrayItem(
          key: const Key('workspace-generator'),
          label: l.navGeneratorShort,
          tooltip: l.menuGenerator,
          focusNode: widget.controls.generatorFocus,
          icon: IdentityGlyphIcon(
            IdentityGlyph.passwordGenerate,
            size: KIconSize.md,
            color: c.onTealC,
          ),
          onPressed: widget.actions.onOpenGenerator,
        ),
      if (widget.actions.onOpenSettings case final openSettings?)
        KNavUtilityTrayItem(
          key: const Key('workspace-settings'),
          label: l.commonSettings,
          tooltip: l.commonSettings,
          icon: GlyphIcon(
            Glyph.settings,
            size: KIconSize.md,
            color: c.onSurfaceVariant,
          ),
          onPressed: openSettings,
        ),
      KNavUtilityTrayItem(
        key: const Key('lock'),
        label: l.commonLock,
        tooltip: l.commonLock,
        icon: GlyphIcon(Glyph.lock, size: KIconSize.md, color: c.onRoseC),
        onPressed: widget.actions.onLock,
      ),
    ];
    return [
      Divider(
        key: const Key('workspace-navigation-footer-rule'),
        color: ui.liquid || model.drawer
            ? c.outline.withValues(alpha: KStateOpacity.navigationDivider)
            : c.outline,
        thickness: KStroke.border,
        height: KStroke.border,
      ),
      const SizedBox(height: KSpace.sm),
      KNavUtilityTray(
        axis: model.rail ? Axis.vertical : Axis.horizontal,
        items: items,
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
    final railItems = rail
        ? buildNavigationItems(
            rail: true,
            drawer: false,
            pointerRail: pointerRail,
            hasVault: model.hasVault,
            canWrite: model.canWrite,
            totalEntries: model.totalEntries,
            favoriteEntries: model.favoriteEntries,
            totpEntries: model.totpEntries,
            passkeyEntries: model.passkeyEntries,
            rootGroup: model.rootGroup,
            groupCache: _groupCache,
            recycleGroups: model.recycleGroups,
            expandedGroupIds: _expandedGroups,
            groupsExpanded: _groupsExpanded,
            recycleExpanded: _recycleExpanded,
            expandVersion: _expandVersion,
          )
        : const <NavItem>[];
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
                        recent: model.recent,
                        accessActions: model.accessActions,
                        onSelectVault: widget.actions.onSelectVault,
                        onOpenVaultSource: widget.actions.onOpenVaultSource,
                        onCreateVault: widget.actions.onCreateVault,
                        onVisibilityChanged:
                            widget.actions.onVaultInfoVisibilityChanged,
                      ),
                    ),
                  ),
                  SizedBox(height: drawer ? KSpace.md : KSpace.lg),
                  Expanded(
                    child: rail
                        ? ListView.builder(
                            padding: EdgeInsets.zero,
                            key: const PageStorageKey('rail'),
                            itemCount: railItems.length,
                            itemBuilder: (context, index) {
                              final built = _buildRailItem(
                                ui,
                                railItems[index],
                                pointerRail,
                              );
                              if (!pointerRail && index > 0) {
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    top: KSpace.xs,
                                  ),
                                  child: built,
                                );
                              }
                              return built;
                            },
                          )
                        : _buildExpandedSections(ui),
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
