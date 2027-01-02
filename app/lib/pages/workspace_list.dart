import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'shared/entry_visuals.dart';
import 'workspace_list_header.dart';
import 'workspace_list_rows.dart';
import 'workspace_models.dart';
import 'workspace_text_layout.dart';
import 'workspace_totp_list.dart';

class WorkspaceEntryList extends StatefulWidget {
  const WorkspaceEntryList({
    super.key,
    required this.model,
    required this.controls,
    required this.actions,
    this.topBanner,
  });

  final WorkspaceListModel model;
  final WorkspaceListControls controls;
  final WorkspaceListActions actions;
  final Widget? topBanner;

  @override
  State<WorkspaceEntryList> createState() => _WorkspaceEntryListState();
}

class _WorkspaceEntryListState extends State<WorkspaceEntryList> {
  WorkspaceTextLayoutCache? _localTextCache;

  WorkspaceListModel get model => widget.model;
  WorkspaceListControls get controls => widget.controls;
  WorkspaceListActions get actions => widget.actions;

  @override
  void dispose() {
    _localTextCache?.clear();
    super.dispose();
  }

  String _scopeTitle(AppLocalizations l) => switch (model.scope.kind) {
    ScopeKindView.all => l.commonAll,
    ScopeKindView.favorites => l.commonFavorites,
    ScopeKindView.totp => l.commonTotp,
    ScopeKindView.passkey => l.commonPasskey,
    ScopeKindView.tag => l.commonAll,
    ScopeKindView.recycle => l.commonRecycleBin,
    ScopeKindView.group => model.page?.scopeName ?? l.commonGroup,
  };

