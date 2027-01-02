import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late ScrollController scroll;
  late List<int> taps;

  Future<void> pump(WidgetTester t, {required bool labels}) async {
    scroll = ScrollController();
    taps = [];
    addTearDown(scroll.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.light),
        builder: (context, child) =>
            GlassScope(palette: GlassPalette.light, child: child!),
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 58,
            child: Material(
              child: ListView.builder(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: 20,
                itemBuilder: (_, i) => EdgeMelt(
                  viewportExtent: 400,
                  child: GlassButton(
                    key: ValueKey(i),
                    icon: Icons.add,
                    tooltip: 'b$i',
                    label: labels ? 'Button $i' : null,
                    labelOverflow: TextOverflow.fade,
                    small: true,
                    onPressed: () => taps.add(i),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  RenderLiquidSurface glass(WidgetTester t, int i) => t.renderObject(
    find
        .descendant(
          of: find.byKey(ValueKey(i)),
          matching: find.byElementPredicate(
            (e) => e.renderObject is RenderLiquidSurface,
          ),
        )
        .first,
  );

  /// The visible glass of a button that does not melt yet.
  Rect face(WidgetTester t, int i) {
    final g = glass(t, i);
    return MatrixUtils.transformRect(
      g.getTransformTo(null),
      Offset.zero & g.size,
    );
  }

  testWidgets('a button stops at the edge, its label goes, then its shape', (
    t,
  ) async {
    await pump(t, labels: true);
    final gap = GlassParam.meltGap.value;
    final full = face(t, 0);
    final end = face(t, 1).left;
    // on its way to the edge nothing changes
    scroll.jumpTo(full.left - gap - 1);
    await t.pump();
    expect(face(t, 0).width, full.width);
    expect(face(t, 0).left, closeTo(gap + 1, 0.01));
    // stopped: narrower from now on, still a capsule
    scroll.jumpTo(full.left - gap + 40);
    await t.pump();
    expect(face(t, 0).left, closeTo(gap, 0.01));
    expect(face(t, 0).width, closeTo(full.width - 40, 0.01));
    expect(glass(t, 0).debugShape.melt, 0);
    // the neighbours scroll as usual
    expect(face(t, 1).left, closeTo(end - (full.left - gap + 40), 0.01));
    // a circle with the icon is left: the shape begins to change
    final circle = full.width - full.height;
    scroll.jumpTo(full.left - gap + circle - 1);
    await t.pump();
    expect(glass(t, 0).debugShape.melt, 0);
    scroll.jumpTo(full.left - gap + circle + 12);
    await t.pump();
    final drop = glass(t, 0).debugShape;
    expect(drop.melt, inExclusiveRange(0, 0.5));
    expect(drop.side, -1);
    expect(drop.blend, greaterThan(0));
    expect(t.takeException(), isNull);
  });

  testWidgets('no empty space at the edges at any scroll position', (t) async {
    for (final labels in [true, false]) {
      await pump(t, labels: labels);
      scroll.jumpTo(0);
      await t.pumpAndSettle();
      for (var x = 0.0; x < 500; x += 3) {
        scroll.jumpTo(x);
        await t.pump();
        var left = 400.0, right = 0.0;
        for (final e in find.byType(GlassButton).evaluate()) {
          final i = ((e.widget.key!) as ValueKey<int>).value;
          final drop = glass(t, i).debugShape;
          // gone into the wall, or a drop that holds on to it
          if (drop.melt >= 1) continue;
          if (drop.melt > 0) {
            if (drop.side < 0) left = 0;
            if (drop.side > 0) right = 400;
            continue;
          }
          final r = face(t, i);
          if (r.right <= 0 || r.left >= 400) continue;
          left = left < r.left ? left : r.left;
          right = right > r.right ? right : r.right;
        }
        expect(left, inInclusiveRange(0, 16), reason: '$labels $x');
        expect(right, inInclusiveRange(384, 400), reason: '$labels $x');
      }
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('below the size of its icon it flows into the wall', (t) async {
    await pump(t, labels: false);
    scroll.jumpTo(40);
    await t.pump();
    expect(glass(t, 0).debugShape.melt, greaterThan(0.5));
    await t.tapAt(const Offset(10, 29));
    expect(taps, isEmpty);
    // scrolling to a button out of sight leads to its real place
    await t.ensureVisible(find.byKey(const ValueKey(9), skipOffstage: false));
    await t.pumpAndSettle();
    expect(scroll.offset, closeTo(8 + 9 * 48, 1));
    scroll.jumpTo(0);
    await t.pumpAndSettle();
    await t.tapAt(const Offset(32, 29));
    expect(taps, [0]);
  });

  Future<(ScrollController, List<int>)> column(
    WidgetTester t, {
    required double radius,
  }) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final taps = <int>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(GlassPalette.light),
        builder: (context, child) =>
            GlassScope(palette: GlassPalette.light, child: child!),
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 104,
            height: 200,
            child: Material(
              borderRadius: BorderRadius.circular(radius),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: MeltEdges(
                  child: SingleChildScrollView(
                    controller: scroll,
                    child: Wrap(
                      children: [
                        for (var i = 0; i < 20; i++)
                          GlassButton(
                            key: ValueKey(i),
                            icon: Icons.add,
                            tooltip: 'b$i',
                            small: true,
                            onPressed: () => taps.add(i),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return (scroll, taps);
  }

  testWidgets('a vertical list melts into its edges too', (t) async {
    final (scroll, taps) = await column(t, radius: 20);
    // at rest the first rows are whole, the one at the bottom edge melts
    expect(glass(t, 0).debugShape.melt, 0);
    final rest = face(t, 0);
    final low = glass(t, 8).debugShape;
    expect((low.side, low.vertical), (1, true));
    expect(low.melt, greaterThan(0));
    // the drop starts only when the glass has come to the edge
    final gap = GlassParam.meltGap.value;
    scroll.jumpTo(rest.top - gap);
    await t.pump();
    expect(glass(t, 0).debugShape.melt, 0);
    var before = 0.0;
    for (final x in [8.0, 16.0, 24.0, 32.0]) {
      scroll.jumpTo(rest.top + x);
      await t.pump();
      final a = glass(t, 0).debugShape, b = glass(t, 1).debugShape;
      expect(a.side, -1);
      expect(a.melt, greaterThan(before));
      // wider and flatter, but not over its neighbour
      expect(a.rect.width, greaterThanOrEqualTo(rest.width));
      expect(
        a.rect.right,
        lessThanOrEqualTo(b.rect.left + face(t, 1).left - rest.left + 0.01),
      );
      before = a.melt;
    }
    // gone into the edge altogether
    scroll.jumpTo(rest.bottom + 4);
    await t.pump();
    expect(glass(t, 0).debugShape.melt, 1);
    scroll.jumpTo(0);
    await t.pumpAndSettle();
    await t.tapAt(rest.center);
    expect(taps, [0]);
    expect(t.takeException(), isNull);
  });

  testWidgets('a list without a container: glass shrinks, stays round', (
    t,
  ) async {
    final (scroll, _) = await column(t, radius: 0);
    final rest = face(t, 0);
    scroll.jumpTo(rest.top + 16);
    await t.pump();
    final s = glass(t, 0).debugShape;
    expect(s.melt, inExclusiveRange(0, 1));
    expect(s.blend, 0);
    expect(s.rect.height, lessThan(rest.height));
    expect(s.rect.width, lessThan(rest.width));
    expect(s.radius, closeTo(s.rect.height / 2, 0.01));
    expect(t.takeException(), isNull);
  });
}
