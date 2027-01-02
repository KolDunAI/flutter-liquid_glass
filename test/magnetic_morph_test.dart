import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('magnetic morph activation does not resize or move elements', (
    tester,
  ) async {
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.light),
        builder: (context, child) => GlassScope(
          palette: GlassPalette.of(context),
          child: MagneticPointerHost(child: child ?? const SizedBox.shrink()),
        ),
        home: Material(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassButton(
                  icon: Icons.touch_app,
                  tooltip: 'Tap',
                  label: 'Tap',
                  onPressed: () => presses++,
                ),
                const SizedBox(height: 24),
                const GlassCard(
                  child: SizedBox(
                    width: 200,
                    height: 60,
                    child: Center(child: Text('card')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final buttonCenter = tester.getCenter(find.byType(GlassButton));
    final buttonSize = tester.getSize(find.byType(GlassButton));
    final cardCenter = tester.getCenter(find.byType(GlassCard));
    final cardSize = tester.getSize(find.byType(GlassCard));

    // Press and hold: morph activates (spring runs), geometry must not jump.
    final gesture = await tester.startGesture(buttonCenter);
    await tester.pump(const Duration(milliseconds: 60));
    // Slide the pointer: button attracts by shift+scale (visual only).
    await gesture.moveTo(buttonCenter + const Offset(16, 0));
    await tester.pump(const Duration(milliseconds: 120));

    // Layout size is stable (visual shift/scale only, ≤10px toward finger);
    // the card does not morph at all.
    expect(tester.getSize(find.byType(GlassButton)), buttonSize);
    expect(
      (tester.getCenter(find.byType(GlassButton)) - buttonCenter).distance,
      lessThanOrEqualTo(10),
    );
    expect(tester.getCenter(find.byType(GlassCard)), cardCenter);
    expect(tester.getSize(find.byType(GlassCard)), cardSize);
    expect(tester.takeException(), isNull);

    // Release: the tap still lands on the button (interaction not broken),
    // exactly once (detector tap, not proximity).
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 900));
    expect(presses, 1);
    // Settled back to identity transform.
    expect(
      (tester.getCenter(find.byType(GlassButton)) - buttonCenter).distance,
      lessThanOrEqualTo(2),
    );
  });

  testWidgets('press just outside a button does not activate it', (
    tester,
  ) async {
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.light),
        builder: (context, child) => GlassScope(
          palette: GlassPalette.of(context),
          child: MagneticPointerHost(child: child ?? const SizedBox.shrink()),
        ),
        home: Material(
          child: Center(
            child: GlassButton(
              icon: Icons.touch_app,
              tooltip: 'Tap',
              label: 'Tap',
              onPressed: () => presses++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final size = tester.getSize(find.byType(GlassButton));
    final center = tester.getCenter(find.byType(GlassButton));
    // Finger lands 8px LEFT of the button bounds (outside its hit rect),
    // still within the tightened proximity zone.
    final outside = Offset(center.dx - size.width / 2 - 8, center.dy);
    final gesture = await tester.startGesture(outside);
    // Pump frame-by-frame (16ms), like a real 60Hz device: the spring
    // integrates at most 50ms per tick.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Buttons press only when the touch is on them (no proximity press).
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(presses, 0);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 120));
    expect(presses, 0);
    // In the button's 48 dp layout box but outside its visible shape.
    final face = tester.getRect(find.byType(GlassButton));
    await tester.tapAt(Offset(face.center.dx, face.top + 1));
    await tester.pump(const Duration(milliseconds: 120));
    expect(presses, 0);
    // On the button: presses.
    await tester.tapAt(face.center);
    await tester.pump(const Duration(milliseconds: 120));
    expect(presses, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('press just outside a segment tab does not select it', (
    tester,
  ) async {
    var selected = 1;
    var fires = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.light),
        builder: (context, child) => GlassScope(
          palette: GlassPalette.of(context),
          child: MagneticPointerHost(child: child ?? const SizedBox.shrink()),
        ),
        home: Material(
          child: Center(
            child: SizedBox(
              width: 320,
              child: GlassSegmented<int>(
                value: selected,
                onChanged: (v) {
                  selected = v;
                  fires++;
                },
                items: const [
                  (
                    value: 0,
                    icon: Icons.looks_one,
                    label: 'One',
                    showLabel: true,
                  ),
                  (
                    value: 1,
                    icon: Icons.looks_two,
                    label: 'Two',
                    showLabel: true,
                  ),
                  (
                    value: 2,
                    icon: Icons.looks_3,
                    label: 'Three',
                    showLabel: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final firstInk = find.byType(InkWell).first;
    final topLeft = tester.getTopLeft(firstInk);
    final centerY = tester.getCenter(firstInk).dy;
    final outside = Offset(topLeft.dx - 6, centerY);
    final gesture = await tester.startGesture(outside);
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(selected, 1);
    expect(fires, 0);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 120));
    expect(fires, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nearest weight transitions smoothly between buttons', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.light),
        builder: (context, child) => GlassScope(
          palette: GlassPalette.of(context),
          child: MagneticPointerHost(child: child ?? const SizedBox.shrink()),
        ),
        home: Material(
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassButton(
                  pinnable: true,
                  icon: Icons.looks_one,
                  tooltip: 'A',
                  small: true,
                  flat: true,
                  onPressed: () {},
                ),
                const SizedBox(width: 6),
                GlassButton(
                  pinnable: true,
                  icon: Icons.looks_two,
                  tooltip: 'B',
                  small: true,
                  flat: true,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    double scaleOf(int i) {
      final t = tester.widget<Transform>(
        find
            .descendant(
              of: find.byType(MagneticMorph).at(i),
              matching: find.byType(Transform),
            )
            .first,
      );
      final s = t.transform.storage;
      return math.sqrt(s[0] * s[0] + s[1] * s[1]);
    }

    final a = tester.getCenter(find.byType(GlassButton).at(0));
    final b = tester.getCenter(find.byType(GlassButton).at(1));
    final gesture = await tester.startGesture(a);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    var prev = scaleOf(0);
    expect(prev, greaterThan(1.12)); // nearest: full growth

    // Slide finger A -> B in small steps: A's scale must decay smoothly,
    // with no single-frame snap (the old hard winner switch dropped it
    // by ~0.2 in one frame - the visible double blink on deselection).
    // Strict winner-take-all (only the nearest element attracts) with a
    // smoothed weight: the handover eases out over a few ticks, so the
    // per-tick drop stays small.
    for (var step = 1; step <= 8; step++) {
      final pos = Offset(
        a.dx + (b.dx - a.dx) * step / 8,
        a.dy + (b.dy - a.dy) * step / 8,
      );
      await gesture.moveTo(pos);
      await tester.pump(const Duration(milliseconds: 16));
      final now = scaleOf(0);
      expect(now, lessThanOrEqualTo(prev + 0.01), reason: 'step $step');
      expect(prev - now, lessThanOrEqualTo(0.07), reason: 'drop step $step');
      prev = now;
    }
    // Let the smoothed pointer settle at B, then A fully hands over.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scaleOf(0), lessThan(1.06));
    expect(scaleOf(1), greaterThan(1.12));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pointer spring settles at a low frame rate', (tester) async {
    await tester.pumpWidget(
      const MagneticPointerHost(
        child: SizedBox.expand(child: ColoredBox(color: Color(0xFF000000))),
      ),
    );
    final mp = MagneticPointer.instance;
    final finger = await tester.startGesture(const Offset(100, 100));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(mp.amount, inInclusiveRange(0, 1.2));
    }
    expect(mp.amount, closeTo(0.9, 0.05));
    await finger.up();
    await tester.pumpAndSettle();
    expect(mp.amount, 0);
  });

  testWidgets('a resting cursor needs no frames, leaving the window lets go', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MagneticPointerHost(
        child: SizedBox.expand(child: ColoredBox(color: Color(0xFF000000))),
      ),
    );
    final mp = MagneticPointer.instance;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 100));
    await mouse.moveTo(const Offset(120, 100));
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    expect(mp.amount, closeTo(0.4, 0.01));
    expect(tester.binding.hasScheduledFrame, isFalse);

    await mouse.removePointer();
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    expect(mp.amount, 0);
  });
}
