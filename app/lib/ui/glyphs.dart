// pubspec 无 svg 包，用最小 SVG path 解析 + CustomPainter 绘制，不加依赖。

import 'dart:math' as math;
import 'dart:ui' as drawing;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

part 'glyphs.g.dart';

sealed class _Fill {
  const _Fill();
  void drawFill(Canvas canvas, Paint paint, Color color, Rect bounds);
  void drawOutline(Canvas canvas, Paint paint, Color color);
}

/// SVG 组的不透明度在所有子路径合成后应用。
class _FillGroup extends _Fill {
  const _FillGroup(this.opacity, this.children);
  final double opacity;
  final List<_Fill> children;

  @override
  void drawFill(Canvas canvas, Paint paint, Color color, Rect bounds) {
    canvas.saveLayer(bounds, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
    for (final child in children) {
      child.drawFill(canvas, paint, color, bounds);
    }
    canvas.restore();
  }

  @override
  void drawOutline(Canvas canvas, Paint paint, Color color) {
    for (final child in children) {
      child.drawOutline(canvas, paint, color);
    }
  }
}

sealed class _Shape extends _Fill {
  const _Shape({this.width, this.opacity = 1});
  final double? width;
  final double opacity;
  Path path();

  @override
  void drawFill(Canvas canvas, Paint paint, Color color, Rect bounds) {
    paint.color = color.withValues(alpha: color.a * opacity);
    canvas.drawPath(path(), paint);
  }

  @override
  void drawOutline(Canvas canvas, Paint paint, Color color) {
    paint.color = color.withValues(alpha: color.a * opacity);
    canvas.drawPath(path(), paint);
  }
}

class _P extends _Shape {
  const _P(this.d, {super.width, super.opacity, this.evenOdd = false});
  final bool evenOdd;
  final String d;
  static final _cache = <String, Path>{};

  @override
  Path path() => _cache.putIfAbsent(
    '${evenOdd ? 'e' : 'n'}$d',
    () =>
        parseSvgPath(d)
          ..fillType = evenOdd ? PathFillType.evenOdd : PathFillType.nonZero,
  );
}

class _C extends _Shape {
  const _C(this.cx, this.cy, this.r, {super.width, super.opacity});
  final double cx, cy, r;
  @override
  Path path() =>
      Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
}

class _R extends _Shape {
  const _R(this.x, this.y, this.w, this.h, this.rx, {super.opacity});
  final double x, y, w, h, rx;
  @override
  Path path() => Path()
    ..addRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(rx)),
    );
}

typedef _GlyphDef = ({double viewBox, List<_Shape> stroke, List<_Fill> fill});

KIconPack _themePack(BuildContext context) =>
    Theme.of(context).extension<KeevaTokens>()?.iconPack ?? KIconPack.mingcute;

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(
    this.glyph, {
    super.key,
    this.size,
    this.color,
    this.filled = false,
  });
  final Glyph glyph;

  final bool filled;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final s = size ?? theme.size ?? KIconSize.fallback;
    final dpr =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1.0;
    return SizedBox.square(
      dimension: s,
      child: CustomPaint(
        painter: _GlyphPainter(
          _fixedGlyphs[glyph] ?? _packGlyphs[_themePack(context)]![glyph]!,
          color ??
              theme.color ??
              Theme.of(context).colorScheme.onSurfaceVariant,
          devicePixelRatio: dpr,
          filled: filled,
          outlineWhenUnfilled: glyph == Glyph.star,
        ),
      ),
    );
  }
}

class IdentityGlyphIcon extends StatelessWidget {
  const IdentityGlyphIcon(
    this.glyph, {
    super.key,
    this.size,
    this.color,
    this.pack,
  });
  final IdentityGlyph glyph;
  final KIconPack? pack;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final dpr =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1.0;
    return SizedBox.square(
      dimension: size ?? theme.size ?? KIconSize.md,
      child: CustomPaint(
        painter: _GlyphPainter(
          _packGlyphs[pack ?? _themePack(context)]![glyph.glyph]!,
          color ?? theme.color ?? Theme.of(context).colorScheme.onSurface,
          devicePixelRatio: dpr,
        ),
      ),
    );
  }
}