  String _emptyMessage(AppLocalizations l, String query) {
    if (model.error != null) {
      return l.listLoadError(errorText(model.error, l10n: l));
    }
    if (query.isNotEmpty) {
      if (model.scope.kind == ScopeKindView.totp) {
        return l.listSearchEmptyTotp;
      }
      if (model.scope.kind == ScopeKindView.passkey) {
        return l.listSearchEmptyPasskey;
      }
      return l.listSearchEmptyInScope(_scopeTitle(l), query);
    }
    return switch (model.scope.kind) {
      ScopeKindView.favorites => l.listEmptyFavorites,
      ScopeKindView.totp => l.listEmptyTotp,
      ScopeKindView.passkey => l.listEmptyPasskey,
      ScopeKindView.recycle => l.listEmptyRecycle,
      ScopeKindView.group => l.listEmptyGroup,
      _ => l.listEmptyEntries,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final inheritedCache = WorkspaceTextLayoutScope.maybeOf(context);
    final page = model.page;
    final inRecycle = page?.inRecycle ?? model.inRecycle;
    final compact = model.compact;
    final single = model.single;
    final chrome = KWindowChrome.directionalPaddingOf(context);
    const horizontal = KSpace.lg;

    final content = Stack(
      fit: StackFit.expand,
      children: [
        KScrollUnderBar(
          headerPadding: EdgeInsetsDirectional.fromSTEB(
            horizontal + (compact ? chrome.start : 0),
            KWindowChrome.topBarSpacing(context),
            horizontal + (single ? chrome.end : 0),
            KSpace.sm,
          ),
          header: WorkspaceListHeader(
            model: model,
            controls: controls,
            actions: actions,
            scopeTitle: _scopeTitle(l),
            inRecycle: inRecycle,
          ),
          body: _buildBody(context, page, inRecycle, chrome),
        ),
        if (compact) ..._buildBottomDock(context, l, chrome, inRecycle),
      ],
    );
    if (inheritedCache != null) return content;
    return WorkspaceTextLayoutScope(
      cache: _localTextCache ??= WorkspaceTextLayoutCache(),
      child: content,
    );
  }

  Widget _buildBody(
    BuildContext context,
    BrowsePageView? page,
    bool inRecycle,
    EdgeInsetsDirectional chrome,
  ) {
    final query = controls.searchController.text.trim();
    final empty = page == null || (page.groups.isEmpty && page.entries.isEmpty);
    final banner = widget.topBanner;
    final showBanner =
        banner != null &&
        model.scope.kind == ScopeKindView.all &&
        query.isEmpty;
    const horizontal = KSpace.lg;
    final startInset = horizontal + (model.compact ? chrome.start : 0);
    final endInset = horizontal + (model.single ? chrome.end : 0);
    final horizontalPad = EdgeInsetsDirectional.fromSTEB(
      startInset,
      0,
      endInset,
      0,
    );
    final Widget content;
    if (empty) {
      content = Padding(
        padding: horizontalPad,
        child: _buildEmptyState(context, query),
      );
    } else if (model.scope.kind == ScopeKindView.totp) {
      content = WorkspaceTotpList(
        model: model,
        controls: controls,
        actions: actions,
        entries: page.entries,
        query: query,
        padding: EdgeInsetsDirectional.fromSTEB(
          startInset,
          0,
          endInset,
          (model.compact ? KSpace.fabClearance : KSpace.sm) + chrome.bottom,
        ),
      );
    } else {
      content = _buildListView(
        context,
        page,
        query,
        inRecycle,
        chrome,
        startInset,
        endInset,
      );
    }
    if (banner == null) return content;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Visibility(
          visible: showBanner,
          maintainState: true,
          child: Padding(padding: horizontalPad, child: banner),
        ),
        Expanded(child: content),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context, String query) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final isTotp = model.scope.kind == ScopeKindView.totp;
    final isPasskey = model.scope.kind == ScopeKindView.passkey;
    if (model.error != null) {
      return KEmptyState(
        title: _emptyMessage(l, query),
        iconFill: ui.colors.errorContainer,
        icon: GlyphIcon(
          Glyph.error,
          color: ui.colors.error,
          size: KIconSize.lg,
        ),
        action: KButton(
          l.commonRetry,
          key: const Key('workspace-error-retry'),
          kind: KButtonKind.tonal,
          onPressed: actions.onRetry,
        ),
      );
    }
    if (query.isNotEmpty) {
      return KEmptyState(
        title: _emptyMessage(l, query),
        action: KButton(
          l.listClearSearch,
          key: const Key('workspace-empty-clear-search'),
          kind: KButtonKind.tonal,
          onPressed: actions.onClearQuery,
        ),
      );
    }
    if (isTotp) {
      final canAdd = model.canWrite && actions.onBeginNewTotp != null;
      return KEmptyState(
        title: l.listEmptyTotp,
        subtitle: model.canWrite ? null : l.listEmptyTotpReadOnlyHint,
        iconFill: ui.colors.tealC,
        icon: IdentityGlyphIcon(
          IdentityGlyph.timer,
          color: ui.colors.onTealC,
          size: KIconSize.lg,
        ),
        action: canAdd
            ? KButton(
                l.listAddTotp,
                key: const Key('workspace-totp-empty-add'),
                glyph: Glyph.plus,
                kind: KButtonKind.primary,
                onPressed: actions.onBeginNewTotp,
              )
            : null,
      );
    }
    if (isPasskey) {
      return KEmptyState(
        title: l.listEmptyPasskey,
        iconFill: ui.colors.orangeC,
        icon: GlyphIcon(
          Glyph.fingerprint,
          color: ui.colors.onOrangeC,
          size: KIconSize.lg,
        ),
      );
    }
    if (model.canWrite &&
        (model.scope.kind == ScopeKindView.all ||
            model.scope.kind == ScopeKindView.group)) {
      return KEmptyState(
        title: _emptyMessage(l, query),
        action: KButton(
          l.listNewEntry,
          key: const Key('workspace-empty-new-entry'),
          glyph: Glyph.plus,
          kind: KButtonKind.primary,
          onPressed: actions.onBeginNewEntry,
        ),
      );
    }
    return WorkspaceMessage(_emptyMessage(l, query));
  }

