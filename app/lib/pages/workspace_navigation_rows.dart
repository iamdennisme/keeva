import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'workspace_navigation_items.dart' show kSidebarIndentCap;

class NavigationRow extends StatelessWidget {
  const NavigationRow({
    super.key,
    required this.label,
    required this.icon,
    required this.fill,
    required this.ink,
    required this.rail,
    required this.drawer,
    required this.onTap,
    this.depth = 0,
    this.group = false,
    this.count,
    this.selected = false,
    this.iconSolid,
    this.focusNode,
    this.showDisclosureSlot = false,
    this.hasChildren = false,
    this.isExpanded = false,
    this.onToggleExpand,
    this.toggleKey,
    this.tooltipMessage,
  });

  final String label;
  final Widget icon;
  final Color fill, ink;
  final Color? iconSolid;
  final bool rail, drawer, selected, group;
  final int depth;
  final int? count;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  /// Desktop tree rows reserve a slot for the expand/collapse chevron.
  final bool showDisclosureSlot;
  final bool hasChildren, isExpanded;
  final VoidCallback? onToggleExpand;
  final Key? toggleKey;

  final String? tooltipMessage;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final inGroup = KSheetGroup.contains(context);
    final railTile = rail && !group;
    final radius = inGroup
        ? 0.0
        : railTile
        ? KRadius.liquidRow
        : ui.liquid
        ? KRadius.row
        : KRadius.control;
    final selectedInk = iconSolid ?? ink;
    final mark = NavigationIcon(
      fill: selected ? c.surface : fill,
      ink: selected ? selectedInk : ink,
      border: selected
          ? selectedInk.withValues(alpha: KStateOpacity.selectionRim)
          : null,
      child: icon,
    );
    Widget row = KListAction(
      minHeight: rail
          ? null
          : drawer
          ? KControlShared.compactSingleRow
          : group
          ? KControlMetrics.pointer.target
          : KControlMetrics.pointer.field,
      label: count == null
          ? label
          : context.l10n.navItemEntryCountA11y(label, count!),
      selected: selected,
      liquidSelection: true,
      cornerRadius: radius,
      onPressed: onTap,
      focusNode: focusNode,
      child: rail
          ? Center(child: mark)
          : _buildLabelContent(context.l10n, ui, mark),
    );
    if (railTile && !selected) {
      row = DecoratedBox(
        decoration: BoxDecoration(
          color: ui.liquid
              ? (ui.dark ? c.highlight : c.surface).withValues(
                  alpha: ui.dark
                      ? KStateOpacity.navTileFillDark
                      : KStateOpacity.navTileFillLight,
                )
              : c.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: ui.liquid ? ui.workspaceRim : c.outline,
            width: KStroke.border,
          ),
        ),
        child: row,
      );
    }
    return rail || tooltipMessage != null
        ? KTooltip(
            message: tooltipMessage ?? label,
            excludeFromSemantics: true,
            child: row,
          )
        : row;
  }

  Widget _buildLabelContent(AppLocalizations l, KUi ui, Widget mark) {
    final c = ui.colors;
    final capped = depth.clamp(0, kSidebarIndentCap);
    final start = showDisclosureSlot
        ? KSpace.xs + capped * KSpace.sm
        : KSpace.sm + capped * KSpace.md;
    final content = Padding(
      padding: EdgeInsetsDirectional.only(start: start, end: KSpace.sm),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          if (showDisclosureSlot) ...[
            _buildDisclosure(l, ui),
            const SizedBox(width: KSpace.xs),
          ],
          mark,
          SizedBox(width: showDisclosureSlot ? KSpace.sm : KSpace.md),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui
                  .style(
                    ui.type.navigation,
                    color: selected ? c.onPrimaryContainer : c.onSurface,
                  )
                  .copyWith(fontWeight: selected ? KTypeTokens.medium : null),
            ),
          ),
          if (drawer && group && hasChildren) ...[
            const SizedBox(width: KSpace.sm),
            GlyphIcon(
              Glyph.chevronRight,
              size: KIconSize.sm,
              color: selected ? c.onPrimaryContainer : c.onSurfaceVariant,
            ),
          ],
          if (count case final value?) ...[
            const SizedBox(width: KSpace.sm),
            Text(
              '$value',
              style: ui
                  .style(
                    ui.type.caption,
                    color: selected ? c.onPrimaryContainer : c.onSurfaceVariant,
                  )
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ],
      ),
    );
    if (!showDisclosureSlot || depth <= kSidebarIndentCap) return content;
    return Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        content,
        PositionedDirectional(
          start: kSidebarIndentCap * KSpace.sm,
          top: 0,
          bottom: 0,
          child: Container(
            key: const Key('group-depth-guide'),
            width: KStroke.border,
            color: c.outline,
          ),
        ),
      ],
    );
  }

  static const double _slotWidth = KIconSize.md;

  Widget _buildDisclosure(AppLocalizations l, KUi ui) {
    if (!hasChildren) return const SizedBox(width: _slotWidth);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Semantics(
        button: true,
        label: isExpanded
            ? l.navCollapseItemA11y(label)
            : l.navExpandItemA11y(label),
        onTap: onToggleExpand,
        excludeSemantics: true,
        child: GestureDetector(
          key: toggleKey,
          behavior: HitTestBehavior.opaque,
          onTap: onToggleExpand,
          child: SizedBox(
            width: _slotWidth,
            height: _slotWidth,
            child: Center(
              child: RotatedBox(
                quarterTurns: isExpanded ? 0 : 3,
                child: GlyphIcon(
                  Glyph.chevron,
                  size: KIconSize.sm,
                  color: ui.colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NavigationIcon extends StatelessWidget {
  const NavigationIcon({
    super.key,
    required this.fill,
    required this.ink,
    this.border,
    required this.child,
  });

  final Color fill, ink;
  final Color? border;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: KIconSize.navSlot,
    height: KIconSize.navSlot,
    alignment: Alignment.center,
    decoration: kCornerDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(KRadius.tag),
      side: border == null ? BorderSide.none : BorderSide(color: border!),
    ),
    child: IconTheme.merge(
      data: IconThemeData(size: KIconSize.md, color: ink),
      child: child,
    ),
  );
}

Map<BrowseScopeView, String> tagFilterOptions(
  List<String> tags,
  BrowseScopeView scope, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return {
    if (scope.kind == ScopeKindView.tag)
      const BrowseScopeView(kind: ScopeKindView.all): l.navClearTagFilter,
    for (final tag in tags)
      BrowseScopeView(kind: ScopeKindView.tag, value: tag): tag,
  };
}

Key? tagOptionKey(BrowseScopeView option) => option.kind == ScopeKindView.tag
    ? Key('workspace-tag-${option.value}')
    : null;

Widget tagOptionIcon(KUi ui, BrowseScopeView option) {
  final tag = option.kind == ScopeKindView.tag;
  return NavigationIcon(
    fill: tag ? ui.colors.tealC : ui.colors.blueC,
    ink: tag ? ui.colors.onTealC : ui.colors.onBlueC,
    child: IdentityGlyphIcon(tag ? IdentityGlyph.tag : IdentityGlyph.vault),
  );
}

class WorkspaceTagFilterButton extends StatefulWidget {
  const WorkspaceTagFilterButton({
    super.key,
    required this.tags,
    required this.scope,
    required this.compact,
    required this.onOpenTagSheet,
    required this.onNavigateScope,
  });

  final List<String> tags;
  final BrowseScopeView scope;
  final bool compact;
  final VoidCallback? onOpenTagSheet;
  final ValueChanged<BrowseScopeView> onNavigateScope;

  @override
  State<WorkspaceTagFilterButton> createState() =>
      _WorkspaceTagFilterButtonState();
}

class _WorkspaceTagFilterButtonState extends State<WorkspaceTagFilterButton> {
  final _triggerFocus = FocusNode(debugLabel: 'workspace-tags');
  final _menu = MenuController();

  @override
  void dispose() {
    _triggerFocus.dispose();
    super.dispose();
  }

  void _pick(BrowseScopeView scope) {
    _menu.close();
    widget.onNavigateScope(scope);
  }

  void _traverseFromEmpty({required bool forward}) {
    _menu.close();
    _triggerFocus.requestFocus();
    if (forward) {
      _triggerFocus.nextFocus();
    } else {
      _triggerFocus.previousFocus();
    }
  }

  Widget _buildTrigger(KUi ui, VoidCallback? press, [FocusNode? focus]) {
    final button = SizedBox.square(
      dimension: ui.fieldExtent,
      child: KIconAction(
        key: const Key('workspace-tags'),
        focusNode: focus,
        style: KIconActionStyle.liquidToolbar,
        identityGlyph: IdentityGlyph.tag,
        label: context.l10n.commonTags,
        selected: widget.scope.kind == ScopeKindView.tag,
        onPressed: press,
      ),
    );
    if (widget.compact || widget.tags.isNotEmpty || !_menu.isOpen) {
      return button;
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_menu.isOpen) _menu.close();
        },
        const SingleActivator(LogicalKeyboardKey.tab): () {
          if (_menu.isOpen) _traverseFromEmpty(forward: true);
        },
        const SingleActivator(LogicalKeyboardKey.tab, shift: true): () {
          if (_menu.isOpen) _traverseFromEmpty(forward: false);
        },
      },
      child: button,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    if (widget.compact) {
      return _buildTrigger(ui, widget.onOpenTagSheet, _triggerFocus);
    }
    final hasActiveTag = widget.scope.kind == ScopeKindView.tag;
    return KMenuAnchor(
      alignEnd: true,
      controller: _menu,
      childFocusNode: _triggerFocus,
      outerWidth: KPopover.tagFilterWidth,
      onOpen: () {
        if (mounted) setState(() {});
      },
      onClose: () {
        if (mounted) setState(() {});
      },
      menuChildren: [
        Padding(
          padding: const EdgeInsets.all(KSpace.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.sm,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.navTagFilterTitle,
                      style: ui
                          .style(ui.type.caption, color: c.onSurfaceVariant)
                          .copyWith(fontWeight: KTypeTokens.medium),
                    ),
                  ),
                  if (hasActiveTag)
                    KButton(
                      context.l10n.commonClear,
                      key: const Key('workspace-tag-clear'),
                      kind: KButtonKind.quiet,
                      layout: KButtonLayout.compact,
                      textRole: ui.type.caption,
                      onPressed: () =>
                          _pick(const BrowseScopeView(kind: ScopeKindView.all)),
                    ),
                ],
              ),
              if (widget.tags.isEmpty)
                KMenuRow(label: context.l10n.navNoTags)
              else
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight:
                        MediaQuery.sizeOf(context).height *
                        KLayout.tagMenuViewportFraction,
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    child: Wrap(
                      spacing: KSpace.xs,
                      runSpacing: KSpace.xs,
                      children: [
                        for (final tag in widget.tags)
                          _TagCloudChip(
                            key: Key('workspace-tag-$tag'),
                            label: tag,
                            selected:
                                widget.scope.kind == ScopeKindView.tag &&
                                widget.scope.value == tag,
                            onPressed: () => _pick(
                              BrowseScopeView(
                                kind: ScopeKindView.tag,
                                value: tag,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      builder: (_, menu) => _buildTrigger(
        ui,
        () => menu.isOpen ? menu.close() : menu.open(),
        _triggerFocus,
      ),
    );
  }
}

class _TagCloudChip extends StatelessWidget {
  const _TagCloudChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected ? c.tealC : c.container,
              borderRadius: BorderRadius.circular(KRadius.pill),
              border: Border.all(
                color: selected ? c.teal : c.outline,
                width: KStroke.border,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.sm,
                vertical: KSpace.xs,
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui
                    .style(
                      ui.type.caption,
                      color: selected ? c.onTealC : c.onSurface,
                    )
                    .copyWith(fontWeight: selected ? KTypeTokens.medium : null),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WorkspaceTagSheet extends StatefulWidget {
  const WorkspaceTagSheet({
    super.key,
    required this.tags,
    required this.scope,
    required this.onClose,
    required this.onPick,
  });

  final List<String> tags;
  final BrowseScopeView scope;
  final VoidCallback onClose;
  final ValueChanged<BrowseScopeView> onPick;

  @override
  State<WorkspaceTagSheet> createState() => _WorkspaceTagSheetState();
}

class _WorkspaceTagSheetState extends State<WorkspaceTagSheet> {
  final _initialFocus = FocusNode();
  final _scroll = ScrollController();
  int _initialIndex = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusInitial());
  }

  void _focusInitial() {
    if (!mounted) return;
    if (_initialFocus.context case final target?) {
      _initialFocus.requestFocus();
      Scrollable.ensureVisible(target);
      return;
    }
    if (_initialIndex <= 0 || !_scroll.hasClients) {
      _initialFocus.requestFocus();
      return;
    }
    final ui = KUi.of(context);
    final rowHeight = math.max(ui.metrics.menuRow, ui.actionExtent);
    _scroll.jumpTo(
      (_initialIndex * rowHeight).clamp(0.0, _scroll.position.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initialFocus.requestFocus();
      if (_initialFocus.context case final target?) {
        Scrollable.ensureVisible(target);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _initialFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final options = tagFilterOptions(widget.tags, widget.scope, l10n: l);
    final initial = options.containsKey(widget.scope)
        ? widget.scope
        : options.keys.firstOrNull;
    final optionList = options.entries.toList(growable: false);
    _initialIndex = initial == null
        ? -1
        : optionList.indexWhere((entry) => entry.key == initial);
    return KDialogShell(
      title: l.commonTags,
      showClose: true,
      compact: true,
      scrollable: false,
      onClose: widget.onClose,
      maxWidth: double.infinity,
      maxHeight:
          MediaQuery.sizeOf(context).height * KLayout.tagSheetViewportFraction,
      bodyPadding: const EdgeInsets.all(KControlShared.menuInset),
      child: widget.tags.isEmpty && optionList.isEmpty
          ? Focus(
              focusNode: _initialFocus,
              canRequestFocus: true,
              child: KMenuRow(label: l.navNoTags),
            )
          : ListView.builder(
              controller: _scroll,
              primary: false,
              shrinkWrap: optionList.length <= 12,
              itemCount: optionList.length + (widget.tags.isEmpty ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == optionList.length) {
                  return KMenuRow(label: l.navNoTags);
                }
                final entry = optionList[index];
                return Semantics(
                  selected: entry.key.kind == ScopeKindView.tag
                      ? entry.key == widget.scope
                      : null,
                  child: KMenuRow(
                    key: tagOptionKey(entry.key),
                    label: entry.value,
                    leading: tagOptionIcon(ui, entry.key),
                    selected: entry.key == widget.scope,
                    focusNode: entry.key == initial ? _initialFocus : null,
                    onPressed: () => widget.onPick(entry.key),
                  ),
                );
              },
            ),
    );
  }
}
