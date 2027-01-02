import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

class _Harness extends StatefulWidget {
  const _Harness();
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  int tool = 0;
  void pick(int i) => setState(() => tool = i);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            GlassButton(
              icon: Icons.brush,
              tooltip: 'T$i',
              flat: true,
              active: tool == i,
              onPressed: () => pick(i),
            ),
          ],
        ],
      ),
    );
  }
}

/// Сила внешнего свечения кнопки.
double _glowAlpha(WidgetTester tester, int index) => tester
    .renderObjectList<RenderLiquidSurface>(
      find.descendant(
        of: find.byType(GlassButton).at(index),
        matching: find.byElementPredicate(
          (e) => e.renderObject is RenderLiquidSurface,
        ),
      ),
    )
    .first
    .debugHalo;

void main() {
  testWidgets('deselection glow fades smoothly, no single-frame pop', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.dark),
        builder: (context, child) => GlassScope(
          palette: GlassPalette.of(context),
          child: MagneticPointerHost(child: child ?? const SizedBox.shrink()),
        ),
        home: const Material(child: _Harness()),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    final full = _glowAlpha(tester, 0);
    expect(full, greaterThan(0.2), reason: 'active glow baseline');

    final alphas = <double>[];
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(GlassButton).at(1)),
    );
    for (var f = 0; f < 30; f++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (f == 8) await gesture.up();
      alphas.add(_glowAlpha(tester, 0));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(_glowAlpha(tester, 0), 0, reason: 'glow fully gone after settle');

    // Fade must pass through intermediate values (a real animation, not
    // a cut): BoxShadow.scale keeps color alpha, so a list-based shadow
    // swap popped 0.55 -> 0 in one frame (the visible "blink" on tool
    // switch). Require a smooth ramp: every step loses at most a third
    // of the previous alpha and several mid-fade frames exist.
    var prev = alphas.first;
    var midFrames = 0;
    for (final a in alphas) {
      expect(
        prev - a,
        lessThanOrEqualTo(full * 0.64),
        reason: 'pop in fade ramp',
      );
      if (a > full * 0.15 && a < full * 0.9) midFrames++;
      prev = a;
    }
    expect(midFrames, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });
}
