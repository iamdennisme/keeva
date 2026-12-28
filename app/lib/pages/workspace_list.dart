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
  });

  final WorkspaceListModel model;
  final WorkspaceListControls controls;
  final WorkspaceListActions actions;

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
    final hasFooter = page != null && model.error == null && !compact;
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
          body: _buildBody(context, page, inRecycle, chrome, hasFooter),
        ),
        if (compact &&
            model.canWrite &&
            !inRecycle &&
            model.scope.kind != ScopeKindView.totp &&
            model.scope.kind != ScopeKindView.passkey)
          _buildNewEntryFab(l, chrome),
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
    bool hasFooter,
  ) {
    final query = controls.searchController.text.trim();
    final empty = page == null || (page.groups.isEmpty && page.entries.isEmpty);
    const horizontal = KSpace.lg;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        horizontal + (model.compact ? chrome.start : 0),
        0,
        horizontal + (model.single ? chrome.end : 0),
        hasFooter ? KSpace.md + chrome.bottom : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: empty
                ? _buildEmptyState(context, query)
                : model.scope.kind == ScopeKindView.totp
                ? WorkspaceTotpList(
                    model: model,
                    controls: controls,
                    actions: actions,
                    entries: page.entries,
                    query: query,
                    padding: EdgeInsets.only(
                      bottom: hasFooter ? KSpace.sm : KSpace.sm + chrome.bottom,
                    ),
                  )
                : _buildListView(
                    context,
                    page,
                    query,
                    inRecycle,
                    chrome,
                    hasFooter,
                  ),
          ),
          if (hasFooter && page != null) _buildFooter(context, page),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, String query) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final isTotp = model.scope.kind == ScopeKindView.totp;
    final isPasskey = model.scope.kind == ScopeKindView.passkey;
    if (model.error != null) {
      return WorkspaceMessage(_emptyMessage(l, query), retry: actions.onRetry);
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
        iconFill: ui.colors.tealC,
        icon: GlyphIcon(
          Glyph.fingerprint,
          color: ui.colors.onTealC,
          size: KIconSize.lg,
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
    bool hasFooter,
  ) {
    final ui = KUi.of(context);
    final showSections = page.showSections;
    return ListView.separated(
      key: PageStorageKey(model.scope),
      controller: controls.scrollController,
      padding: EdgeInsets.only(
        bottom: hasFooter
            ? KSpace.sm
            : (model.compact && model.canWrite && !inRecycle
                      ? KSpace.fabClearance
                      : KSpace.sm) +
                  chrome.bottom,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: page.groups.length + page.entries.length,
      separatorBuilder: (_, index) =>
          _buildSeparator(ui, page, index, showSections),
      itemBuilder: (_, index) {
        if (index < page.groups.length) {
          final group = page.groups[index];
          return WorkspaceListGroupRow(
            group: group,
            scope: model.scope,
            compact: model.compact,
            canWrite: model.canWrite,
            inRecycle: inRecycle,
            refreshToken: model.refreshToken,
            onOpenStructure: actions.onOpenStructure,
            onTap: () => actions.onNavigateScope(
              BrowseScopeView(kind: ScopeKindView.group, value: group.id),
              drill: true,
            ),
          );
        }
        final offset = index - page.groups.length;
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

  Widget _buildFooter(BuildContext context, BrowsePageView page) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final total = page.total.toInt();
    final groups = page.groups.length;
    final semanticCount = [
      if (groups > 0) l.structureCountGroups(groups),
      l.structureCountEntries(total),
    ].join(' · ');
    final countStyle = ui
        .style(ui.type.caption, color: ui.colors.onSurfaceVariant)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Column(
      key: const Key('workspace-list-footer'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(
          height: KStroke.border,
          thickness: KStroke.border,
          color: ui.colors.outline,
        ),
        Padding(
          padding: const EdgeInsets.only(top: KSpace.sm),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
                  child: Semantics(
                    container: true,
                    label: semanticCount,
                    excludeSemantics: true,
                    child: groups == 0
                        ? Text('$total', style: countStyle)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: KSpace.xs,
                            children: [
                              IdentityGlyphIcon(
                                IdentityGlyph.folder,
                                size: KIconSize.sm,
                                color: ui.colors.onSurfaceVariant,
                              ),
                              Text('$groups', style: countStyle),
                              Text('·', style: countStyle),
                              Text('$total', style: countStyle),
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNewEntryFab(AppLocalizations l, EdgeInsetsDirectional chrome) =>
      PositionedDirectional(
        end: KSpace.fabEdgeMargin + chrome.end,
        bottom: KSpace.fabEdgeMargin + chrome.bottom,
        child: Semantics(
          button: true,
          label: l.listNewEntry,
          child: KButton(
            l.commonNew,
            key: const Key('workspace-new-entry'),
            focusNode: controls.newEntryFocus,
            glyph: Glyph.plus,
            kind: KButtonKind.primary,
            capsule: true,
            layout: KButtonLayout.fab,
            onPressed: actions.onBeginNewEntry,
          ),
        ),
      );
}
