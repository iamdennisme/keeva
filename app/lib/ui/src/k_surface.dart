import 'dart:ui' as drawing;

import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';
import 'k_ambient_canvas.dart';
import 'k_context.dart';

export 'k_ambient_canvas.dart';
export 'k_dialog_shell.dart';

class _KGlassBlurScope extends InheritedWidget {
  const _KGlassBlurScope({required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KGlassBlurScope>()?.active ??
      false;

  @override
  bool updateShouldNotify(_KGlassBlurScope oldWidget) =>
      active != oldWidget.active;
}

/// 模态模糊作用域：随 `InheritedTheme.capture` 跨 `DialogRoute` 传递，抑制叠层模糊。
class KModalBlurScope extends InheritedTheme {
  const KModalBlurScope({
    super.key,
    required this.active,
    required super.child,
  });

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KModalBlurScope>()?.active ??
      false;

  @override
  bool updateShouldNotify(KModalBlurScope oldWidget) =>
      active != oldWidget.active;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      KModalBlurScope(active: active, child: child);
}

/// 模态渐变层作用域：处于路由 `FadeTransition` 离屏透明层内时，禁止内部弹窗二次挂载
/// `BackdropFilter`，统一由路由遮罩层承担背景模糊，消除动画首末帧合成跳变。
class KModalTransitionScope extends InheritedTheme {
  const KModalTransitionScope({
    super.key,
    this.active = true,
    required super.child,
  });

  final bool active;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<KModalTransitionScope>()
          ?.active ??
      false;

  @override
  bool updateShouldNotify(KModalTransitionScope oldWidget) =>
      active != oldWidget.active;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      KModalTransitionScope(active: active, child: child);
}

enum KGlassKind { card, menu, toast, dialog }

/// 材质只裁剪和模糊自身区域。内容组件负责内边距。
class KGlassSurface extends StatelessWidget {
  const KGlassSurface({
    super.key,
    required this.kind,
    this.borderRadius,
    this.capsule = false,
    required this.child,
  });
  final BorderRadiusGeometry? borderRadius;
  final KGlassKind kind;
  final bool capsule;
  final Widget child;

  static bool isNestedBlur(BuildContext context) =>
      _KGlassBlurScope.of(context) || KModalBlurScope.of(context);

  /// 设置侧栏的裁剪区域不随材质切换，保留导航焦点与滚动位置。
  static Widget sidebar(KUi ui, {required Widget child}) {
    final nested = isNestedBlur(ui.context);
    final blur = ui.liquid && !nested;
    return ClipRect(
      child: _blurredFill(
        blur: KLiquid.navSheetBlur,
        enabled: blur,
        fill: ui.liquid
            ? ui.colors.glassSurface.withValues(
                alpha: ui.liquidTone.settingsSidebar,
              )
            : ui.colors.container,
        child: _KGlassBlurScope(active: ui.liquid || nested, child: child),
      ),
    );
  }

  static Widget workspaceSidebar(
    KUi ui, {
    required Widget child,
    bool drawer = false,
  }) {
    final radius = drawer
        ? const BorderRadius.horizontal(right: Radius.circular(KRadius.dialog))
        : BorderRadius.zero;
    final sheen = ui.workspaceSheen;
    final nested = isNestedBlur(ui.context);
    final blur = ui.liquid && !nested;
    return ClipRSuperellipse(
      borderRadius: radius,
      child: ClipRRect(
        borderRadius: radius,
        child: _blurredFill(
          enabled: blur,
          blur: KLiquid.sidebarBlur,
          fill: ui.liquid
              ? ui.colors.glassSurface.withValues(
                  alpha: ui.liquidTone.workspaceNav,
                )
              : ui.colors.container,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: drawer
                  ? BorderDirectional(
                      end: BorderSide(
                        color: ui.liquid ? ui.workspaceRim : ui.colors.outline,
                        width: KStroke.border,
                      ),
                    )
                  : null,
              gradient: ui.liquid
                  ? KSurfaceGradient(
                      KLiquid.sidebarSheenAngle,
                      colors: [sheen, sheen.withValues(alpha: 0)],
                      stops: const [0, KLiquid.sidebarSheenStop],
                    )
                  : null,
            ),
            child: _KGlassBlurScope(active: ui.liquid || nested, child: child),
          ),
        ),
      ),
    );
  }

  static Widget workspaceList(KUi ui, {required Widget child}) => ColoredBox(
    color: ui.liquid
        ? ui.colors.glassSurface.withValues(alpha: ui.liquidTone.workspaceList)
        : ui.colors.surface,
    child: child,
  );

