import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

const _ratio = 3.0;

void main() {
  final light = GlassLight.instance;
  final key = GlobalKey();

  tearDown(() => light.tilt.value = 0);

  Future<void> show(
    WidgetTester tester, {
    bool shimmer = true,
    bool still = false,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(
            devicePixelRatio: _ratio,
            disableAnimations: still,
          ),
          child: MagneticPointerHost(
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: GlassRim(
                  radius: 20,
                  width: 2,
                  color: const Color(0x40FFFFFF),
                  shimmer: shimmer,
                  child: const SizedBox.square(dimension: 40),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // the shader asset loads in real time
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
  }

  /// Rim opacity at [angle] on the contour (y down).
  Future<int> Function(double angle) sampler(WidgetTester tester) {
    return (angle) async {
      final data = (await tester.runAsync<ByteData?>(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: _ratio);
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      }))!;
      final side = (40 * _ratio).round();
      int at(double v) => ((20 + 19 * v) * _ratio).floor();
      final x = at(math.cos(angle)), y = at(math.sin(angle));
      return data.getUint8((y * side + x) * 4 + 3);
    };
  }

  testWidgets('rim is bright towards the light and fades across it', (
    tester,
  ) async {
    await show(tester);
    final alpha = sampler(tester);
    final rest = GlassLight.restAngle;
    expect(await alpha(rest), greaterThan(100));
    expect(await alpha(rest + math.pi), greaterThan(100));
    expect(await alpha(rest + math.pi / 2), lessThan(75));

    light.tilt.value = math.pi / 2;
    await tester.pump();
    expect(await alpha(rest), lessThan(75));
    expect(await alpha(rest + math.pi / 2), greaterThan(100));
  });

  testWidgets('without shimmer the rim has one colour', (tester) async {
    await show(tester, shimmer: false);
    final alpha = sampler(tester);
    for (var i = 0; i < 8; i++) {
      expect(await alpha(i * math.pi / 4 + 0.1), closeTo(0x40, 3));
    }
  });

  testWidgets('the finger does not move the glint', (tester) async {
    await show(tester);
    final alpha = sampler(tester);
    final side = GlassLight.restAngle + math.pi / 2;
    final before = await alpha(side);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(GlassRim)) + Offset.fromDirection(side, 30),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(light.angle, GlassLight.restAngle);
    expect(await alpha(side), closeTo(before, 3));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion keeps the light still', (tester) async {
    await show(tester, still: true);
    final alpha = sampler(tester);
    light.tilt.value = math.pi / 2;
    await tester.pump();
    expect(await alpha(GlassLight.restAngle), greaterThan(100));
  });

  test('tilt turns the light, tremor does not', () {
    light.applyGravity(0, 0);
    final flat = light.angle;
    light.applyGravity(0.05, 0.05);
    expect(light.angle, flat);
    for (var i = 0; i < 40; i++) {
      light.applyGravity(5, 0);
    }
    expect(light.angle, greaterThan(flat + 0.2));
    // settled: a hand that only holds the phone asks for no frames
    for (var i = 0; i < 60; i++) {
      light.applyGravity(5, 0);
    }
    var moves = 0;
    void count() => moves++;
    light.tilt.addListener(count);
    for (var i = 0; i < 100; i++) {
      light.applyGravity(5 + (i % 7 - 3) * 0.1, (i % 5 - 2) * 0.1);
    }
    light.tilt.removeListener(count);
    expect(moves, 0);
  });
}
