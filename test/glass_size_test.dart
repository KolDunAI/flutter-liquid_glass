import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final tuning = GlassTuning.instance;
  tearDown(tuning.reset);

  Future<RenderLiquidSurface> show(
    WidgetTester t,
    double side,
    Widget child,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.dark),
        home: Center(
          child: SizedBox.square(dimension: side, child: child),
        ),
      ),
    );
    await t.pumpAndSettle();
    return t.renderObject(find.byType(LiquidSurface).first);
  }

  Widget card({bool clear = false}) => GlassCard(
    clear: clear,
    padding: EdgeInsets.zero,
    child: const SizedBox.expand(),
  );
  const button = LiquidSurface(
    radius: 20,
    color: Color(0xFFFFFFFF),
    dark: true,
    shadow: Color(0x40000000),
    child: SizedBox.expand(),
  );

  testWidgets('a small card is as thin as a button, depth grows with size', (
    t,
  ) async {
    final small = (await show(t, 32, card())).debugDepth;
    expect(small, (await show(t, 32, button)).debugDepth);
    var last = small;
    for (final side in [50.0, 64.0, 80.0, 88.0]) {
      final now = (await show(t, side, card())).debugDepth;
      expect(now.bevel, greaterThan(last.bevel));
      expect(now.blur, greaterThan(last.blur));
      expect(now.shadow, greaterThan(last.shadow));
      last = now;
    }
    expect(last, (
      bevel: GlassParam.lensBevelLarge.value,
      blur: GlassParam.blurCard.value,
      shadow: 24.0,
    ));
    expect((await show(t, 300, card())).debugDepth, last);
  });

  testWidgets('glass appears with presence, at 0 only the content is left', (
    t,
  ) async {
    Widget at(double v) => GlassCard(
      presence: v,
      padding: EdgeInsets.zero,
      child: const SizedBox.expand(),
    );
    final full = await show(t, 88, at(1));
    final (fill, blur) = (full.debugFill.a, full.debugDepth.blur);
    final half = await show(t, 88, at(0.5));
    expect(half.debugFill.a, closeTo(fill / 2, 0.01));
    expect(half.debugDepth.blur, closeTo(blur / 2, 0.01));
    final none = await show(t, 88, at(0));
    expect((none.debugFill.a, none.debugDepth.blur), (0, 0));
  });

  testWidgets('clear glass has its own settings', (t) async {
    final before = await show(t, 200, card(clear: true));
    final fill = before.debugFill.a, blur = before.debugDepth.blur;
    tuning[GlassParam.fillDialog] = 0.9;
    tuning[GlassParam.blurButton] = 9;
    await t.pumpAndSettle();
    final same = await show(t, 200, card(clear: true));
    expect(same.debugFill.a, fill);
    expect(same.debugDepth.blur, blur);
    tuning[GlassParam.fillClear] = 0.6;
    tuning[GlassParam.blurClear] = 12;
    await t.pumpAndSettle();
    final other = await show(t, 200, card(clear: true));
    expect(other.debugFill.a, closeTo(0.6, 0.01));
    expect(other.debugDepth.blur, 12);
  });
}
