import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final tuning = GlassTuning.instance;
  tearDown(() {
    tuning.reset();
    GlassTuningHost.open.value = false;
  });

  test('the copied text brings the same values back', () {
    tuning[GlassParam.lensStrength] = 2;
    tuning[GlassParam.meltGap] = 7.5;
    final text = tuning.toText();
    for (final p in GlassParam.values) {
      expect(text, contains('"${p.name}"'));
    }
    final short = tuning.toText(changedOnly: true);
    expect(short, isNot(contains('"toneDark"')));
    for (final t in [text, 'here you are: $short thanks']) {
      tuning.reset();
      expect(tuning.anyChanged, isFalse);
      expect(tuning.load(t), isTrue);
      expect(GlassParam.lensStrength.value, 2);
      expect(GlassParam.meltGap.value, 7.5);
    }
    expect(tuning.load('no values here'), isFalse);
    expect(tuning.load('{"meltGap": 1e9, "unknown": 1}'), isTrue);
    expect(GlassParam.meltGap.value, GlassParam.meltGap.max);
  });

  test('a shared backdrop saved as a fraction is on, only 0 is off', () {
    tuning.load('{"shareBackdrop": 0}');
    expect(GlassParam.shareBackdrop.value, 0);
    tuning.load('{"shareBackdrop": 0.316}');
    expect(tuning.isChanged(GlassParam.shareBackdrop), isFalse);
  });

  test('saturation and brightness change only their own buttons', () {
    const red = Color(0xFFB3261E);
    const tinted = GlassMaterial.tinted, danger = GlassMaterial.danger;
    expect((tinted.tone(red), danger.tone(red)), (red, red));
    tuning[GlassParam.dangerSaturation] = 0;
    final grey = danger.tone(red);
    expect(grey.r, closeTo(grey.b, 1e-6));
    expect(tinted.tone(red), red);
    tuning[GlassParam.dangerSaturation] = 1;
    var last = 0.0;
    for (final b in [0.0, 0.5, 1.0, 1.3, 1.6, 2.0]) {
      tuning[GlassParam.dangerBrightness] = b;
      final l = danger.tone(red).computeLuminance();
      expect(l, greaterThanOrEqualTo(last));
      last = l;
    }
    expect(last, greaterThan(red.computeLuminance() * 1.5));
    expect(GlassMaterial.button.tone(red), red);
  });

  for (final size in const [Size(360, 740), Size(1280, 800)]) {
    testWidgets('the panel changes the look and copies it, $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(GlassPalette.dark),
          builder: (context, child) => GlassScope(
            palette: GlassPalette.dark,
            child: MagneticPointerHost(child: GlassTuningHost(child: child!)),
          ),
          home: const Scaffold(body: Center(child: Text('page'))),
        ),
      );
      expect(find.byType(GlassTuningPanel), findsNothing);
      GlassTuningHost.open.value = true;
      await t.pumpAndSettle();
      await t.drag(find.byType(GlassSlider).first, const Offset(60, 0));
      await t.pumpAndSettle();
      expect(tuning.anyChanged, isTrue);
      await t.tap(find.text('Copy all'));
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(copied, tuning.toText());
      await t.tap(find.text('Reset'));
      await t.pumpAndSettle();
      expect(tuning.anyChanged, isFalse);
      expect(t.takeException(), isNull);
    });
  }
}
