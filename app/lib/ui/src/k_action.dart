import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../theme/theme.dart';
import '../glyphs.dart';
import 'k_context.dart';
import 'k_focus.dart';
import 'k_page_header.dart';
import 'k_surface.dart';
import 'k_modal_route.dart';
import 'k_tooltip.dart';

part 'k_button.dart';
part 'k_icon_action.dart';
part 'k_file_button.dart';
part 'k_link.dart';
part 'k_menu.dart';
part 'k_menu_rows.dart';
part 'k_selection_trigger.dart';
part 'k_choice.dart';
part 'k_list_action.dart';
part 'k_selection.dart';
part 'k_nav_chrome.dart';

enum KButtonKind {
  primary,
  tonal,
  tealTonal,
  orangeTonal,
  secondary,
  neutral,
  quiet,
  danger,
  destructive,
  inverse,
}

/// 可按压表面：悬停、按下、键盘焦点与激活都在这里统一处理。
/// 不用 Material 按钮，MD3 的密度、点击区放大、水波纹都进不来。
class _KPressable extends StatefulWidget {
  const _KPressable({
    super.key,
    required this.onPressed,
    required this.builder,
    this.autofocus = false,
    this.preventRepeat = false,
    this.link = false,
    this.semanticLabel,
    this.selected,
    this.focusNode,
  });

  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool autofocus, preventRepeat, link;
  final String? semanticLabel;
  final bool? selected;

  final Widget Function(
    BuildContext context,
    bool hovered,
    bool pressed,
    bool keyboardFocused,
  )
  builder;

  @override
  State<_KPressable> createState() => _KPressableState();
}

class _KPressableState extends State<_KPressable> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());
  bool _hovered = false, _pressed = false, _focused = false;
  Timer? _repeatWindow;

  bool get _enabled => widget.onPressed != null;

  void _activate() {
    final action = widget.onPressed;
    if (action == null) return;
    if (widget.preventRepeat) {
      if (_repeatWindow != null) return;
      _repeatWindow = Timer(KDurations.repeatGuard, () => _repeatWindow = null);
    }
    _focus.requestFocus();
    FocusManager.instance.applyFocusChangesIfNeeded();
    action();
  }

  void _setPressed(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  void didUpdateWidget(_KPressable old) {
    super.didUpdateWidget(old);
    if (!_enabled) {
      _hovered = false;
      _pressed = false;
    }
  }

  @override
  void dispose() {
    _repeatWindow?.cancel();
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = KFocusVisibility.keyboardOf(context);
    return Semantics(
      button: !widget.link,
      link: widget.link,
      enabled: _enabled,
      label: widget.semanticLabel,
      selected: widget.selected,
      child: FocusableActionDetector(
        focusNode: _focus,
        enabled: _enabled,
        autofocus: widget.autofocus,
        mouseCursor: _enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onFocusChange: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        // 悬停与焦点高亮模式无关：直接看鼠标是否在控件上。
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = _enabled),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => _setPressed(true) : null,
            onTapUp: _enabled ? (_) => _setPressed(false) : null,
            onTapCancel: _enabled ? () => _setPressed(false) : null,
            onTap: _enabled ? _activate : null,
            child: widget.builder(
              context,
              _hovered && _enabled,
              _pressed && _enabled,
              _focused && keyboard && _enabled,
            ),
          ),
        ),
      ),
    );
  }
}

LinearGradient _actionGradient(
  Color top,
  Color bottom, {
  bool slanted = false,
}) => KSurfaceGradient(
  slanted ? KLiquid.actionAngle : KLiquid.verticalAngle,
  colors: [top, bottom],
);

LinearGradient? _stateGradient(
  LinearGradient? gradient,
  Color Function(Color) stateColor,
  bool active,
) {
  if (gradient == null || !active) return gradient;
  if (gradient is KSurfaceGradient) {
    return KSurfaceGradient(
      gradient.degrees,
      colors: gradient.colors.map(stateColor).toList(),
      stops: gradient.stops,
    );
  }
  return LinearGradient(
    begin: gradient.begin,
    end: gradient.end,
    colors: gradient.colors.map(stateColor).toList(),
    stops: gradient.stops,
    tileMode: gradient.tileMode,
    transform: gradient.transform,
  );
}

/// Marks interactive rows inside a grouped card so hover/press/selection
/// highlights render as concentric inset pills instead of colliding with
/// card borders or row dividers.
class KGroupedRowScope extends InheritedWidget {
  const KGroupedRowScope({
    super.key,
    required this.cardRadius,
    required super.child,
  });

