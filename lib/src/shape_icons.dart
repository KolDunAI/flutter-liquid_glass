import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Нарисованные значки фигур, которых нет среди стандартных: дуга, слот.
enum ShapeIcon { arc3pt, arcCenter, slot, arcSlot }

class ShapeIconPainter extends CustomPainter {
  ShapeIconPainter(this.shape, this.color);
  final ShapeIcon shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.09
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..color = color;
    final c = Offset(s / 2, s / 2);
    switch (shape) {
      case ShapeIcon.arc3pt:
        // дуга с тремя точками
        final r = s * 0.44;
        final ctr = Offset(s / 2, s * 0.86);
        canvas.drawArc(
          Rect.fromCircle(center: ctr, radius: r),
          math.pi * 1.1,
          math.pi * 0.8,
          false,
          p,
        );
        for (final a in [math.pi * 1.1, math.pi * 1.5, math.pi * 1.9]) {
          canvas.drawCircle(
            ctr + Offset(math.cos(a), math.sin(a)) * r,
            s * 0.08,
            dot,
          );
        }
      case ShapeIcon.arcCenter:
        // дуга и её центр
        final r = s * 0.64;
        final ctr = Offset(s * 0.16, s * 0.84);
        canvas.drawArc(
          Rect.fromCircle(center: ctr, radius: r),
          -math.pi / 2,
          math.pi / 2,
          false,
          p,
        );
        canvas.drawCircle(ctr, s * 0.08, dot);
        final thin = Paint()
          ..color = color.withValues(alpha: 0.6)
          ..strokeWidth = s * 0.05;
        canvas.drawLine(ctr, ctr + Offset(0, -r), thin);
      case ShapeIcon.slot:
        // «стадион»: две полуокружности и прямые
        final h = s * 0.18;
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: s * 0.84, height: h * 2),
          Radius.circular(h),
        );
        canvas.drawRRect(r, p);
      case ShapeIcon.arcSlot:
        final ctr = Offset(s / 2, s * 0.85);
        const a0 = math.pi * 1.15, sw = math.pi * 0.7;
        final rm = s * 0.48, h = s * 0.12;
        final path = Path()
          ..addArc(Rect.fromCircle(center: ctr, radius: rm + h), a0, sw)
          ..arcTo(
            Rect.fromCircle(
              center: ctr + Offset(math.cos(a0 + sw), math.sin(a0 + sw)) * rm,
              radius: h,
            ),
            a0 + sw,
            math.pi,
            false,
          )
          ..arcTo(
            Rect.fromCircle(center: ctr, radius: rm - h),
            a0 + sw,
            -sw,
            false,
          )
          ..arcTo(
            Rect.fromCircle(
              center: ctr + Offset(math.cos(a0), math.sin(a0)) * rm,
              radius: h,
            ),
            a0 + math.pi,
            math.pi,
            false,
          );
        canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(ShapeIconPainter o) =>
      o.shape != shape || o.color != color;
}
