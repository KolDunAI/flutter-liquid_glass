import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const screen = Size(800, 600);

  Future<void> open(
    WidgetTester t, {
    bool draggable = true,
    Widget? content,
  }) async {
    t.view
      ..physicalSize = screen
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.dark),
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => GlassDialog(
                  title: const Text('Window'),
                  draggable: draggable,
                  content: content ?? const SizedBox(height: 200),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  Rect window(WidgetTester t) => t.getRect(find.byType(GlassCard));

  testWidgets('opens in the centre and follows the title exactly', (t) async {
    await open(t);
    final start = window(t);
    expect(start.center, screen.center(Offset.zero));
    await t.drag(find.text('Window'), const Offset(-120, 90));
    await t.pumpAndSettle();
    expect(window(t), start.shift(const Offset(-120, 90)));
    // the second drag goes on from there
    await t.drag(find.text('Window'), const Offset(30, -40));
    await t.pumpAndSettle();
    expect(window(t), start.shift(const Offset(-90, 50)));
  });

  testWidgets('the whole title row is a handle, the content is not', (t) async {
    await open(t);
    final start = window(t);
    await t.dragFrom(
      start.topRight + const Offset(-30, 8),
      const Offset(0, 50),
    );
    await t.pumpAndSettle();
    expect(window(t), start.shift(const Offset(0, 50)));
    await t.dragFrom(window(t).center, const Offset(60, 60));
    await t.pumpAndSettle();
    expect(window(t), start.shift(const Offset(0, 50)));
  });

  testWidgets('the title can always be reached again', (t) async {
    await open(t);
    for (final d in const [
      Offset(-3000, -3000),
      Offset(3000, 3000),
      Offset(-3000, 0),
    ]) {
      final r = window(t).intersect(Offset.zero & screen);
      await t.dragFrom(Offset(r.center.dx, r.top + 20), d);
      await t.pumpAndSettle();
      final seen = window(t).intersect(Offset.zero & screen);
      expect(window(t).top, greaterThanOrEqualTo(0));
      expect(seen.width, greaterThanOrEqualTo(95));
      expect(seen.height, greaterThanOrEqualTo(55));
    }
  });

  testWidgets('a moved window keeps its top when the content grows', (t) async {
    final height = ValueNotifier(100.0);
    addTearDown(height.dispose);
    await open(
      t,
      content: ValueListenableBuilder(
        valueListenable: height,
        builder: (_, h, _) => SizedBox(height: h),
      ),
    );
    await t.drag(find.text('Window'), const Offset(-50, -60));
    await t.pumpAndSettle();
    final before = window(t);
    height.value = 260;
    await t.pumpAndSettle();
    expect(window(t).topLeft, before.topLeft);
    expect(window(t).height, before.height + 160);
  });

  testWidgets('a moved window stays above the keyboard', (t) async {
    await open(t);
    await t.drag(find.text('Window'), const Offset(0, 250));
    await t.pumpAndSettle();
    final low = window(t);
    t.view.viewInsets = const FakeViewPadding(bottom: 250);
    await t.pumpAndSettle();
    expect(window(t).bottom, lessThanOrEqualTo(350));
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    expect(window(t), low);
  });

  testWidgets('draggable: false keeps it in place', (t) async {
    await open(t, draggable: false);
    final start = window(t);
    await t.drag(find.text('Window'), const Offset(80, 80));
    await t.pumpAndSettle();
    expect(window(t), start);
  });
}
