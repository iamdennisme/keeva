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
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final showLabels = _canShowHorizontalLabels(
                    context,
                    ui,
                    constraints.maxWidth,
                  );
                  return Row(
                    spacing: KSpace.xs,
                    children: [
                      for (final item in items)
                        Expanded(
                          child: _buildHorizontalItem(
                            ui,
                            item,
                            showLabel: showLabels,
                          ),
                        ),
                    ],
                  );
                },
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

  bool _canShowHorizontalLabels(BuildContext context, KUi ui, double maxWidth) {
    if (items.isEmpty || !maxWidth.isFinite) return true;
    final slotWidth =
        (maxWidth - KSpace.xs * (items.length - 1)) / items.length;
    final textStyle = ui
        .style(ui.type.caption, color: ui.colors.onSurface)
        .copyWith(fontWeight: KTypeTokens.medium);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final reserved = KSpace.xs * 2 + KIconSize.md + KSpace.xs;
    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: textStyle),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      final needed = reserved + painter.width;
      painter.dispose();
      if (needed > slotWidth) return false;
    }
    return true;
  }

  Widget _buildHorizontalItem(
    KUi ui,
    KNavUtilityTrayItem item, {
    required bool showLabel,
  }) {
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
              child: showLabel
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.xs,
                      ),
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
                    )
                  : Center(child: item.icon),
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

class KFloatingNavItem {
  const KFloatingNavItem({
    this.key,
    required this.label,
    this.semanticsLabel,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onPressed,
  });

  final Key? key;
  final String label;
  final String? semanticsLabel;
  final Widget icon;
  final Widget selectedIcon;
  final bool selected;
  final VoidCallback onPressed;
}

/// Floating capsule navigation dock for compact mobile workspaces.
class KFloatingNavDock extends StatelessWidget {
  const KFloatingNavDock({super.key, required this.items});

  final List<KFloatingNavItem> items;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final contrast = MediaQuery.highContrastOf(context);
    final radius = BorderRadius.circular(KRadius.pill);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ui.dark ? c.containerHigh : c.surface,
        borderRadius: radius,
        border: Border.all(
          color: contrast ? c.outlineStrong : c.outline,
          width: contrast ? KStroke.progress : KStroke.border,
        ),
        boxShadow: contrast
            ? null
            : [
                KShadow.menuContact.resolve(
                  c.shadowNeutral.withValues(
                    alpha: ui.dark
                        ? KStateOpacity.menuContactDark
                        : KStateOpacity.menuContactLight,
                  ),
                ),
                KShadow.toast.resolve(
                  c.shadowNeutral.withValues(
                    alpha: ui.dark
                        ? KStateOpacity.menuAmbientDark
                        : KStateOpacity.toastShadow,
                  ),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xs),
          child: Row(
            spacing: KSpace.xs,
            children: [
              for (final item in items)
                Expanded(child: _buildItem(context, ui, item)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, KUi ui, KFloatingNavItem item) {
    final c = ui.colors;
    final contrast = MediaQuery.highContrastOf(context);
    final selected = item.selected;
    final fg = selected ? c.onPrimaryContainer : c.onSurfaceVariant;
    final side = selected && contrast
        ? BorderSide(color: c.primary)
        : BorderSide.none;
    return Semantics(
      selected: selected,
      child: _KPressable(
        key: item.key,
        semanticLabel: item.semanticsLabel ?? item.label,
        onPressed: item.onPressed,
        builder: (_, hovered, pressed, ring) => _surface(
          ui: ui,
          fill: selected ? c.primaryContainer : Colors.transparent,
          foreground: fg,
          hovered: hovered,
          pressed: pressed,
          focusRing: ring,
          cornerRadius: KRadius.pill,
          side: side,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: ui.metrics.target),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.xs,
                  vertical: KSpace.xs,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 2,
                  children: [
                    selected ? item.selectedIcon : item.icon,
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: ui
                          .style(ui.type.caption, color: fg)
                          .copyWith(
                            fontWeight: selected
                                ? KTypeTokens.semibold
                                : KTypeTokens.medium,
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
}

/// Circular Liquid Glass floating action button paired with `KFloatingNavDock`.
class KFloatingFab extends StatelessWidget {
  const KFloatingFab({
    super.key,
    required this.glyph,
    required this.label,
    required this.onPressed,
    this.focusNode,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final glass = ui.liquid;
    final extent = ui.touch
        ? KControlShared.fabHeight + KSpace.sm
        : KControlShared.fabHeight;
    return SizedBox.square(
      dimension: extent,
      child: _KPressable(
        semanticLabel: label,
        focusNode: focusNode,
        onPressed: onPressed,
        builder: (context, hovered, pressed, ring) {
          final surface = _surface(
            ui: ui,
            fill: c.primary,
            foreground: glass ? c.onPrimaryContainer : c.onPrimary,
            hovered: hovered,
            pressed: pressed,
            focusRing: ring,
            cornerRadius: KRadius.pill,
            gradient: glass
                ? _actionGradient(
                    Color.lerp(
                      c.primary,
                      c.highlight,
                      KStateOpacity.buttonTop,
                    )!,
                    c.primary,
                  )
                : null,
            shadow: glass
                ? [
                    KShadow.button.resolve(
                      ui
                          .buttonShadow(c.primary)
                          .withValues(alpha: ui.liquidTone.buttonShadowAlpha),
                    ),
                  ]
                : null,
            child: ExcludeSemantics(
              child: Center(
                child: GlyphIcon(glyph, size: KIconSize.md, color: c.onPrimary),
              ),
            ),
          );
          if (!glass || MediaQuery.disableAnimationsOf(context)) {
            return surface;
          }
          return AnimatedScale(
            scale: pressed ? KControlShared.pressScale : 1,
            duration: KDurations.press,
            curve: KCurves.press,
            child: surface,
          );
        },
      ),
    );
  }
}
