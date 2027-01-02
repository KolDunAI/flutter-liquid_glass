import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'liquid_surface.dart';

/// Загрузчик шейдера линзы (один раз на приложение).
///
/// Линза применяется через [ui.ImageFilter.shader], который поддержан только
/// на Impeller. Где его нет или шейдер не загрузился, [LiquidSurface] сама
/// откатывается на обычное размытие — интерфейс не ломается нигде.
class LiquidGlassShader {
  LiquidGlassShader._();

  /// Ключ ассета шейдера: как пакетный (`packages/glass_ui/...` — когда
  /// библиотека подключена в приложение) и как собственный (пример внутри
  /// пакета). Пробуем оба — неверный ключ просто бросает исключение.
  static const String assetKey = 'packages/glass_ui/shaders/liquid_glass.frag';
  static const List<String> _assetKeys = [
    assetKey,
    'shaders/liquid_glass.frag',
  ];

  static ui.FragmentProgram? _program;
  static Future<bool>? _loading;

  static bool get isReady => _program != null;

  /// `ui.ImageFilter.isShaderFilterSupported` — Impeller на месте.
  static bool get isSupported => ui.ImageFilter.isShaderFilterSupported;

  static bool get canRun => isReady && isSupported;

  static Future<bool> initialize() {
    if (_program != null) return Future.value(true);
    return _loading ??= _load();
  }

  static Future<bool> _load() async {
    for (final key in _assetKeys) {
      try {
        _program = await ui.FragmentProgram.fromAsset(key);
        return true;
      } catch (_) {
        continue; // следующий ключ / размытие, если не загрузился ни один
      }
    }
    return false;
  }

  /// Новый экземпляр; порядок чисел — в liquid_glass.frag. Первые два
  /// (u_size) и сэмплер движок выставляет сам.
  static ui.FragmentShader? create() =>
      canRun ? _program!.fragmentShader() : null;
}

/// Только линза и размытие под [child], без заливки и бликов: своему
/// контейнеру с собственной окраской. Готовое стекло — [LiquidSurface].
class LiquidGlassBackdrop extends StatelessWidget {
  const LiquidGlassBackdrop({
    super.key,
    required this.child,
    required this.radius,
    this.blur,
    this.dark = true,
    this.enabled = true,
  });

  final Widget child;
  final double radius;
  final double? blur;
  final bool dark;
  final bool enabled;

  @override
  Widget build(BuildContext context) => LiquidSurface(
    radius: radius,
    color: const Color(0x00000000),
    material: GlassMaterial.raw,
    rim: const Color(0x00000000),
    glint: 0,
    dark: dark,
    blur: blur,
    lens: enabled,
    child: child,
  );
}
