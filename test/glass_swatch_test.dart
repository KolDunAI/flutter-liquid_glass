import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a swatch is seen on a background of its own colour', (t) async {
    for (final palette in [GlassPalette.light, GlassPalette.dark]) {
      for (final color in const [
        Color(0xFFFFFFFF),
        Color(0xFF000000),
        Color(0xFF808080),
      ]) {
        final key = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            theme: buildTheme(palette),
            builder: (context, child) =>
                GlassScope(palette: palette, child: child!),
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: Container(
                  color: color,
                  padding: const EdgeInsets.all(10),
                  child: GlassSwatch.color(color, width: 26, height: 26),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final data = await t.runAsync(() async {
          final image = await box.toImage();
          return image.toByteData(format: ui.ImageByteFormat.rawRgba);
        });
        int red(int x, int y) => data!.getUint8((y * 46 + x) * 4);
        final own = (color.r * 255).round();
        // the biggest difference on the way in, from each of the four sides
        for (final at in <(int, int) Function(int)>[
          (i) => (i, 23),
          (i) => (45 - i, 23),
          (i) => (23, i),
          (i) => (23, 45 - i),
        ]) {
          var most = 0;
          for (var i = 8; i < 14; i++) {
            final (x, y) = at(i);
            final d = (red(x, y) - own).abs();
            if (d > most) most = d;
          }
          expect(most, greaterThan(50), reason: '$color ${palette.isDark}');
        }
      }
    }
  });
}
