import 'dart:math' as math;
import 'dart:ui' as drawing;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../theme/theme.dart';
import 'k_context.dart';
import 'k_tooltip.dart';

class KTotpRing extends StatelessWidget {
  const KTotpRing({
    super.key,
    required this.remainingSeconds,
    required this.period,
    required this.urgent,
    this.size = KControlShared.totpRing,
    this.onSelectedSurface = false,
  });

  final int remainingSeconds;
  final int period;
  final bool urgent;
  final double size;
  final bool onSelectedSurface;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final colors = ui.colors;
    final safePeriod = period > 0 ? period : 1;
    final clamped = remainingSeconds.clamp(0, safePeriod);
    final progress = clamped / safePeriod;
    final active = urgent
        ? (onSelectedSurface ? colors.onErrorContainer : colors.error)
        : (onSelectedSurface ? colors.onPrimaryContainer : colors.teal);
    final track = urgent
        ? (onSelectedSurface
              ? colors.onErrorContainer.withValues(
                  alpha: KStateOpacity.selectionRim,
                )
              : colors.error.withValues(alpha: KStateOpacity.selectionRim))
        : (onSelectedSurface
              ? colors.onPrimaryContainer.withValues(
                  alpha: KStateOpacity.selectionRim,
                )
              : colors.teal.withValues(alpha: KStateOpacity.selectionRim));
    final dpr =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1.0;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final label = l10n.uiTotpRemainingSeconds(remainingSeconds);
    return KTooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _TotpRingPainter(
              progress: progress,
              activeColor: active,
              trackColor: track,
              strokeWidth: KStroke.focus,
              devicePixelRatio: dpr,
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(KStroke.focus * 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$remainingSeconds',
                    maxLines: 1,
                    softWrap: false,
                    style: ui
                        .style(KTypeTokens.totpRingLabel, color: active)
                        .copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _maxTotpPyramidTexels = 512;
const _maxTotpArcCacheEntries = 128;
const _totpSweepQuantization = 720;

typedef _TotpArcKey = (int, int, double, double, double, int);

final _totpArcCache = <_TotpArcKey, drawing.Image>{};

final Type _nativeTotpCanvasType = () {
  final recorder = drawing.PictureRecorder();
  final type = Canvas(recorder).runtimeType;
  recorder.endRecording().dispose();
  return type;
}();

void _disposeTotpMaskAfterFrame(drawing.Image image) {
  final binding = WidgetsBinding.instance;
  if (binding.schedulerPhase != SchedulerPhase.idle) {
    SchedulerBinding.instance.addPostFrameCallback((_) => image.dispose());
  } else {
    image.dispose();
  }
}

class _TotpRingPainter extends CustomPainter {
  const _TotpRingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
    required this.strokeWidth,
    this.devicePixelRatio = 1.0,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;
  final double strokeWidth;
  final double devicePixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(
      0.0,
      (math.min(size.width, size.height) - strokeWidth) / 2,
    );
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);
    if (progress <= 0 || activeColor.a <= 0) return;
    final clampedProgress = progress.clamp(0.0, 1.0);
    if (canvas.runtimeType != _nativeTotpCanvasType) {
      _paintArcVector(canvas, center, radius, clampedProgress, activeColor);
      return;
    }
    final dpr = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
    final physW = math.max(1, (size.width * dpr).round());
    final physH = math.max(1, (size.height * dpr).round());
    final padPhys = math.max(1, dpr.round());
    final paddedW = physW + 2 * padPhys;
    final paddedH = physH + 2 * padPhys;
    final maxDim = math.max(paddedW, paddedH);
    if (maxDim * 2 > _maxTotpPyramidTexels) {
      _paintArcVector(canvas, center, radius, clampedProgress, activeColor);
      return;
    }
    final sweepSteps = math.max(
      1,
      (clampedProgress * _totpSweepQuantization).round(),
    );
    final texW = paddedW * 2;
    final texH = paddedH * 2;
    final key = (texW, texH, size.width, size.height, strokeWidth, sweepSteps);
    var mask = _totpArcCache.remove(key);
    if (mask == null) {
      mask = _rasterizeArcMask(
        canvas,
        size,
        center,
        radius,
        sweepSteps / _totpSweepQuantization,
        physW,
        physH,
        padPhys,
        twoStage: maxDim * 4 <= _maxTotpPyramidTexels,
      );
      if (_totpArcCache.length >= _maxTotpArcCacheEntries) {
        final evicted = _totpArcCache.remove(_totpArcCache.keys.first);
        if (evicted != null) _disposeTotpMaskAfterFrame(evicted);
      }
    }
    _totpArcCache[key] = mask;
    final padX = padPhys * size.width / physW;
    final padY = padPhys * size.height / physH;
    canvas.drawImageRect(
      mask,
      Rect.fromLTWH(0, 0, texW.toDouble(), texH.toDouble()),
      Rect.fromLTWH(
        -padX,
        -padY,
        size.width + 2 * padX,
        size.height + 2 * padY,
      ),
      Paint()
        ..filterQuality = FilterQuality.low
        ..colorFilter = ColorFilter.mode(activeColor, BlendMode.srcIn),
    );
  }

  drawing.Image _rasterizeArcMask(
    Canvas _,
    Size size,
    Offset center,
    double radius,
    double normalizedSweep,
    int physW,
    int physH,
    int padPhys, {
    required bool twoStage,
  }) {
    final w2 = (physW + 2 * padPhys) * 2;
    final h2 = (physH + 2 * padPhys) * 2;
    if (!twoStage) {
      final recorder = drawing.PictureRecorder();
      final maskCanvas = Canvas(recorder);
      maskCanvas.translate((padPhys * 2).toDouble(), (padPhys * 2).toDouble());
      maskCanvas.scale((physW * 2) / size.width, (physH * 2) / size.height);
      _paintArcVector(
        maskCanvas,
        center,
        radius,
        normalizedSweep,
        const Color(0xFFFFFFFF),
      );
      final picture = recorder.endRecording();
      final image = picture.toImageSync(w2, h2);
      picture.dispose();
      return image;
    }
    final w4 = w2 * 2;
    final h4 = h2 * 2;
    final rec4 = drawing.PictureRecorder();
    final c4 = Canvas(rec4);
    c4.translate((padPhys * 4).toDouble(), (padPhys * 4).toDouble());
    c4.scale((physW * 4) / size.width, (physH * 4) / size.height);
    _paintArcVector(
      c4,
      center,
      radius,
      normalizedSweep,
      const Color(0xFFFFFFFF),
    );
    final pic4 = rec4.endRecording();
    final img4 = pic4.toImageSync(w4, h4);
    pic4.dispose();

    final rec2 = drawing.PictureRecorder();
    final c2 = Canvas(rec2);
    c2.drawImageRect(
      img4,
      Rect.fromLTWH(0, 0, w4.toDouble(), h4.toDouble()),
      Rect.fromLTWH(0, 0, w2.toDouble(), h2.toDouble()),
      Paint()..filterQuality = FilterQuality.low,
    );
    final pic2 = rec2.endRecording();
    final img2 = pic2.toImageSync(w2, h2);
    pic2.dispose();
    img4.dispose();
    return img2;
  }

  void _paintArcVector(
    Canvas canvas,
    Offset center,
    double radius,
    double normalizedSweep,
    Color color,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      normalizedSweep * 2 * math.pi,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _TotpRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.devicePixelRatio != devicePixelRatio;
}
