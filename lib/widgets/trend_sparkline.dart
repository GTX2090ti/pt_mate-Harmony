import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 轻量趋势折线图（无第三方依赖，鸿蒙构建零成本）。
///
/// [values] 为时间升序的数值序列；空或单点时显示占位文案。
/// 自动按最大值归一化；线条下方带渐变填充。
class TrendSparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  final double height;
  final double strokeWidth;

  const TrendSparkline({
    super.key,
    required this.values,
    required this.color,
    this.height = 36,
    this.strokeWidth = 1.6,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _TrendSparklinePainter(
          values: values,
          color: color,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

class _TrendSparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final double strokeWidth;

  _TrendSparklinePainter({
    required this.values,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final maxValue = values.reduce(math.max);
    final floor = math.max(0.0, values.reduce(math.min));
    final span = (maxValue - floor) <= 0
        ? (maxValue <= 0 ? 1.0 : maxValue * 0.2)
        : (maxValue - floor);

    final n = values.length;
    double x(int i) => n == 1
        ? size.width / 2
        : (i / (n - 1)) * (size.width - strokeWidth) + strokeWidth / 2;
    double y(double v) =>
        size.height -
        strokeWidth -
        ((v - floor) / span) * (size.height - 2 * strokeWidth);

    if (n == 1) {
      final p = Offset(x(0), y(values[0]));
      canvas.drawCircle(p, strokeWidth + 0.6, Paint()..color = color);
      return;
    }

    final points = <Offset>[
      for (var i = 0; i < n; i++) Offset(x(i), y(values[i])),
    ];

    // 渐变填充
    final fillPath = Path()
      ..moveTo(points.first.dx, size.height)
      ..addPolygon(points, false)
      ..lineTo(points.last.dx, size.height)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.25), color.withValues(alpha: 0.02)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    // 折线
    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(Path()..addPolygon(points, false), linePaint);

    // 最新点圆点
    canvas.drawCircle(points.last, strokeWidth + 0.8, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _TrendSparklinePainter oldDelegate) =>
      oldDelegate.values.length != values.length ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      !_listEquals(oldDelegate.values, values);

  static bool _listEquals(List<double> a, List<double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
