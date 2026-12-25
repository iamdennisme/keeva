part of 'k_action.dart';

class _InheritedSheetGroup extends InheritedWidget {
  const _InheritedSheetGroup({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedSheetGroup>() !=
      null;

  @override
  bool updateShouldNotify(_InheritedSheetGroup oldWidget) => false;
}

/// 移动端底部抽屉内的圆角分组卡片，自动在子项间插入细分隔线。
class KSheetGroup extends StatelessWidget {
  const KSheetGroup({super.key, required this.children, this.fill});

  final List<Widget> children;
  final Color? fill;

  static bool contains(BuildContext context) =>
      _InheritedSheetGroup.of(context);

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final radius = BorderRadius.circular(
      ui.liquid ? KRadius.liquidCard : KRadius.row,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill ?? c.container,
        borderRadius: radius,
        border: Border.all(color: c.outline, width: KStroke.border),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: _InheritedSheetGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0)
                  Divider(
                    height: KStroke.border,
                    thickness: KStroke.border,
                    color: c.outline,
                  ),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

List<Widget> _buildSheetMenuSections(List<Widget> items) {
  final normal = <Widget>[];
  final destructive = <Widget>[];
  for (final item in items) {
    if (item is KMenuRow && item.destructive) {
      destructive.add(item);
    } else {
      normal.add(item);
    }
  }
  return [
    if (normal.isNotEmpty) KSheetGroup(children: normal),
    if (destructive.isNotEmpty) KSheetGroup(children: destructive),
  ];
}

class _InheritedSheetClose extends InheritedWidget {
  const _InheritedSheetClose({required this.close, required super.child});

  final VoidCallback close;

  static VoidCallback? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedSheetClose>()?.close;

  @override
  bool updateShouldNotify(_InheritedSheetClose oldWidget) =>
      close != oldWidget.close;
}

class KMenuHeader extends StatelessWidget {
  const KMenuHeader({
    super.key,
    required this.title,
    this.trailing,
    this.trailingKey,
  });

  final Key? trailingKey;

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KControlShared.menuPadH,
        KSpace.xs,
        KControlShared.menuPadH,
        KSpace.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: ui
                  .style(ui.type.fieldLabel)
                  .copyWith(fontWeight: KTypeTokens.medium),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              key: trailingKey,
              style: ui.style(
                ui.type.caption,
                color: ui.colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// 菜单行。点行执行 onPressed 并关闭菜单；尾部操作独立响应，不触发整行。
class KMenuRow extends StatelessWidget {
  const KMenuRow({
    super.key,
    required this.label,
    this.onPressed,
    this.selected = false,
    this.showSelectedCheck = true,
    this.leadingCheck = false,
    this.muted = false,
    this.destructive = false,
    this.leading,
    this.reserveLeading = false,
    this.status,
    this.trailingActions = const [],
    this.focusNode,
    this.closeOnPressed = true,
    this.settingsRow = false,
    this.minHeight,
  });

  /// 行与尾部按钮共同遵守的最小命中高度。
  final double? minHeight;

  /// 多个尾部操作（如 ⓘ 与 ×）：并排贴右缘，命中区都等于行高。
  final List<Widget> trailingActions;

  final String label;
  final VoidCallback? onPressed;
  final bool leadingCheck, reserveLeading;
  final bool selected,
      showSelectedCheck,
      muted,
      destructive,
      closeOnPressed,
      settingsRow;
  final Widget? leading, status;
  final FocusNode? focusNode;

  List<Widget> _buildLeading(KUi ui, Color ink) => [
    if (leadingCheck) ...[
      SizedBox.square(
        dimension: ui.metrics.buttonIcon,
        child: selected
            ? Center(
                child: GlyphIcon(Glyph.check, size: KIconSize.sm, color: ink),
              )
            : null,
      ),
      const SizedBox(width: KSpace.sm),
    ],
    if (leading != null || reserveLeading) ...[
      ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: ui.metrics.buttonIcon,
          minHeight: ui.metrics.buttonIcon,
        ),
        child: leading == null
            ? null
            : IconTheme.merge(
                data: IconThemeData(color: ink, size: ui.metrics.buttonIcon),
                child: Center(child: leading!),
              ),
      ),
      const SizedBox(width: KControlShared.menuIconGap),
    ],
  ];

  List<Widget> _buildTrailing(
    KUi ui,
    double extent, {
    required bool inSheet,
    required bool inGroup,
  }) {
    final c = ui.colors;
    return [
      if (status != null) ...[
        const SizedBox(width: KSpace.sm),
        DefaultTextStyle.merge(
          style: ui.style(
            ui.type.caption,
            color: selected ? c.onPrimaryContainer : c.onSurfaceVariant,
          ),
          child: status!,
        ),
      ],
      if (selected && !leadingCheck && showSelectedCheck) ...[
        const SizedBox(width: KSpace.sm),
        if (inSheet)
          SizedBox.square(
            dimension: KControlShared.previewCheck,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.primary,
              ),
              child: Center(
                child: GlyphIcon(
                  Glyph.check,
                  size: KIconSize.sm,
                  color: c.onPrimary,
                ),
              ),
            ),
          )
        else
          GlyphIcon(
            Glyph.check,
            size: ui.metrics.buttonIcon,
            color: c.onPrimaryContainer,
          ),
      ],
      if (trailingActions.isNotEmpty) ...[
        const SizedBox(width: KSpace.sm),
        _KCompactExtent(
          extent: extent,
          child: Row(mainAxisSize: MainAxisSize.min, children: trailingActions),
        ),
      ] else
        SizedBox(width: inGroup ? KSpace.md : KControlShared.menuPadH),
    ];
  }

  Widget _buildRowContent(
    KUi ui,
    Color ink,
    double extent, {
    required bool inSheet,
    required bool inGroup,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: extent),
      child: Padding(
        padding: settingsRow
            ? const EdgeInsetsDirectional.only(start: KSpace.lg, end: KSpace.xs)
            : EdgeInsetsDirectional.only(
                start: inGroup ? KSpace.md : KControlShared.menuPadH,
              ),
        child: Row(
          children: [
            ..._buildLeading(ui, ink),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui
                    .style(
                      settingsRow ? ui.settingsRowTitle : ui.type.control,
                      color: ink,
                    )
                    .copyWith(
                      fontWeight: selected && !showSelectedCheck
                          ? KTypeTokens.medium
                          : null,
                    ),
              ),
            ),
            ..._buildTrailing(ui, extent, inSheet: inSheet, inGroup: inGroup),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final ink = onPressed == null || muted
        ? c.onSurfaceVariant
        : destructive
        ? c.error
        : selected
        ? c.onPrimaryContainer
        : c.onSurface;
    final fill = selected ? c.primaryContainer : c.surface.withValues(alpha: 0);
    final menu = MenuController.maybeOf(context);
    final sheetClose = _InheritedSheetClose.maybeOf(context);
    final inSheet = sheetClose != null;
    final inGroup = _InheritedSheetGroup.of(context);
    final extent = max(
      settingsRow
          ? ui.metrics.settingsRow
          : inSheet
          ? max(KControlShared.sheetOptionHeight, ui.metrics.menuRow)
          : ui.metrics.menuRow,
      minHeight ?? 0.0,
    );
    final rowCornerRadius = inGroup
        ? 0.0
        : settingsRow
        ? KRadius.row
        : inSheet && ui.liquid
        ? KRadius.liquidRow
        : KRadius.tag;
    final hasTrailingActions = trailingActions.isNotEmpty;
    final pressHandler = onPressed == null
        ? null
        : () {
            if (closeOnPressed) {
              if (menu != null) {
                menu.close();
              } else {
                sheetClose?.call();
              }
            }
            onPressed!();
          };
    if (!hasTrailingActions) {
      return _KPressable(
        focusNode: focusNode,
        selected: selected,
        onPressed: pressHandler,
        builder: (context, hovered, pressed, ring) => _surface(
          ui: ui,
          fill: destructive && (hovered || pressed) ? c.errorContainer : fill,
          foreground: ink,
          hovered: hovered && !destructive,
          pressed: pressed,
          focusRing: ring,
          cornerRadius: rowCornerRadius,
          child: _buildRowContent(
            ui,
            ink,
            extent,
            inSheet: inSheet,
            inGroup: inGroup,
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: kCornerDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(rowCornerRadius),
      ),
      child: Row(
        children: [
          Expanded(
            child: _KPressable(
              focusNode: focusNode,
              selected: selected,
              onPressed: pressHandler,
              builder: (context, hovered, pressed, ring) => _surface(
                ui: ui,
                fill: destructive && (hovered || pressed)
                    ? c.errorContainer
                    : Colors.transparent,
                foreground: ink,
                hovered: hovered && !destructive,
                pressed: pressed,
                focusRing: ring,
                cornerRadius: rowCornerRadius,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: extent),
                  child: Padding(
                    padding: settingsRow
                        ? const EdgeInsetsDirectional.only(
                            start: KSpace.lg,
                            end: KSpace.xs,
                          )
                        : const EdgeInsetsDirectional.only(
                            start: KControlShared.menuPadH,
                          ),
                    child: Row(
                      children: [
                        ..._buildLeading(ui, ink),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui
                                .style(
                                  settingsRow
                                      ? ui.settingsRowTitle
                                      : ui.type.control,
                                  color: ink,
                                )
                                .copyWith(
                                  fontWeight: selected && !showSelectedCheck
                                      ? KTypeTokens.medium
                                      : null,
                                ),
                          ),
                        ),
                        if (status != null) ...[
                          const SizedBox(width: KSpace.sm),
                          DefaultTextStyle.merge(
                            style: ui.style(
                              ui.type.caption,
                              color: selected
                                  ? c.onPrimaryContainer
                                  : c.onSurfaceVariant,
                            ),
                            child: status!,
                          ),
                        ],
                        if (selected && !leadingCheck && showSelectedCheck) ...[
                          const SizedBox(width: KSpace.sm),
                          GlyphIcon(
                            Glyph.check,
                            size: ui.metrics.buttonIcon,
                            color: c.onPrimaryContainer,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: KSpace.sm),
          _KCompactExtent(
            extent: extent,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: trailingActions,
            ),
          ),
        ],
      ),
    );
  }
}

/// 移动端底部抽屉弹窗：复用 [KDialogShell] 紧凑布局与模糊遮罩，自动避让手势条与软键盘。
Future<T?> showKBottomSheet<T>(
  BuildContext context, {
  String? title,
  String? semanticLabel,
  bool showClose = false,
  bool dismissible = true,
  bool grouped = false,
  double maxHeight = double.infinity,
  EdgeInsetsGeometry? bodyPadding,
  required Widget Function(BuildContext context, VoidCallback close) builder,
}) {
  final navigator = Navigator.of(context);
  late final KModalRoute<T> route;
  void closeSheet() {
    if (route.isCurrent) navigator.pop();
  }

  route = KModalRoute<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: semanticLabel ?? title,
    sheetTransition: true,
    builder: (routeContext) => CallbackShortcuts(
      bindings: {
        if (dismissible)
          const SingleActivator(LogicalKeyboardKey.escape): closeSheet,
      },
      child: KDialogShell(
        title: title,
        semanticLabel: semanticLabel ?? title,
        showClose: showClose,
        onClose: closeSheet,
        compact: true,
        maxHeight: maxHeight,
        bodyPadding:
            bodyPadding ??
            (grouped
                ? const EdgeInsets.fromLTRB(
                    KSpace.lg,
                    KSpace.md,
                    KSpace.lg,
                    KSpace.lg,
                  )
                : const EdgeInsets.fromLTRB(
                    KSpace.lg - KControlShared.menuPadH,
                    KSpace.sm,
                    KSpace.lg - KControlShared.menuPadH,
                    KSpace.lg,
                  )),
        child: _InheritedSheetClose(
          close: closeSheet,
          child: Builder(
            builder: (sheetContext) => builder(sheetContext, closeSheet),
          ),
        ),
      ),
    ),
  );
  return navigator.push(route);
}
