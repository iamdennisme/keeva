part of 'k_action.dart';

/// Liquid Glass 2x2 navigation mini-tile used at the top of the expanded
/// workspace sidebar and compact drawer.
class KNavTile extends StatelessWidget {
  const KNavTile({
    super.key,
    required this.label,
    this.semanticsLabel,
    required this.badge,
    this.count,
    this.selected = false,
    required this.onPressed,
    this.focusNode,
  });

  final String label;
  final String? semanticsLabel;
  final Widget badge;
  final int? count;
  final bool selected;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final glass = ui.liquid;
    final contrast = MediaQuery.highContrastOf(context);
    final baseFill = selected
        ? c.primaryContainer
        : glass
        ? (ui.dark ? c.highlight : c.surface).withValues(
            alpha: ui.dark
                ? KStateOpacity.navTileFillDark
                : KStateOpacity.navTileFillLight,
          )
        : c.surface;
    final side = selected
        ? BorderSide(
            color: contrast
                ? c.primary
                : c.primary.withValues(alpha: KStateOpacity.selectionRim),
          )
        : BorderSide(color: glass ? ui.workspaceRim : c.outline);
    final gradient = glass && selected
        ? KSurfaceGradient(
            KLiquid.selectedRowAngle,
            colors: [
              Color.lerp(
                c.primaryContainer,
                c.highlight,
                KStateOpacity.selectedRowStart,
              )!,
              Color.lerp(
                c.primaryContainer,
                ui.dark ? c.surface : c.primary,
                KStateOpacity.selectedRowEnd,
              )!,
            ],
          )
        : null;
    final shadow = glass
        ? [
            selected
                ? KShadow.selectedRow.resolve(
                    c.shadowTint.withValues(
                      alpha: ui.liquidTone.selectedRowShadowAlpha,
                    ),
                  )
                : KShadow.iconButton.resolve(
                    c.shadowNeutral.withValues(
                      alpha: KStateOpacity.iconButtonShadow,
                    ),
                  ),
          ]
        : null;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final effectiveLabel = semanticsLabel ?? label;
    final a11yLabel = count == null
        ? effectiveLabel
        : l10n.uiNavItemCountA11y(effectiveLabel, count!);
    return Semantics(
      selected: selected,
      child: _KPressable(
        semanticLabel: a11yLabel,
        focusNode: focusNode,
        onPressed: onPressed,
        builder: (_, hovered, pressed, ring) => _surface(
          ui: ui,
          fill: baseFill,
          foreground: selected ? c.onPrimaryContainer : c.onSurface,
          hovered: hovered,
          pressed: pressed,
          focusRing: ring,
          cornerRadius: KRadius.liquidRow,
          side: side,
          gradient: gradient,
          sheenColor: glass
              ? (selected ? ui.workspaceRim : ui.workspaceSheen)
              : null,
          shadow: shadow,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.all(KControlShared.navTilePad),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      badge,
                      const Spacer(),
                      if (count case final value?)
                        Text(
                          '$value',
                          maxLines: 1,
                          style: ui
                              .style(
                                ui.type.control,
                                color: selected
                                    ? c.onPrimaryContainer
                                    : c.onSurfaceVariant,
                              )
                              .copyWith(
                                fontWeight: KTypeTokens.semibold,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                    ],
                  ),
                  const SizedBox(height: KSpace.sm),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui
                        .style(
                          ui.type.caption,
                          color: selected ? c.onPrimaryContainer : c.onSurface,
                        )
                        .copyWith(fontWeight: KTypeTokens.medium),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class KNavUtilityTrayItem {
  const KNavUtilityTrayItem({
    this.key,
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.focusNode,
  });

  final Key? key;
  final String label;
  final String tooltip;
  final Widget icon;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
}

/// Frosted Liquid Glass pill tray holding secondary workspace actions at the
/// bottom of the sidebar, drawer, or navigation rail.
class KNavUtilityTray extends StatelessWidget {
  const KNavUtilityTray({
    super.key,
    required this.items,
    this.axis = Axis.horizontal,
  });

  final List<KNavUtilityTrayItem> items;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final glass = ui.liquid;
    final fill = glass
        ? (ui.dark ? c.highlight : c.surface).withValues(
            alpha: ui.dark
                ? KStateOpacity.navTrayFillDark
                : KStateOpacity.navTrayFillLight,
          )
        : c.surface;
    final tray = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(KRadius.pill),
        border: Border.all(
          color: glass ? ui.workspaceRim : c.outline,
          width: KStroke.border,
        ),
        boxShadow: glass
            ? [
                KShadow.iconButton.resolve(
                  c.shadowNeutral.withValues(
                    alpha: KStateOpacity.iconButtonShadow,
                  ),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.xs),
        child: axis == Axis.horizontal
            ? Row(
                spacing: KSpace.xs,
                children: [
                  for (final item in items)
                    Expanded(child: _buildHorizontalItem(ui, item)),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                spacing: KSpace.xs,
                children: [
                  for (final item in items) _buildVerticalItem(ui, item),
                ],
              ),
      ),
    );
    if (axis == Axis.vertical) {
      return Center(
        child: SizedBox(width: KControlShared.navTrayRailWidth, child: tray),
      );
    }
    return tray;
  }

  Widget _buildHorizontalItem(KUi ui, KNavUtilityTrayItem item) {
    final c = ui.colors;
    final minHeight = ui.touch ? ui.actionExtent : KControlShared.navTrayHeight;
    return KTooltip(
      message: item.tooltip,
      excludeFromSemantics: true,
      child: _KPressable(
        key: item.key,
        semanticLabel: item.tooltip,
        focusNode: item.focusNode,
        onPressed: item.onPressed,
        builder: (_, hovered, pressed, ring) => _surface(
          ui: ui,
          fill: Colors.transparent,
          foreground: c.onSurface,
          hovered: hovered,
          pressed: pressed,
          focusRing: ring,
          cornerRadius: KRadius.pill,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  spacing: KSpace.xs,
                  children: [
                    item.icon,
                    Flexible(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui
                            .style(ui.type.caption, color: c.onSurface)
                            .copyWith(fontWeight: KTypeTokens.medium),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVerticalItem(KUi ui, KNavUtilityTrayItem item) {
    final c = ui.colors;
    return KTooltip(
      message: item.tooltip,
      excludeFromSemantics: true,
      child: _KPressable(
        key: item.key,
        semanticLabel: item.tooltip,
        focusNode: item.focusNode,
        onPressed: item.onPressed,
        builder: (_, hovered, pressed, ring) => _surface(
          ui: ui,
          fill: Colors.transparent,
          foreground: c.onSurface,
          hovered: hovered,
          pressed: pressed,
          focusRing: ring,
          cornerRadius: KRadius.pill,
          child: SizedBox.square(
            dimension: KControlMetrics.pointer.target,
            child: ExcludeSemantics(child: Center(child: item.icon)),
          ),
        ),
      ),
    );
  }
}
