import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_structure.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'workspace_list_rows.dart';
import 'workspace_models.dart';
import 'workspace_navigation_rows.dart';
import 'workspace_structure_menus.dart';

class WorkspaceListHeader extends StatelessWidget {
  const WorkspaceListHeader({
    super.key,
    required this.model,
    required this.controls,
    required this.actions,
    required this.scopeTitle,
    required this.inRecycle,
  });

  final WorkspaceListModel model;
  final WorkspaceListControls controls;
  final WorkspaceListActions actions;
  final String scopeTitle;
  final bool inRecycle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeadingRow(context),
        if (!inRecycle) ...[
          const SizedBox(height: KSpace.lg),
          _buildSearchSortRow(context),
          if (model.scope.kind == ScopeKindView.tag &&
              model.scope.value != null) ...[
            const SizedBox(height: KSpace.sm),
            _buildActiveTagChip(context),
          ],
        ],
      ],
    );
  }

  Widget _buildHeadingRow(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final page = model.page;
    final scope = model.scope;
    final compact = model.compact;
    final empty = page == null || (page.groups.isEmpty && page.entries.isEmpty);
    final drilled = compact && model.canAscend;
    final trailingActions = <Widget>[
      if (drilled)
        KIconAction(
          key: const Key('workspace-drawer'),
          style: KIconActionStyle.liquidToolbar,
          focusNode: controls.drawerFocus,
          glyph: Glyph.menu,
          label: l.listOpenMenu,
          onPressed: actions.onOpenDrawer,
        ),
      ..._buildHistoryActions(l, compact),
      ?_buildStructureAction(scope, page),
      ?_buildPrimaryAction(l, empty, compact, scope),
    ];
    if (drilled) {
      final trailingReserve =
          trailingActions.length * ui.actionExtent +
          math.max(0, trailingActions.length - 1) * KSpace.sm;
      final sideReserve =
          math.max(ui.actionExtent, trailingReserve) + KSpace.sm;
      return ConstrainedBox(
        key: const Key('workspace-list-heading'),
        constraints: BoxConstraints(
          minWidth: double.infinity,
          minHeight: ui.actionExtent,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: sideReserve),
              child: _buildTitleText(l, ui, centered: true),
            ),
            PositionedDirectional(
              start: 0,
              child: KPageHeader.opticalLeading(child: _buildLeadingAction(l)),
            ),
            if (trailingActions.isNotEmpty)
              PositionedDirectional(
                end: 0,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: KSpace.sm,
                  children: trailingActions,
                ),
              ),
          ],
        ),
      );
    }
    return ConstrainedBox(
      key: const Key('workspace-list-heading'),
      constraints: BoxConstraints(minHeight: ui.actionExtent),
      child: Row(
        spacing: KSpace.sm,
        children: [
          _buildLeadingAction(l),
          Expanded(child: _buildTitleText(l, ui)),
          ...trailingActions,
        ],
      ),
    );
  }

  Widget _buildLeadingAction(AppLocalizations l) {
    final compact = model.compact;
    if (compact && model.canAscend) {
      return KIconAction(
        key: const Key('workspace-back'),
        style: KIconActionStyle.standard,
        glyph: Glyph.back,
        label: l.commonBack,
        onPressed: actions.onBack,
      );
    }
    return KIconAction(
      key: const Key('workspace-drawer'),
      style: compact
          ? KIconActionStyle.liquidToolbar
          : KIconActionStyle.standard,
      focusNode: controls.drawerFocus,
      glyph: compact ? Glyph.menu : Glyph.sidebar,
      label: compact
          ? l.listOpenMenu
          : model.rail
          ? l.listExpandSidebar
          : l.listCollapseSidebar,
      onPressed: compact ? actions.onOpenDrawer : actions.onToggleRail,
    );
  }

  Widget _buildOfflinePill(AppLocalizations l, KUi ui) {
    final c = ui.colors;
    return KMenuAnchor(
      outerWidth: KPopover.infoWidth,
      menuChildren: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.sm,
            vertical: KSpace.xs,
          ),
          child: Text(
            l.listOfflineCacheDetail,
            style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
          ),
        ),
        KMenuRow(
          key: const Key('offline-pill-retry'),
          label: l.listOfflineRetryConnection,
          leading: const GlyphIcon(Glyph.refresh),
          onPressed: actions.onReloadLatest ?? actions.onRetry,
        ),
      ],
      builder: (_, menu) => Semantics(
        button: true,
        label: l.listOfflinePillA11y,
        child: ExcludeSemantics(
          child: GestureDetector(
            key: const Key('offline-pill'),
            behavior: HitTestBehavior.opaque,
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
            child: KStatusChip(
              label: l.commonOffline,
              tone: KStatusTone.warning,
              glyph: Glyph.wifiOff,
              pill: true,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitleText(AppLocalizations l, KUi ui, {bool centered = false}) {
    final c = ui.colors;
    final recycledGroup =
        model.compact && inRecycle && model.scope.kind == ScopeKindView.group;
    return Row(
      mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment: centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: KSpace.related,
      children: [
        if (recycledGroup)
          Text(
            l.listRecycleBreadcrumb,
            semanticsLabel: l.commonRecycleBin,
            style: ui
                .style(ui.type.caption, color: c.onSurfaceVariant)
                .copyWith(fontWeight: KTypeTokens.medium),
          ),
        Flexible(
          child: Text(
            scopeTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: recycledGroup
                ? ui.style(KTypeTokens.dialogTitle)
                : ui
                      .style(ui.type.title)
                      .copyWith(fontWeight: KTypeTokens.semibold),
          ),
        ),
        if (model.offlineCache) _buildOfflinePill(l, ui),
      ],
    );
  }

  List<Widget> _buildHistoryActions(AppLocalizations l, bool compact) {
    final undo = model.undoState;
    if (!model.canWrite || undo == null) return const [];
    final style = compact
        ? KIconActionStyle.liquidToolbar
        : KIconActionStyle.standard;
    return [
      if (undo.canUndo)
        KIconAction(
          key: const Key('workspace-structure-undo'),
          style: style,
          glyph: Glyph.undo,
          label: l.commonUndo,
          onPressed: () => actions.onSubmitUndo(
            undo.reference,
            StructureUndoDirectionView.undo,
          ),
        ),
      if (undo.canRedo)
        KIconAction(
          key: const Key('workspace-structure-redo'),
          style: style,
          glyph: Glyph.redo,
          label: l.commonRedo,
          onPressed: () => actions.onSubmitUndo(
            undo.reference,
            StructureUndoDirectionView.redo,
          ),
        ),
    ];
  }

  Widget? _buildStructureAction(BrowseScopeView scope, BrowsePageView? page) {
    if (model.canWrite && scope.kind == ScopeKindView.group && page != null) {
      return GroupStructureMenu(
        key: ValueKey((scope, model.refreshToken)),
        group: scope.value!,
        name: scopeTitle,
        recycled: inRecycle,
        removeMenu: page.removeMenu,
        onOpen: actions.onOpenStructure,
      );
    }
    return null;
  }

  Widget? _buildPrimaryAction(
    AppLocalizations l,
    bool empty,
    bool compact,
    BrowseScopeView scope,
  ) {
    if (scope.kind == ScopeKindView.totp) {
      if (!model.canWrite || actions.onBeginNewTotp == null) {
        return null;
      }
      if (!compact) {
        return KTooltip(
          message: l.listAddTotp,
          child: KButton(
            l.commonAdd,
            key: const Key('workspace-add-totp'),
            focusNode: controls.newEntryFocus,
            glyph: Glyph.plus,
            kind: KButtonKind.tonal,
            invertOnHover: true,
            layout: KButtonLayout.compact,
            onPressed: actions.onBeginNewTotp,
          ),
        );
      }
      return KIconAction(
        key: const Key('workspace-add-totp'),
        style: KIconActionStyle.liquidToolbar,
        focusNode: controls.newEntryFocus,
        glyph: Glyph.plus,
        label: l.listAddTotp,
        onPressed: actions.onBeginNewTotp,
      );
    }
    if (scope.kind == ScopeKindView.passkey) {
      return null;
    }
    if (model.canWrite && !inRecycle && !compact) {
      return KTooltip(
        message: l.listNewEntry,
        child: KButton(
          l.commonNew,
          key: const Key('workspace-new-entry'),
          focusNode: controls.newEntryFocus,
          glyph: Glyph.plus,
          kind: KButtonKind.tonal,
          invertOnHover: true,
          layout: KButtonLayout.compact,
          onPressed: actions.onBeginNewEntry,
        ),
      );
    }
    if (model.canWrite && !empty && scope.kind == ScopeKindView.recycle) {
      return KButton(
        l.structureActionEmpty,
        key: const Key('workspace-empty-recycle'),
        kind: KButtonKind.danger,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: () => actions.onOpenStructure(
          const StructureRequest(
            StructureIntentView(kind: StructureIntentKindView.emptyRecycle),
          ),
        ),
      );
    }
    return null;
  }

  Widget _buildSortMenu(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    return KOptionMenu<BrowseOrderView>(
      alignEnd: true,
      outerWidth: KPopover.sortWidth,
      sheetTitle: l.listSortByTitle,
      value: model.order,
      options: {
        for (final order in BrowseOrderView.values)
          order: browseOrderLabel(order, l10n: l),
      },
      onChanged: actions.onSortChanged,
      leadingCheck: true,
      selectedStatus: Semantics(
        label: model.descending ? l.listSortDescending : l.listSortAscending,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(KRadius.pill),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KControlShared.chipPadH,
              vertical: KControlShared.chipPadV,
            ),
            child: Text(
              model.descending
                  ? l.listSortDescendingBadge
                  : l.listSortAscendingBadge,
              style: ui.style(ui.type.caption, color: c.onPrimaryContainer),
            ),
          ),
        ),
      ),
      builder: (_, menu, focus) {
        final button = KIconAction(
          key: const Key('workspace-sort'),
          focusNode: focus,
          style: KIconActionStyle.liquidToolbar,
          glyph: Glyph.sort,
          label: l.listSortA11y(
            browseOrderLabel(model.order, l10n: l),
            model.descending ? l.listSortDescending : l.listSortAscending,
          ),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        );
        return SizedBox.square(dimension: ui.fieldExtent, child: button);
      },
    );
  }

  Widget _buildActiveTagChip(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final tag = model.scope.value!;
    final count = model.page?.total ?? 0;
    return DecoratedBox(
      key: const Key('workspace-active-tag-strip'),
      decoration: kCornerDecoration(
        color: c.tealC,
        borderRadius: BorderRadius.circular(KRadius.control),
        side: BorderSide(color: c.outline, width: KStroke.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.sm,
          vertical: KSpace.xs,
        ),
        child: Row(
          spacing: KSpace.xs,
          children: [
            IdentityGlyphIcon(
              IdentityGlyph.tag,
              size: KIconSize.sm,
              color: c.onTealC,
            ),
            Text(
              l.commonTags,
              style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
            ),
            Flexible(
              child: Text(
                tag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui
                    .style(ui.type.caption, color: c.onTealC)
                    .copyWith(fontWeight: KTypeTokens.medium),
              ),
            ),
            const Spacer(),
            Text(
              l.listTagResultCount(count.toInt()),
              style: ui
                  .style(ui.type.caption, color: c.onSurfaceVariant)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Semantics(
              button: true,
              label: l.listClearTagFilterA11y(tag),
              child: ExcludeSemantics(
                child: GestureDetector(
                  key: const Key('workspace-active-tag-clear'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => actions.onNavigateScope(
                    const BrowseScopeView(kind: ScopeKindView.all),
                  ),
                  child: SizedBox.square(
                    dimension: KControlShared.toastBadge,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.surface,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: GlyphIcon(
                          Glyph.close,
                          size: KIconSize.sm,
                          color: c.onTealC,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchSortRow(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final searchLabel = switch (model.scope.kind) {
      ScopeKindView.totp => l.listSearchTotpHint,
      ScopeKindView.passkey => l.listSearchPasskeyHint,
      _ => l.listSearchEntriesHint,
    };
    return Row(
      children: [
        Expanded(
          child: KInputSurface(
            key: const Key('workspace-search'),
            pill: true,
            controller: controls.searchController,
            focusNode: controls.searchFocus,
            leading: GlyphIcon(
              Glyph.search,
              size: ui.metrics.buttonIcon,
              color: c.onSurfaceVariant,
            ),
            hint: searchLabel,
            semanticLabel: searchLabel,
            onChanged: actions.onQueryChanged,
            onSubmitted: (_) => controls.searchFocus.unfocus(),
            trailing: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controls.searchController,
              builder: (context, value, _) => value.text.isEmpty
                  ? SizedBox(width: ui.metrics.fieldPadH - KSpace.xs)
                  : KIconAction(
                      key: const Key('workspace-search-clear'),
                      label: l.listClearSearch,
                      glyph: Glyph.close,
                      onPressed: actions.onClearQuery,
                    ),
            ),
          ),
        ),
        const SizedBox(width: KSpace.sm),
        WorkspaceTagFilterButton(
          tags: model.tags,
          scope: model.scope,
          compact: model.compact,
          onOpenTagSheet: actions.onOpenTagSheet,
          onNavigateScope: (scope) => actions.onNavigateScope(scope),
        ),
        const SizedBox(width: KSpace.sm),
        _buildSortMenu(context),
      ],
    );
  }
}
