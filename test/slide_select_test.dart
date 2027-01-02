import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  home: GlassScope(
    palette: GlassPalette.light,
    child: Material(child: Center(child: child)),
  ),
);

void main() {
  final pressed = <String>[];
  setUp(pressed.clear);

  GlassButton button(String id, {bool on = true, bool showDisabled = false}) =>
      GlassButton(
        key: ValueKey(id),
        icon: Icons.add,
        tooltip: id,
        showDisabled: showDisabled,
        onPressed: on ? () => pressed.add(id) : null,
      );
  Finder f(String id) => find.byKey(ValueKey(id));

  Future<void> slide(
    WidgetTester t,
    Offset from,
    Offset to, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
    Duration hold = const Duration(milliseconds: 250),
  }) async {
    final g = await t.startGesture(from, kind: kind);
    await t.pump(hold);
    for (var i = 1; i <= 6; i++) {
      await g.moveTo(Offset.lerp(from, to, i / 6)!);
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
  }

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('${kind.name}: the button under the released pointer works '
        'once', (t) async {
      await t.pumpWidget(
        _app(
          SlideSelect(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [button('a'), button('b'), button('c')],
            ),
          ),
        ),
      );
      final a = t.getCenter(f('a')), c = t.getCenter(f('c'));
      await slide(t, a, c, kind: kind);
      expect(pressed, ['c']);
      await slide(t, a, a + const Offset(0, 200), kind: kind);
      expect(pressed, ['c']); // past the buttons: nothing
      await t.tap(f('b'), kind: kind);
      await t.pumpAndSettle();
      expect(pressed, ['c', 'b']); // a plain tap works once too
      // away and back to the same button
      final g = await t.startGesture(a, kind: kind);
      await t.pump(const Duration(milliseconds: 250));
      await g.moveTo(c);
      await g.moveTo(a);
      await g.up();
      await t.pumpAndSettle();
      expect(pressed, ['c', 'b', 'a']);
    });
  }

  testWidgets('a finger still scrolls the list, after a hold it selects', (
    t,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(
      _app(
        SizedBox(
          height: 200,
          child: SlideSelect(
            axis: Axis.vertical,
            child: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [for (var i = 0; i < 12; i++) button('$i')],
              ),
            ),
          ),
        ),
      ),
    );
    final from = t.getCenter(f('2')), to = t.getCenter(f('0'));
    await slide(t, from, to, hold: const Duration(milliseconds: 20));
    expect(scroll.offset, greaterThan(20));
    expect(pressed, isEmpty);
    scroll.jumpTo(0);
    await t.pump();
    await slide(t, from, to);
    expect(scroll.offset, 0);
    expect(pressed, ['0']);
  });

  testWidgets('what cannot be pressed is not shown', (t) async {
    await t.pumpWidget(
      _app(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            button('off', on: false),
            button('kept', on: false, showDisabled: true),
            button('on'),
          ],
        ),
      ),
    );
    expect(t.getSize(f('off')), Size.zero);
    expect(t.getSize(f('kept')).width, greaterThan(30));
  });

  testWidgets('a card goes away with its last button and comes back', (
    t,
  ) async {
    Widget card({required bool on}) => _app(
      GlassCard(
        key: const ValueKey('card'),
        padding: const EdgeInsets.all(12),
        child: Wrap(
          children: [
            button('a', on: on),
            button('b', on: false),
          ],
        ),
      ),
    );
    await t.pumpWidget(card(on: true));
    expect(t.getSize(f('card')).width, greaterThan(40));
    await t.pumpWidget(card(on: false));
    await t.pumpAndSettle();
    expect(t.getSize(f('card')), Size.zero);
    await t.pumpWidget(card(on: true));
    await t.pumpAndSettle();
    expect(t.getSize(f('card')).width, greaterThan(40));
  });

  testWidgets('a dock drops disabled items, a menu too', (t) async {
    StretchDockItem item(String id, {bool on = true}) => StretchDockItem(
      id: id,
      enabled: on,
      builder: (_, _) => button(id, on: on),
    );
    late BuildContext context;
    await t.pumpWidget(
      _app(
        Builder(
          builder: (c) {
            context = c;
            return StretchDock(
              header: [item('h', on: false)],
              groups: [
                [item('x', on: false)],
                [item('y'), item('z')],
              ],
            );
          },
        ),
      ),
    );
    expect(f('x'), findsNothing);
    expect(f('h'), findsNothing);
    await slide(t, t.getCenter(f('y')), t.getCenter(f('z')));
    expect(pressed, ['z']);

    const off = GlassMenuItem(value: 1, label: 'Off', enabled: false);
    final none = showGlassMenu<int>(context, Offset.zero, [off]);
    expect(await none, isNull);
    final some = showGlassMenu<int>(context, Offset.zero, [
      off,
      const GlassMenuItem(value: 2, label: 'On'),
    ]);
    await t.pumpAndSettle();
    expect(find.text('Off'), findsNothing);
    await t.tap(find.text('On'));
    await t.pumpAndSettle();
    expect(await some, 2);
  });
}
