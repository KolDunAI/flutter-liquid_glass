import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// [seed] — основа остальных цветов Material (переключатели, поля): свой
/// бренд-цвет приложения; по умолчанию цвет библиотеки.
ThemeData buildTheme(GlassPalette p, {Color? seed}) {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: seed ?? GlassPalette.brandBlue,
        brightness: p.brightness,
      ).copyWith(
        primary: p.accent,
        secondaryContainer: p.highlightFill,
        surface: p.backgroundTop,
        onSurface: p.text,
      );
  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.backgroundTop,
    extensions: [p],
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 350),
      exitDuration: const Duration(milliseconds: 150),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      constraints: const BoxConstraints(maxWidth: 360),
      decoration: BoxDecoration(
        color: p.tooltipFill,
        borderRadius: BorderRadius.circular(Dims.tooltipRadius),
        border: Border.all(color: const Color(0x26FFFFFF)),
      ),
    ),
    textTheme: Typography.material2021(platform: TargetPlatform.android)
        .englishLike
        .apply(bodyColor: p.text, displayColor: p.text),
    focusColor: p.accent.withValues(alpha: 0.2),
  );
}

/// Бесшовная текстура матового зерна 128×128 (гайд 3.1, шаг 5).
/// Генерируется один раз при старте.
class GrainTexture {
  static ui.Image? _image;
  static ui.Image? get image => _image;

  static Future<void> ensure() async {
    if (_image != null) return;
    const n = 128;
    final rnd = math.Random(7);
    final a = List<double>.generate(n * n, (_) => 4 + rnd.nextDouble() * 9);
    final white = List<bool>.generate(n * n, (_) => rnd.nextBool());
    // мягкое размытие 3×3 с переносом краёв
    final blurred = List<double>.filled(n * n, 0);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        var s = 0.0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            s += a[((y + dy) % n + n) % n * n + ((x + dx) % n + n) % n];
          }
        }
        blurred[y * n + x] = s / 9;
      }
    }
    final px = Uint8List(n * n * 4);
    for (var i = 0; i < n * n; i++) {
      final c = white[i] ? 255 : 0;
      px[i * 4] = c;
      px[i * 4 + 1] = c;
      px[i * 4 + 2] = c;
      px[i * 4 + 3] = blurred[i].round();
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, n, n, ui.PixelFormat.rgba8888, done.complete);
    _image = await done.future;
  }
}
