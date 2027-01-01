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

  tearDown(() => light.angle.value = GlassLight.restAngle);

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
    const rest = GlassLight.restAngle;
    expect(await alpha(rest), greaterThan(150));
    expect(await alpha(rest + math.pi), greaterThan(150));
    expect(await alpha(rest + math.pi / 2), lessThan(60));

    light.angle.value = rest + math.pi / 2;
    await tester.pump();
    expect(await alpha(rest), lessThan(60));
    expect(await alpha(rest + math.pi / 2), greaterThan(150));
  });

  testWidgets('without shimmer the rim has one colour', (tester) async {
    await show(tester, shimmer: false);
    final alpha = sampler(tester);
    for (var i = 0; i < 8; i++) {
      expect(await alpha(i * math.pi / 4 + 0.1), closeTo(0x40, 3));
    }
  });

  testWidgets('glint turns to the finger and comes back', (tester) async {
    await show(tester);
    final alpha = sampler(tester);
    // across the resting light, so the finger has to turn it
    const side = GlassLight.restAngle + math.pi / 2;
    final before = await alpha(side);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(GlassRim)) + Offset.fromDirection(side, 30),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(await alpha(side), greaterThan(150));
    await finger.up();
    await tester.pumpAndSettle();
    expect(await alpha(side), closeTo(before, 3));
  });

  testWidgets('reduced motion keeps the light still', (tester) async {
    await show(tester, still: true);
    final alpha = sampler(tester);
    light.angle.value = GlassLight.restAngle + math.pi / 2;
    await tester.pump();
    expect(await alpha(GlassLight.restAngle), greaterThan(150));
  });

  test('tilt turns the light, tremor does not', () {
    light.applyGravity(0, 0);
    final flat = light.angle.value;
    light.applyGravity(0.05, 0.05);
    expect(light.angle.value, flat);
    for (var i = 0; i < 40; i++) {
      light.applyGravity(5, 0);
    }
    expect(light.angle.value, greaterThan(flat + 0.5));
  });

  testWidgets('a finger lights only the near edge of a panel', (tester) async {
    Widget panel() => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(devicePixelRatio: 1),
        child: MagneticPointerHost(
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: const GlassRim(
                panel: true,
                radius: 20,
                width: 2,
                color: Color(0x40FFFFFF),
                child: SizedBox(width: 600, height: 400),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(panel());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    Future<int> alphaAt(int x, int y) async {
      final data = (await tester.runAsync<ByteData?>(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage();
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      }))!;
      return data.getUint8((y * 600 + x) * 4 + 3);
    }

    // the glint runs along the top side, the middle stays empty
    expect(await alphaAt(60, 0), greaterThan(await alphaAt(540, 0) + 60));
    expect(await alphaAt(300, 200), 0);

    final before = await alphaAt(540, 0);
    final far = await alphaAt(60, 399);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byType(GlassRim)) + const Offset(540, 20),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(await alphaAt(540, 0), greaterThan(before + 60));
    expect(await alphaAt(60, 399), closeTo(far, 2));
    await finger.up();
    await tester.pumpAndSettle();
    expect(await alphaAt(540, 0), closeTo(before, 2));
  });

  testWidgets('a dialog takes the pointer light from the screen below', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = GlobalKey();
    final dialog = GlobalKey();
    Widget rim(GlobalKey key, Size size) => Center(
      child: RepaintBoundary(
        key: key,
        child: GlassRim(
          panel: true,
          radius: 20,
          width: 2,
          color: const Color(0x40FFFFFF),
          child: SizedBox.fromSize(size: size),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MagneticPointerHost(child: child!),
        home: rim(page, const Size(600, 420)),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    showDialog<void>(
      context: page.currentContext!,
      builder: (_) => rim(dialog, const Size(600, 400)),
    );
    await tester.pumpAndSettle();
    Future<int> topAt(GlobalKey key, int x) async {
      final data = (await tester.runAsync<ByteData?>(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage();
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      }))!;
      return data.getUint8(x * 4 + 3);
    }

    final pageBefore = await topAt(page, 540);
    final dialogBefore = await topAt(dialog, 540);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byKey(dialog)) + const Offset(540, 10),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    expect(await topAt(dialog, 540), greaterThan(dialogBefore + 60));
    expect(await topAt(page, 540), closeTo(pageBefore, 2));
    await finger.up();
    await tester.pumpAndSettle();
  });
}
