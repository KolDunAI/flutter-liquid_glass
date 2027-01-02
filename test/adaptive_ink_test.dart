import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Left half of the 800x600 test window [left], right half [right] (greys).
void _backdrop(int left, int right) {
  const w = 80, h = 60;
  final px = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    final v = i % w < w ~/ 2 ? left : right;
    px.setAll(i * 4, [v, v, v, 255]);
  }
  BackdropLuminance.instance.debugSet(
    px,
    w,
    h,
    const Rect.fromLTWH(0, 0, 800, 600),
  );
}

Widget _app(GlassPalette p, {bool solid = false}) {
  Widget row() => GlassCard(
    solid: solid,
    child: Row(
      children: [
        for (final l in ['A', 'B'])
          Expanded(
            child: Center(
              child: GlassButton(
                icon: Icons.add,
                tooltip: l,
                label: l,
                onPressed: () {},
              ),
            ),
          ),
      ],
    ),
  );
  return MaterialApp(
    theme: buildTheme(p),
    home: GlassScope(
      palette: p,
      child: Material(child: Center(child: row())),
    ),
  );
}

bool _dark(WidgetTester t, String label) =>
    t.widget<Text>(find.text(label)).style!.color!.computeLuminance() < 0.2;

void main() {
  tearDown(BackdropLuminance.instance.debugClear);

  testWidgets('each label follows the picture under its own button', (t) async {
    await t.pumpWidget(_app(GlassPalette.dark));
    expect((_dark(t, 'A'), _dark(t, 'B')), (false, false));
    _backdrop(255, 0);
    await t.pumpAndSettle();
    expect((_dark(t, 'A'), _dark(t, 'B')), (true, false));
    // the canvas moves: the change is gradual
    _backdrop(0, 255);
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    final mid = t.widget<Text>(find.text('B')).style!.color!;
    expect(mid, isNot(GlassPalette.dark.text));
    expect(mid, isNot(GlassPalette.light.text));
    await t.pumpAndSettle();
    expect((_dark(t, 'A'), _dark(t, 'B')), (false, true));
  });

  testWidgets('the glass of the button switches with its text', (t) async {
    Color fill(String label) => t
        .renderObject<RenderLiquidSurface>(
          find
              .ancestor(
                of: find.text(label),
                matching: find.byElementPredicate(
                  (e) => e.renderObject is RenderLiquidSurface,
                ),
              )
              .first,
        )
        .debugFill;

    await t.pumpWidget(_app(GlassPalette.dark));
    _backdrop(255, 0);
    await t.pumpAndSettle();
    // light glass under dark text, dark glass under light text
    expect(fill('A').computeLuminance(), greaterThan(0.7));
    expect(fill('A').a, closeTo(GlassParam.fillButtonLight.value, 0.01));
    expect(fill('B').a, closeTo(GlassParam.fillButtonDark.value, 0.01));
  });

  testWidgets('opaque glass keeps the colour of the theme', (t) async {
    addTearDown(GlassTuning.instance.reset);
    GlassTuning.instance[GlassParam.fillDialog] = 0.9;
    await t.pumpWidget(_app(GlassPalette.dark, solid: true));
    _backdrop(255, 255);
    await t.pumpAndSettle();
    expect(_dark(t, 'A'), isFalse);
  });

  testWidgets('the colours come back when the backdrop is gone', (t) async {
    await t.pumpWidget(_app(GlassPalette.dark));
    _backdrop(255, 255);
    await t.pumpAndSettle();
    BackdropLuminance.instance.debugClear();
    await t.pumpAndSettle();
    expect(_dark(t, 'A'), isFalse);
  });

  testWidgets('the threshold slider decides when the glass turns dark', (
    t,
  ) async {
    addTearDown(GlassTuning.instance.reset);
    await t.pumpWidget(_app(GlassPalette.dark));
    _backdrop(190, 190);
    await t.pumpAndSettle();
    expect(_dark(t, 'A'), isTrue);
    // applied at once, without a new picture under the button
    GlassTuning.instance[GlassParam.inkThreshold] = 90;
    await t.pumpAndSettle();
    expect(_dark(t, 'A'), isFalse);
    GlassTuning.instance[GlassParam.inkThreshold] = 40;
    await t.pumpAndSettle();
    expect(_dark(t, 'A'), isTrue);
    _backdrop(255, 0);
    GlassTuning.instance[GlassParam.inkThreshold] = 100;
    await t.pumpAndSettle();
    expect((_dark(t, 'A'), _dark(t, 'B')), (false, false));
    GlassTuning.instance[GlassParam.inkThreshold] = 0;
    await t.pumpAndSettle();
    expect((_dark(t, 'A'), _dark(t, 'B')), (true, true));
  });

  testWidgets('the glass turns from dark to light as slowly as set', (t) async {
    addTearDown(GlassTuning.instance.reset);
    GlassTuning.instance[GlassParam.inkFade] = 2;
    Color ink() => t.widget<Text>(find.text('A')).style!.color!;
    await t.pumpWidget(_app(GlassPalette.dark));
    _backdrop(0, 0);
    await t.pumpAndSettle();
    final light = ink();
    _backdrop(255, 255);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    final half = ink();
    await t.pumpAndSettle();
    expect(half, isNot(anyOf(light, ink())));
    expect(_dark(t, 'A'), isTrue);
  });

  test('near equal contrast does not flicker', () {
    final tie = [for (var l = 0.0; l <= 1; l += 0.01) l].where(
      (l) =>
          AdaptiveInk.darkInkFor(l, current: true) !=
          AdaptiveInk.darkInkFor(l, current: false),
    );
    expect(tie.length, greaterThan(3));
    expect(AdaptiveInk.darkInkFor(1, current: false), isTrue);
    expect(AdaptiveInk.darkInkFor(0, current: true), isFalse);
  });

  testWidgets('AdaptiveBackdrop measures what it paints', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: AdaptiveBackdrop(
          child: Row(
            children: [
              Expanded(child: Container(color: Colors.white)),
              Expanded(child: Container(color: Colors.black)),
            ],
          ),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    final lum = BackdropLuminance.instance;
    expect(lum.under(const Rect.fromLTWH(50, 50, 200, 50)), closeTo(1, 0.02));
    expect(lum.under(const Rect.fromLTWH(550, 50, 200, 50)), closeTo(0, 0.02));
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(lum.under(const Rect.fromLTWH(50, 50, 200, 50)), isNull);
  });
}
