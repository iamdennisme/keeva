import 'package:flutter/painting.dart';

/// 构建 Apple `.continuous` 风格连续曲率圆角边框。
RoundedSuperellipseBorder kCornerShape(
  BorderRadiusGeometry borderRadius, {
  BorderSide side = BorderSide.none,
}) => RoundedSuperellipseBorder(borderRadius: borderRadius, side: side);

/// 构建使用连续曲率圆角的装饰（填充、渐变、阴影与等宽描边）。
ShapeDecoration kCornerDecoration({
  Color? color,
  Gradient? gradient,
  List<BoxShadow>? shadows,
  required BorderRadiusGeometry borderRadius,
  BorderSide side = BorderSide.none,
}) => ShapeDecoration(
  color: gradient == null ? color : null,
  gradient: gradient,
  shadows: shadows,
  shape: kCornerShape(borderRadius, side: side),
);

/// 将已解析的 [BorderRadius] 转为连续曲率 [RSuperellipse]，用于 Canvas 绘制与裁剪。
RSuperellipse kToRSuperellipse(BorderRadius radius, Rect rect) =>
    RSuperellipse.fromLTRBAndCorners(
      rect.left,
      rect.top,
      rect.right,
      rect.bottom,
      topLeft: radius.topLeft,
      topRight: radius.topRight,
      bottomRight: radius.bottomRight,
      bottomLeft: radius.bottomLeft,
    );