final _letterOrNumber = RegExp(r'[\p{L}\p{N}]\p{M}*', unicode: true);

/// 取标题里首个字母或数字及其组合音标；不取标点或表情。
String entryMonogram(String title) =>
    _letterOrNumber.firstMatch(title)?.group(0)?.toUpperCase() ?? '';

const _maxGlyphPyramidTexels = 512;
const _maxGlyphMaskCacheEntries = 256;

typedef _GlyphMaskKey = (_GlyphDef, int, int, double, double, bool, bool);

final _glyphMaskCache = <_GlyphMaskKey, drawing.Image>{};

final Type _nativeGlyphCanvasType = () {
  final recorder = drawing.PictureRecorder();
  final type = Canvas(recorder).runtimeType;
  recorder.endRecording().dispose();
  return type;
}();

void _disposeGlyphMaskAfterFrame(drawing.Image image) {
  final binding = WidgetsBinding.instance;
  if (binding.schedulerPhase != SchedulerPhase.idle) {
    SchedulerBinding.instance.addPostFrameCallback((_) => image.dispose());
  } else {
    image.dispose();
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(
    this.def,
    this.color, {
    this.devicePixelRatio = 1.0,
    this.filled = false,
    this.outlineWhenUnfilled = false,
  });
  final _GlyphDef def;
  final Color color;
  final double devicePixelRatio;
  final bool filled;
  final bool outlineWhenUnfilled;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || color.a <= 0) return;
    if (canvas.runtimeType != _nativeGlyphCanvasType) {
      _paintVector(canvas, size, color);
      return;
    }
    final dpr = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
    final physW = math.max(1, (size.width * dpr).round());
    final physH = math.max(1, (size.height * dpr).round());
    final padPhys = math.max(1, dpr.round());
    final paddedW = physW + 2 * padPhys;
    final paddedH = physH + 2 * padPhys;
    final maxDim = math.max(paddedW, paddedH);
    if (maxDim * 2 > _maxGlyphPyramidTexels) {
      _paintVector(canvas, size, color);
      return;
    }
    final texW = paddedW * 2;
    final texH = paddedH * 2;
    final key = (
      def,
      texW,
      texH,
      size.width,
      size.height,
      filled,
      outlineWhenUnfilled,
    );
    var mask = _glyphMaskCache.remove(key);
    if (mask == null) {
      mask = _rasterizeMask(
        canvas,
        size,
        physW,
        physH,
        padPhys,
        twoStage: maxDim * 4 <= _maxGlyphPyramidTexels,
      );
      if (_glyphMaskCache.length >= _maxGlyphMaskCacheEntries) {
        final evicted = _glyphMaskCache.remove(_glyphMaskCache.keys.first);
        if (evicted != null) _disposeGlyphMaskAfterFrame(evicted);
      }
    }
    _glyphMaskCache[key] = mask;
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
        ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
    );
  }

  /// Impeller `Picture.toImageSync` 不生成 mipmap（`mip_count == 1`），
  /// 先以 4x MSAA 渲染到 4x 纹理，再经一次精确 2x 双线性下采样得到 2x 缓存纹理；
  /// 上屏再做一次 2x 双线性采样，无需 mipmap 即可在 Impeller 上合成 64x 超采样覆盖率。
  drawing.Image _rasterizeMask(
    Canvas _,
    Size size,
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
      _paintVector(maskCanvas, size, const Color(0xFFFFFFFF));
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
    _paintVector(c4, size, const Color(0xFFFFFFFF));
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

  void _paintVector(Canvas canvas, Size size, Color targetColor) {
    final refSize = math.min(def.viewBox, KIconSize.navSlot);
    final opticalBoost = size.width > 0 && size.width < refSize
        ? math.sqrt(refSize / size.width)
        : 1.0;
    canvas.scale(size.width / def.viewBox, size.height / def.viewBox);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint();
    final bounds = Rect.fromLTWH(0, 0, def.viewBox, def.viewBox);
    for (final s in def.stroke) {
      final path = s.path();
      stroke.color = targetColor.withValues(alpha: targetColor.a * s.opacity);
      if (filled) canvas.drawPath(path, fill..color = stroke.color);
      final baseWidth =
          s.width ?? (filled ? KIconSize.fallbackStroke : KIconSize.stroke);
      stroke.strokeWidth = baseWidth * opticalBoost;
      canvas.drawPath(path, stroke);
    }
    final drawAsOutline =
        outlineWhenUnfilled &&
        !filled &&
        def.stroke.isEmpty &&
        def.fill.isNotEmpty;
    if (drawAsOutline) {
      stroke.strokeWidth = KIconSize.stroke * (def.viewBox / KIconSize.md);
      for (final shape in def.fill) {
        shape.drawOutline(canvas, stroke, targetColor);
      }
      return;
    }
    for (final shape in def.fill) {
      shape.drawFill(canvas, fill, targetColor, bounds);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.def != def ||
      old.color != color ||
      old.devicePixelRatio != devicePixelRatio ||
      old.filled != filled ||
      old.outlineWhenUnfilled != outlineWhenUnfilled;
}

final _token = RegExp(
  r'[MmLlHhVvAaZzCcSsQqTt]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?',
);
final _isCmd = RegExp(r'^[A-Za-z]$');

/// 解析支持的 SVG path 子集：M L H V A C S Q T Z（含相对形式）。
Path parseSvgPath(String d) {
  final tokens = _token.allMatches(d).map((m) => m.group(0)!).toList();
  final path = Path();
  var i = 0;
  var cmd = '';
  var cur = Offset.zero;
  var start = Offset.zero;
  Offset? cubicCtrl, quadCtrl;
  double n() => double.parse(tokens[i++]);
  bool flag() {
    // SVG permits adjacent flags and coordinates, e.g. “0110” for “0 1 10”.
    final token = tokens[i];
    final value = token[0];
    if (value != '0' && value != '1') {
      throw FormatException('Arc flag must be 0 or 1', d);
    }
    if (token.length == 1) {
      i++;
    } else {
      tokens[i] = token.substring(1);
    }
    return value == '1';
  }

  while (i < tokens.length) {
    if (_isCmd.hasMatch(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    final base = rel ? cur : Offset.zero;
    final op = cmd.toUpperCase();
    if (op != 'C' && op != 'S') cubicCtrl = null;
    if (op != 'Q' && op != 'T') quadCtrl = null;
    switch (op) {
      case 'M':
        cur = base + Offset(n(), n());
        start = cur;
        path.moveTo(cur.dx, cur.dy);
        cmd = rel ? 'l' : 'L';
      case 'L':
        cur = base + Offset(n(), n());
        path.lineTo(cur.dx, cur.dy);
      case 'H':
        cur = Offset((rel ? cur.dx : 0) + n(), cur.dy);
        path.lineTo(cur.dx, cur.dy);
      case 'V':
        cur = Offset(cur.dx, (rel ? cur.dy : 0) + n());
        path.lineTo(cur.dx, cur.dy);
      case 'A':
        final rx = n(), ry = n(), rot = n();
        final large = flag(), sweep = flag();
        cur = base + Offset(n(), n());
        path.arcToPoint(
          cur,
          radius: Radius.elliptical(rx, ry),
          rotation: rot,
          largeArc: large,
          clockwise: sweep,
        );
      case 'C':
        final c1 = base + Offset(n(), n());
        final c2 = base + Offset(n(), n());
        cur = base + Offset(n(), n());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, cur.dx, cur.dy);
        cubicCtrl = c2;
      case 'S':
        final c1 = cubicCtrl == null ? cur : cur * 2 - cubicCtrl;
        final c2 = base + Offset(n(), n());
        cur = base + Offset(n(), n());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, cur.dx, cur.dy);
        cubicCtrl = c2;
      case 'Q':
        final c = base + Offset(n(), n());
        cur = base + Offset(n(), n());
        path.quadraticBezierTo(c.dx, c.dy, cur.dx, cur.dy);
        quadCtrl = c;
      case 'T':
        final c = quadCtrl == null ? cur : cur * 2 - quadCtrl;
        cur = base + Offset(n(), n());
        path.quadraticBezierTo(c.dx, c.dy, cur.dx, cur.dy);
        quadCtrl = c;
      case 'Z':
        path.close();
        cur = start;
      default:
        throw FormatException('Unsupported SVG command: $cmd', d);
    }
  }
  return path;
}
