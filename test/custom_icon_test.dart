import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  theme: buildTheme(GlassPalette.dark),
  home: Material(child: Center(child: child)),
);

class _Mark extends StatelessWidget {
  const _Mark(this.size);
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: size);
}

Widget _mark(double size, Color color) => _Mark(size);

class _Count extends CustomPainter {
  _Count(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(Canvas canvas, Size size) => onPaint();
  @override
  bool shouldRepaint(_Count old) => false;
}

void main() {
  testWidgets('a button, a segment and a menu row draw the app icon', (
    t,
  ) async {
    await t.pumpWidget(
      _host(
        Column(
          children: [
            GlassButton(iconBuilder: _mark, tooltip: 'b', onPressed: () {}),
            GlassSegmented<int>(
              value: 1,
              items: const [
                (value: 1, icon: Icons.add, label: 's', showLabel: false),
              ],
              iconBuilder: (_, size, color) => _mark(size, color),
              onChanged: (_) {},
            ),
            Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showGlassMenu<int>(context, Offset.zero, const [
                      GlassMenuItem(
                        value: 1,
                        label: 'm',
                        iconBuilder: _mark,
                        checkIcon: _mark,
                        checked: true,
                      ),
                    ]),
                child: const Text('open'),
              ),
            ),
          ],
        ),
      ),
    );
    expect(find.byType(_Mark), findsNWidgets(2));
    expect(find.byType(Icon), findsNothing);
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byType(_Mark), findsNWidgets(4));
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('blur: false removes the filter over a canvas palette', (
    t,
  ) async {
    Widget button(bool? blur) => _host(
      GlassScope(
        palette: GlassPalette.dark.overlay(),
        child: GlassButton(
          icon: Icons.add,
          tooltip: 'b',
          blur: blur,
          onPressed: () {},
        ),
      ),
    );
    await t.pumpWidget(button(null));
    expect(find.byType(BackdropFilter), findsOneWidget);
    await t.pumpWidget(button(false));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('a wide active button keeps its size with activeScale: 1', (
    t,
  ) async {
    for (final (scale, width) in [(kGlassPressedScale, 220.0), (1.0, 200.0)]) {
      await t.pumpWidget(
        _host(
          GlassButton(
            key: ValueKey(scale),
            icon: Icons.add,
            tooltip: 'b',
            label: 'label',
            width: 200,
            active: true,
            activeScale: scale,
            onPressed: () {},
          ),
        ),
      );
      final face = find.byType(GlassRim);
      expect(t.getRect(face).width, moreOrLessEquals(width, epsilon: 0.1));
    }
  });

  testWidgets('the rim of a card moves without repainting what it covers', (
    t,
  ) async {
    var under = 0, inside = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.dark),
        home: MagneticPointerHost(
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _Count(() => under++)),
              ),
              Center(
                child: SizedBox(
                  width: 200,
                  height: 100,
                  child: GlassCard(
                    rim: true,
                    child: CustomPaint(painter: _Count(() => inside++)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await t.pumpAndSettle();
    under = inside = 0;
    final rim = find.byType(GlassRim);
    final before = GlassLight.instance.angle.value;
    GlassLight.instance.angle.value = before + 1;
    addTearDown(() => GlassLight.instance.angle.value = before);
    expect(t.binding.hasScheduledFrame, isTrue);
    await t.pump();
    expect(rim, findsOneWidget);
    expect((under, inside), (0, 0));
  });

  testWidgets('a passthrough card stretches its content', (t) async {
    await t.pumpWidget(
      _host(
        const SizedBox(
          width: 300,
          child: GlassCard(
            padding: EdgeInsets.zero,
            fit: StackFit.passthrough,
            child: SizedBox(key: ValueKey('mark'), height: 20),
          ),
        ),
      ),
    );
    expect(t.getSize(find.byKey(const ValueKey('mark'))).width, 300);
  });
}
