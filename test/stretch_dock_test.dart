import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'a panel that opens under a resting pointer folds its neighbour',
    (t) async {
      final pointer = ValueNotifier<Offset?>(null);
      addTearDown(pointer.dispose);
      final stretch = <String, double>{};
      Widget dock({String? open}) => MaterialApp(
        home: Align(
          alignment: Alignment.topRight,
          child: StretchDock(
            pointer: pointer,
            overhangOf: open,
            overhang: open == null ? null : const SizedBox(height: 200),
            groups: [
              [
                for (final id in ['a', 'b'])
                  StretchDockItem(
                    id: id,
                    open: id == open,
                    builder: (_, v) {
                      stretch[id] = v;
                      return SizedBox(
                        key: ValueKey(id),
                        width: 48 + 150 * v,
                        height: 48,
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
      );
      await t.pumpWidget(dock());
      pointer.value = t.getCenter(find.byKey(const ValueKey('a')));
      await t.pumpAndSettle();
      expect(stretch['a'], 1);
      expect(stretch['b'], greaterThan(0));
      await t.pumpWidget(dock(open: 'a'));
      await t.pumpAndSettle();
      expect((stretch['a'], stretch['b']), (1, 0));
    },
  );
}