  static Widget workspaceStage(KUi ui, {required Widget child}) => ColoredBox(
    color: ui.liquid
        ? ui.colors.glassSurface.withValues(alpha: ui.liquidTone.workspaceStage)
        : ui.colors.container,
    child: child,
  );

  static Widget fieldCard(
    KUi ui, {
    required Widget child,
    bool compact = false,
  }) {
    final radius = BorderRadius.circular(
      ui.liquid
          ? (compact ? KRadius.liquidCardCompact : KRadius.liquidCard)
          : KRadius.row,
    );
    final surface = DecoratedBox(
      decoration: kCornerDecoration(
        borderRadius: radius,
        color: ui.liquid
            ? ui.colors.glassSurface.withValues(
                alpha: ui.liquidTone.workspaceCard,
              )
            : ui.colors.surface,
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: kCornerDecoration(
            borderRadius: radius,
            side: BorderSide(
              color: ui.liquid ? ui.workspaceRim : ui.colors.outline,
            ),
          ),
          child: Stack(
            alignment: Alignment.topLeft,
            fit: StackFit.passthrough,
            children: [
              child,
              if (ui.liquid)
                Positioned(
                  top: KStroke.border,
                  left: 0,
                  right: 0,
                  height: KStroke.border,
                  child: IgnorePointer(
                    child: ColoredBox(color: ui.workspaceSheen),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return ui.liquid
        ? CustomPaint(
            painter: _OuterShadowPainter(
              radius,
              KShadow.fieldCard.resolve(
                ui.colors.shadowNeutral.withValues(
                  alpha: ui.liquidTone.fieldCardShadowAlpha,
                ),
              ),
            ),
            child: surface,
          )
        : surface;
  }

  static Widget _blurredFill({
    required double blur,
    required Color fill,
    required Widget child,
    bool enabled = true,
  }) => BackdropFilter(
    enabled: enabled,
    filter: drawing.ImageFilter.blur(
      sigmaX: blur,
      sigmaY: blur,
      tileMode: drawing.TileMode.clamp,
    ),
    child: ColoredBox(color: fill, child: child),
  );

  Widget _buildSolid(
    KUi ui, {
    required bool solidContrast,
    required Widget child,
  }) {
    final c = ui.colors;
    final toast = kind == KGlassKind.toast;
    final menu = kind == KGlassKind.menu;
    final radius =
        borderRadius ??
        BorderRadius.circular(switch (kind) {
          KGlassKind.card => KRadius.standardCard,
          KGlassKind.menu => KRadius.liquidMenu,
          KGlassKind.toast => KRadius.notice,
          KGlassKind.dialog => KRadius.dialog,
        });
    final shadows = kind == KGlassKind.dialog
        ? [
            KShadow.dialog.resolve(
              c.shadowNeutral.withValues(alpha: KStateOpacity.dialogShadow),
            ),
          ]
        : menu && !solidContrast
        ? [
            KShadow.menuContact.resolve(
              c.shadowNeutral.withValues(
                alpha: ui.dark
                    ? KStateOpacity.menuContactDark
                    : KStateOpacity.menuContactLight,
              ),
            ),
            KShadow.liquidMenu.resolve(
              c.shadowNeutral.withValues(
                alpha: ui.dark
                    ? KStateOpacity.menuAmbientDark
                    : KStateOpacity.menuAmbientLight,
              ),
            ),
          ]
        : toast && !solidContrast
        ? [
            KShadow.toast.resolve(
              c.shadowNeutral.withValues(alpha: KStateOpacity.toastShadow),
            ),
          ]
        : null;
    final side = BorderSide(
      color: solidContrast ? c.outlineStrong : c.outline,
      width: solidContrast ? KStroke.progress : KStroke.border,
    );
    final inner = Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.passthrough,
      children: [child],
    );
    return DecoratedBox(
      decoration: capsule
          ? BoxDecoration(
              color: c.surface,
              boxShadow: shadows,
              borderRadius: radius,
              border: Border.fromBorderSide(side),
            )
          : kCornerDecoration(
              color: c.surface,
              shadows: shadows,
              borderRadius: radius,
              side: side,
            ),
      child: capsule
          ? ClipRRect(borderRadius: radius, child: inner)
          : ClipRSuperellipse(borderRadius: radius, child: inner),
    );
  }

  (double corner, double blur, double opacity, BoxShadow shadow) _liquidSpec(
    KUi ui,
  ) {
    final c = ui.colors;
    final tone = ui.liquidTone;
    return switch (kind) {
      KGlassKind.card => (
        KRadius.authCard,
        KLiquid.cardBlur,
        tone.main,
        KShadow.liquidCard.resolve(
          c.shadowTint.withValues(alpha: tone.cardShadowAlpha),
        ),
      ),
      KGlassKind.menu => (
        KRadius.liquidMenu,
        KLiquid.menuBlur,
        tone.menu,
        KShadow.liquidMenu.resolve(
          c.shadowNeutral.withValues(
            alpha: ui.dark
                ? KStateOpacity.menuAmbientDark
                : KStateOpacity.menuAmbientLight,
          ),
        ),
      ),
      KGlassKind.dialog => (
        KRadius.liquidDialog,
        KLiquid.dialogBlur,
        tone.dialog,
        KShadow.liquidDialog.resolve(
          c.shadowNeutral.withValues(alpha: tone.dialogShadowAlpha),
        ),
      ),
      KGlassKind.toast => (
        KRadius.pill,
        KLiquid.toastBlur,
        tone.toast,
        KShadow.liquidToast.resolve(
          c.shadowNeutral.withValues(alpha: tone.toastShadowAlpha),
        ),
      ),
    };
  }

  Widget _buildFillBox(KUi ui, BorderRadiusGeometry radius, double opacity) {
    final c = ui.colors;
    final workspaceFinish =
        kind == KGlassKind.toast || kind == KGlassKind.dialog;
    final sheen = workspaceFinish ? ui.workspaceSheen : ui.liquidSheen;
    final clear = sheen.withValues(alpha: 0);
    return ColoredBox(
      color: c.glassSurface.withValues(alpha: opacity),
      child: CustomPaint(
        foregroundPainter: kind == KGlassKind.menu
            ? null
            : _GlassRimPainter(
                radius.resolve(Directionality.of(ui.context)),
                workspaceFinish ? ui.workspaceRim : ui.liquidRim,
                workspaceFinish ? ui.workspaceRimBottom : ui.liquidRimBottom,
                capsule: capsule,
              ),
        child: DecoratedBox(
          decoration: capsule
              ? BoxDecoration(
                  gradient: workspaceFinish
                      ? KSurfaceGradient(
                          KLiquid.panelSheenAngle,
                          colors: [sheen, clear],
                          stops: const [0, KLiquid.panelSheenStop],
                        )
                      : LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: kind == KGlassKind.card
                              ? [sheen, clear, clear, ui.liquidCardBottomSheen]
                              : [sheen, clear],
                          stops: kind == KGlassKind.card
                              ? const [
                                  0,
                                  KLiquid.cardSheenStart,
                                  KLiquid.cardSheenEnd,
                                  1,
                                ]
                              : const [0, KLiquid.surfaceSheenStop],
                        ),
                  borderRadius: radius,
                  border: kind == KGlassKind.menu
                      ? Border.all(color: c.outline, width: KLiquid.rimStroke)
                      : null,
                )
              : kCornerDecoration(
                  gradient: workspaceFinish
                      ? KSurfaceGradient(
                          KLiquid.panelSheenAngle,
                          colors: [sheen, clear],
                          stops: const [0, KLiquid.panelSheenStop],
                        )
                      : LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: kind == KGlassKind.card
                              ? [sheen, clear, clear, ui.liquidCardBottomSheen]
                              : [sheen, clear],
                          stops: kind == KGlassKind.card
                              ? const [
                                  0,
                                  KLiquid.cardSheenStart,
                                  KLiquid.cardSheenEnd,
                                  1,
                                ]
                              : const [0, KLiquid.surfaceSheenStop],
                        ),
                  borderRadius: radius,
                  side: kind == KGlassKind.menu
                      ? BorderSide(color: c.outline, width: KLiquid.rimStroke)
                      : BorderSide.none,
                ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final scopedChild = kind == KGlassKind.dialog
        ? KModalBlurScope(active: true, child: child)
        : child;
    final highContrast = MediaQuery.highContrastOf(context);
    final solidContrast = highContrast;
    final nested = isNestedBlur(context);
    // B1 v2: nested glass surfaces fall back to opaque c.surface (alpha == 1.0)
    // to eliminate sharp text bleed-through when blur is disabled.
    if (!ui.liquid ||
        solidContrast ||
        (nested && (kind == KGlassKind.menu || kind == KGlassKind.dialog))) {
      return _buildSolid(ui, solidContrast: solidContrast, child: scopedChild);
    }
    final inRouteTransition =
        kind == KGlassKind.dialog && KModalTransitionScope.of(context);
    final (corner, blur, baseOpacity, shadow) = _liquidSpec(ui);
    final opacity = inRouteTransition ? KStateOpacity.neutralTop : baseOpacity;
    final radius = borderRadius ?? BorderRadius.circular(corner);
    final fillBox = _buildFillBox(ui, radius, opacity);
    final skipBackdropBlur = nested || inRouteTransition;
    final content = Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: skipBackdropBlur
              ? fillBox
              : ClipRRect(
                  borderRadius: radius,
                  child: BackdropFilter(
                    filter: drawing.ImageFilter.blur(
                      sigmaX: blur,
                      sigmaY: blur,
                      tileMode: drawing.TileMode.clamp,
                    ),
                    child: fillBox,
                  ),
                ),
        ),
        _KGlassBlurScope(active: true, child: scopedChild),
      ],
    );
    final clipped = capsule
        ? ClipRRect(borderRadius: radius, child: content)
        : ClipRSuperellipse(borderRadius: radius, child: content);
    if (kind == KGlassKind.menu) {
      final menuShadows = [
        KShadow.menuContact.resolve(
          ui.colors.shadowNeutral.withValues(
            alpha: ui.dark
                ? KStateOpacity.menuContactDark
                : KStateOpacity.menuContactLight,
          ),
        ),
        shadow,
      ];
      return DecoratedBox(
        decoration: capsule
            ? BoxDecoration(borderRadius: radius, boxShadow: menuShadows)
            : kCornerDecoration(borderRadius: radius, shadows: menuShadows),
        child: clipped,
      );
    }
    return CustomPaint(
      painter: _OuterShadowPainter(
        radius.resolve(Directionality.of(context)),
        shadow,
        capsule: capsule,
      ),
      child: clipped,
    );
  }
}

class _GlassRimPainter extends CustomPainter {
  const _GlassRimPainter(
    this.radius,
    this.top,
    this.bottom, {
    this.capsule = false,
  });

  final BorderRadius radius;
  final Color top, bottom;
  final bool capsule;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final strokeRect = rect.deflate(KLiquid.rimStroke / 2);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, bottom],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = KLiquid.rimStroke;
    if (capsule) {
      canvas.drawRRect(radius.toRRect(strokeRect), paint);
    } else {
      canvas.drawRSuperellipse(kToRSuperellipse(radius, strokeRect), paint);
    }
  }

  @override
  bool shouldRepaint(_GlassRimPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      top != oldDelegate.top ||
      bottom != oldDelegate.bottom ||
      capsule != oldDelegate.capsule;
}

class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter(this.radius, this.shadow, {this.capsule = false});

  final BorderRadius radius;
  final BoxShadow shadow;
  final bool capsule;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final shadowRect = rect.shift(shadow.offset).inflate(shadow.spreadRadius);
    if (shadowRect.isEmpty) return;
    final pad =
        shadow.blurRadius * 2 +
        shadow.offset.distance +
        shadow.spreadRadius.abs() +
        2;
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(pad));
    if (capsule) {
      clip.addRRect(radius.toRRect(rect));
    } else {
      clip.addRSuperellipse(kToRSuperellipse(radius, rect));
    }
    final paint = Paint()
      ..color = shadow.color
      ..maskFilter = shadow.blurSigma > 0
          ? drawing.MaskFilter.blur(drawing.BlurStyle.normal, shadow.blurSigma)
          : null;
    canvas.save();
    canvas.clipPath(clip);
    if (capsule) {
      canvas.drawRRect(radius.toRRect(shadowRect), paint);
    } else {
      canvas.drawRSuperellipse(kToRSuperellipse(radius, shadowRect), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      shadow != oldDelegate.shadow ||
      capsule != oldDelegate.capsule;
}

/// 工作区与弹窗共用的遮罩。裁剪只覆盖遮罩所在的视口。
class KModalScrim extends StatelessWidget {
  const KModalScrim({
    super.key,
    this.onDismiss,
    this.dismissible = true,
    this.semanticsLabel,
    this.progress = 1.0,
    this.active = false,
  });

  final VoidCallback? onDismiss;
  final bool dismissible;
  final String? semanticsLabel;
  final double progress;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final t = progress.clamp(0.0, 1.0);
    final nested = KGlassSurface.isNestedBlur(context);
    final barrier = ModalBarrier(
      dismissible: dismissible,
      onDismiss: onDismiss,
      color: nested
          ? Colors.transparent
          : Color.lerp(Colors.transparent, ui.colors.scrim, t),
      semanticsLabel: semanticsLabel,
    );
    if (!ui.liquid || nested) {
      return barrier;
    }
    final sigma = KLiquid.backdropBlur * t;
    return ClipRect(
      child: BackdropFilter(
        enabled: active || sigma > 0,
        filter: drawing.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: drawing.TileMode.clamp,
        ),
        child: barrier,
      ),
    );
  }
}
