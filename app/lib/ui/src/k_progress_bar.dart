import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';
import 'k_context.dart';

/// Shared token-driven linear progress bar supporting determinate and
/// indeterminate states while respecting reduced-motion preferences.
class KProgressBar extends StatefulWidget {
  const KProgressBar({
    super.key,
    this.value,
    this.semanticLabel,
    this.semanticValue,
    this.color,
  });

  /// Progress fraction in `0.0..1.0`. When `null`, renders an indeterminate
  /// animated sweep (or a static indicator when animations are disabled).
  final double? value;
  final String? semanticLabel;
  final String? semanticValue;
  final Color? color;

  @override
  State<KProgressBar> createState() => _KProgressBarState();
}

class _KProgressBarState extends State<KProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: KDurations.fieldCopied,
  );
  late final Animation<AlignmentGeometry> _alignment = AlignmentTween(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(KProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.value == null) != (widget.value == null)) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.value == null && !_reduceMotion) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final fill = widget.color ?? c.primary;
    final trackFill = c.containerHigh;
    final radius = BorderRadius.circular(KRadius.pill);
    final highContrast = MediaQuery.highContrastOf(context);
    final rawValue = widget.value;
    final clamped = rawValue?.clamp(0.0, 1.0);
    final resolvedSemanticValue =
        widget.semanticValue ??
        (clamped != null ? '${(clamped * 100).round()}%' : null);

    final bar = DecoratedBox(
      decoration: kCornerDecoration(color: fill, borderRadius: radius),
    );

    final Widget indicator;
    if (clamped != null) {
      indicator = Align(
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: clamped,
          heightFactor: 1,
          child: clamped > 0 ? bar : const SizedBox.shrink(),
        ),
      );
    } else if (_reduceMotion) {
      indicator = Align(
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: KControlShared.reducedMotionSpinner,
          heightFactor: 1,
          child: bar,
        ),
      );
    } else {
      indicator = AnimatedBuilder(
        animation: _alignment,
        builder: (context, child) => Align(
          alignment: _alignment.value,
          child: FractionallySizedBox(
            widthFactor: KLayout.settingsPaletteRailFraction,
            heightFactor: 1,
            child: child,
          ),
        ),
        child: bar,
      );
    }

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: widget.semanticLabel,
      value: resolvedSemanticValue,
      child: SizedBox(
        height: KControlShared.strengthBarHeight,
        child: ClipRSuperellipse(
          borderRadius: radius,
          child: DecoratedBox(
            decoration: kCornerDecoration(
              color: trackFill,
              side: highContrast
                  ? BorderSide(color: c.outlineStrong, width: KStroke.border)
                  : BorderSide.none,
              borderRadius: radius,
            ),
            child: indicator,
          ),
        ),
      ),
    );
  }
}