  final double cardRadius;

  static double? radiusOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<KGroupedRowScope>()
      ?.cardRadius;

  static ({double cornerRadius, EdgeInsetsGeometry inset})? resolve(
    BuildContext context,
  ) {
    final cardRadius = radiusOf(context);
    if (cardRadius == null) return null;
    return (
      cornerRadius: max(KRadius.tag, cardRadius - KSpace.xs),
      inset: const EdgeInsets.all(KSpace.xs),
    );
  }

  @override
  bool updateShouldNotify(KGroupedRowScope oldWidget) =>
      oldWidget.cardRadius != cardRadius;
}

/// Shared hover/press/selection/focus surface for all interactive rows and
/// controls, automatically respecting concentric insets inside grouped cards.
class KActionSurface extends StatelessWidget {
  const KActionSurface({
    super.key,
    required this.fill,
    required this.foreground,
    required this.hovered,
    required this.pressed,
    required this.focusRing,
    this.side = BorderSide.none,
    this.cornerRadius = KRadius.control,
    this.surfaceInset,
    this.sheen = false,
    this.sheenColor,
    this.gradient,
    this.shadow,
    required this.child,
  });

  final Color fill;
  final Color foreground;
  final bool hovered;
  final bool pressed;
  final bool focusRing;
  final BorderSide side;
  final double cornerRadius;
  final EdgeInsetsGeometry? surfaceInset;
  final bool sheen;
  final Color? sheenColor;
  final LinearGradient? gradient;
  final List<BoxShadow>? shadow;
  final Widget child;

  @override
  Widget build(BuildContext context) => _surface(
    ui: KUi.of(context),
    fill: fill,
    foreground: foreground,
    hovered: hovered,
    pressed: pressed,
    focusRing: focusRing,
    side: side,
    cornerRadius: cornerRadius,
    surfaceInset: surfaceInset,
    sheen: sheen,
    sheenColor: sheenColor,
    gradient: gradient,
    shadow: shadow,
    child: child,
  );
}

Widget _surface({
  required KUi ui,
  required Color fill,
  required Color foreground,
  required bool hovered,
  required bool pressed,
  required bool focusRing,
  BorderSide side = BorderSide.none,
  double cornerRadius = KRadius.control,
  EdgeInsetsGeometry? surfaceInset,
  bool sheen = false,
  Color? sheenColor,
  LinearGradient? gradient,
  List<BoxShadow>? shadow,
  required Widget child,
}) {
  final radius = BorderRadius.circular(cornerRadius);
  final capsule = cornerRadius >= KRadius.pill;
  final inset = surfaceInset != null;
  Color stateColor(Color color) =>
      ui.overlay(color, foreground, hovered: hovered, pressed: pressed);
  final surfaceChild = inset ? const SizedBox.expand() : child;
  final inner = sheen || sheenColor != null
      ? DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border(
              top: BorderSide(color: sheenColor ?? ui.liquidSheen),
            ),
          ),
          child: surfaceChild,
        )
      : surfaceChild;
  Widget box = DecoratedBox(
    key: const Key('k-action-surface'),
    decoration: capsule
        ? BoxDecoration(
            color: stateColor(fill),
            gradient: _stateGradient(gradient, stateColor, hovered || pressed),
            borderRadius: radius,
            border: side == BorderSide.none
                ? null
                : Border.fromBorderSide(side),
            boxShadow: shadow,
          )
        : kCornerDecoration(
            color: stateColor(fill),
            gradient: _stateGradient(gradient, stateColor, hovered || pressed),
            borderRadius: radius,
            side: side,
            shadows: shadow,
          ),
    child: !capsule && (sheen || sheenColor != null)
        ? ClipRSuperellipse(borderRadius: radius, child: inner)
        : inner,
  );
  if (focusRing) {
    final ringSide = BorderSide(
      color: fill == ui.colors.primary
          ? ui.colors.onPrimary
          : fill == ui.colors.error
          ? ui.colors.onError
          : ui.colors.primary,
      width: KStroke.focus,
    );
    box = DecoratedBox(
      key: const Key('k-focus-ring'),
      position: DecorationPosition.foreground,
      decoration: capsule
          ? BoxDecoration(
              borderRadius: radius,
              border: Border.fromBorderSide(ringSide),
            )
          : kCornerDecoration(borderRadius: radius, side: ringSide),
      child: box,
    );
  }
  if (!inset) return box;
  return Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: Padding(padding: surfaceInset, child: box),
      ),
      child,
    ],
  );
}