  Widget _buildListView(
    BuildContext context,
    BrowsePageView page,
    String query,
    bool inRecycle,
    EdgeInsetsDirectional chrome,
    double startInset,
    double endInset,
  ) {
    final ui = KUi.of(context);
    final showSections = page.showSections;
    return ListView.separated(
      key: PageStorageKey(model.scope),
      controller: controls.scrollController,
      padding: EdgeInsetsDirectional.fromSTEB(
        startInset,
        0,
        endInset,
        (model.compact ? KSpace.fabClearance : KSpace.sm) + chrome.bottom,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: page.groups.length + page.entries.length,
      separatorBuilder: (_, index) =>
          _buildSeparator(ui, page, index, showSections),
      itemBuilder: (_, listIndex) {
        if (listIndex < page.groups.length) {
          final group = page.groups[listIndex];
          return WorkspaceListGroupRow(
            group: group,
            scope: model.scope,
            compact: model.compact,
            canWrite: model.canWrite,
            inRecycle: inRecycle,
            refreshToken: model.refreshToken,
            onOpenStructure: actions.onOpenStructure,
            onOpenPolicy: actions.onOpenGroupPolicy,
            onTap: () => actions.onNavigateScope(
              BrowseScopeView(kind: ScopeKindView.group, value: group.id),
              drill: true,
            ),
          );
        }
        final offset = listIndex - page.groups.length;
        final entry = page.entries[offset];
        final l = context.l10n;
        final section = showSections
            ? browseEntrySection(entry, model.order, l10n: l)
            : null;
        final showHeading =
            section != null &&
            (offset == 0 ||
                browseEntrySection(
                      page.entries[offset - 1],
                      model.order,
                      l10n: l,
                    ) !=
                    section);
        return WorkspaceListEntryRow(
          entry: entry,
          scope: model.scope,
          query: query,
          compact: model.compact,
          canWrite: model.canWrite,
          selected: !model.compact && model.selectedEntryId == entry.id,
          section: showHeading ? section : null,
          session: model.session ?? '',
          refreshToken: model.refreshToken,
          savedEntryKey: controls.savedEntryKey,
          savedEntryId: model.savedEntryId,
          onTap: () => actions.onSelectEntry(entry),
          onOpenStructure: actions.onOpenStructure,
        );
      },
    );
  }

  Widget _buildSeparator(
    KUi ui,
    BrowsePageView page,
    int index,
    bool showSections,
  ) {
    final offset = index - page.groups.length;
    final before = offset < 0 ? null : page.entries[offset];
    final after = offset + 1 < 0 ? null : page.entries[offset + 1];
    if (showSections &&
        after != null &&
        (before == null ||
            browseEntrySection(before, model.order) !=
                browseEntrySection(after, model.order))) {
      return const SizedBox(height: KSpace.sm);
    }
    final selected = model.selectedEntryId;
    if (selected != null && (before?.id == selected || after?.id == selected)) {
      return const SizedBox(height: KStroke.border);
    }
    return Divider(
      height: KStroke.border,
      thickness: KStroke.border,
      indent: KSpace.sm + KIconSize.listBadge + KSpace.rowGap,
      endIndent: KSpace.sm,
      color: ui.colors.outline,
    );
  }

  ({Key key, String label, VoidCallback onPressed})? _resolveBottomFabAction(
    AppLocalizations l,
    bool inRecycle,
  ) {
    if (!model.canWrite ||
        inRecycle ||
        model.scope.kind == ScopeKindView.passkey) {
      return null;
    }
    if (model.scope.kind == ScopeKindView.totp) {
      if (actions.onBeginNewTotp case final onAddTotp?) {
        return (
          key: const Key('workspace-add-totp'),
          label: l.listAddTotp,
          onPressed: onAddTotp,
        );
      }
      return null;
    }
    return (
      key: const Key('workspace-new-entry'),
      label: l.listNewEntry,
      onPressed: actions.onBeginNewEntry,
    );
  }

  List<Widget> _buildBottomDock(
    BuildContext context,
    AppLocalizations l,
    EdgeInsetsDirectional chrome,
    bool inRecycle,
  ) {
    final keyboardOpen =
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        KAmbientCanvas.viewInsetsBottomOf(context) > 0;
    if (keyboardOpen || inRecycle) return const [];
    final ui = KUi.of(context);
    final c = ui.colors;
    final fabAction = _resolveBottomFabAction(l, inRecycle);
    final dock = KFloatingNavDock(
      key: const Key('workspace-bottom-nav'),
      items: [
        KFloatingNavItem(
          key: const Key('workspace-bottom-nav-all'),
          label: l.commonAll,
          icon: IdentityGlyphIcon(
            IdentityGlyph.vault,
            size: KIconSize.md,
            color: c.onSurfaceVariant,
          ),
          selectedIcon: IdentityGlyphIcon(
            IdentityGlyph.vault,
            size: KIconSize.md,
            color: c.onPrimaryContainer,
          ),
          selected: model.scope.kind == ScopeKindView.all,
          onPressed: () => actions.onNavigateScope(
            const BrowseScopeView(kind: ScopeKindView.all),
          ),
        ),
        KFloatingNavItem(
          key: const Key('workspace-bottom-nav-favorites'),
          label: l.commonFavorites,
          icon: IdentityGlyphIcon(
            IdentityGlyph.star,
            size: KIconSize.md,
            color: c.onSurfaceVariant,
          ),
          selectedIcon: IdentityGlyphIcon(
            IdentityGlyph.star,
            size: KIconSize.md,
            color: c.onPrimaryContainer,
          ),
          selected: model.scope.kind == ScopeKindView.favorites,
          onPressed: () => actions.onNavigateScope(
            const BrowseScopeView(kind: ScopeKindView.favorites),
          ),
        ),
        KFloatingNavItem(
          key: const Key('workspace-bottom-nav-totp'),
          label: l.navTotpShort,
          semanticsLabel: l.commonTotp,
          icon: IdentityGlyphIcon(
            IdentityGlyph.timer,
            size: KIconSize.md,
            color: c.onSurfaceVariant,
          ),
          selectedIcon: IdentityGlyphIcon(
            IdentityGlyph.timer,
            size: KIconSize.md,
            color: c.onPrimaryContainer,
          ),
          selected: model.scope.kind == ScopeKindView.totp,
          onPressed: () => actions.onNavigateScope(
            const BrowseScopeView(kind: ScopeKindView.totp),
          ),
        ),
      ],
    );
    final scrimColor = ui.dark ? c.canvasBase : c.surface;
    return [
      PositionedDirectional(
        start: 0,
        end: 0,
        bottom: 0,
        height: KSpace.fabClearance + KSpace.xl + chrome.bottom,
        child: IgnorePointer(
          child: DecoratedBox(
            key: const Key('workspace-bottom-dock-scrim'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  scrimColor.withValues(alpha: 0),
                  scrimColor,
                  scrimColor,
                ],
              ),
            ),
          ),
        ),
      ),
      PositionedDirectional(
        start: KSpace.fabEdgeMargin + chrome.start,
        end: KSpace.fabEdgeMargin + chrome.end,
        bottom: KSpace.fabEdgeMargin + chrome.bottom,
        child: fabAction != null
            ? Row(
                spacing: KSpace.md,
                children: [
                  Expanded(child: dock),
                  KFloatingFab(
                    key: fabAction.key,
                    focusNode: controls.newEntryFocus,
                    glyph: Glyph.plus,
                    label: fabAction.label,
                    onPressed: fabAction.onPressed,
                  ),
                ],
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: KLayout.entryList,
                  ),
                  child: dock,
                ),
              ),
      ),
    ];
  }
}
