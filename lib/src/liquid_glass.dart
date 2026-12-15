import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Загрузчик программы шейдера liquid glass (один раз на приложение).
///
/// Шейдер применяется через [ui.ImageFilter.shader], который поддержан
/// только на Impeller (Android/iOS/macOS, новые десктопы). Везде, где
/// Impeller нет (Skia: Web, часть Windows/Linux-сборок) или программа не
/// загрузилась, виджет автоматически откатывается на обычный
/// `BackdropFilter`-blur — интерфейс не ломается ни на одной платформе.
class LiquidGlassShader {
  LiquidGlassShader._();

  /// Ключ ассета шейдера: как пакетный (`packages/glass_ui/...` — когда
  /// библиотека подключена в приложение) и как собственный (пример внутри
  /// пакета). Пробуем оба — неверный ключ просто бросает исключение.
  static const String assetKey = 'packages/glass_ui/shaders/liquid_glass.frag';
  static const List<String> _assetKeys = [
    'packages/glass_ui/shaders/liquid_glass.frag',
    'shaders/liquid_glass.frag',
  ];

  static ui.FragmentProgram? _program;
  static Future<bool>? _loading;

  static bool get isReady => _program != null;

  /// `ui.ImageFilter.isShaderFilterSupported` — Impeller на месте.
  static bool get isSupported => ui.ImageFilter.isShaderFilterSupported;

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
        continue; // следующий ключ / блюр-фолбэк, если не загрузился ни один
      }
    }
    return false;
  }

  /// Новый экземпляр шейдера с проставленными униформами.
  /// НЕ трогает первые два флоата: u_size (vec2) движок выставляет сам.
  /// Индексы — порядок объявления в liquid_glass.frag без сэмплера.
  static ui.FragmentShader? createShader({
    required double radiusPx,
    required double refractionPx,
    required double bevelPx,
    required double saturation,
    required double specular,
    required Color tint,
  }) {
    final program = _program;
    if (program == null || !isSupported) return null;
    final shader = program.fragmentShader();
    shader.setFloat(2, radiusPx);
    shader.setFloat(3, refractionPx);
    shader.setFloat(4, bevelPx);
    shader.setFloat(5, saturation);
    shader.setFloat(6, specular);
    shader.setFloat(7, tint.r);
    shader.setFloat(8, tint.g);
    shader.setFloat(9, tint.b);
    shader.setFloat(10, tint.a);
    return shader;
  }
}

/// «Жидкое» стекло: рефракция фона у краёв + frosted blur + насыщенность.
///
/// Все размеры — в логических пикселях, внутри умножаются на DPR:
/// координаты шейдера идут в физических пикселях текстуры бэкдропа.
class LiquidGlassBackdrop extends StatefulWidget {
  const LiquidGlassBackdrop({
    super.key,
    required this.child,
    required this.radius,
    this.refraction = 12,
    this.bevel = 24,
    this.blur = 16,
    this.saturation = 1.35,
    this.specular = 0.34,
    this.tint = Colors.transparent,
    this.enabled = true,
  });

  final Widget child;
  final double radius;
  final double refraction;
  final double bevel;
  final double blur;
  final double saturation;
  final double specular;
  final Color tint;
  final bool enabled;

  @override
  State<LiquidGlassBackdrop> createState() => _LiquidGlassBackdropState();
}

class _LiquidGlassBackdropState extends State<LiquidGlassBackdrop> {
  ui.FragmentShader? _shader;

  /// Ключ кеша инстанса шейдера: пересоздаём инстанс только когда
  /// изменились униформы/размер (квантованы до 2 физ. px, чтобы ресайз
  /// окна на пиксель не гонял нативные аллокации каждый кадр).
  String? _shaderKey;

  @override
  void initState() {
    super.initState();
    LiquidGlassShader.initialize().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final br = BorderRadius.circular(widget.radius);
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortest = math.min(
          constraints.hasBoundedWidth
              ? constraints.maxWidth
              : widget.radius * 4,
          constraints.hasBoundedHeight
              ? constraints.maxHeight
              : widget.radius * 4,
        );
        final dpr = MediaQuery.devicePixelRatioOf(context);

        final radiusPx = math.min(widget.radius, shortest / 2) * dpr;
        final refractionPx = widget.refraction * dpr;
        final bevelPx = math.min(widget.bevel, shortest * 0.45) * dpr;
        double q(double v) => (v / 2).round() * 2.0;
        final key =
            '${q(radiusPx)}|${q(refractionPx)}|${q(bevelPx)}|'
            '${widget.saturation}|${widget.specular}|'
            '${widget.tint.r},${widget.tint.g},${widget.tint.b},${widget.tint.a}';

        ui.FragmentShader? shader;
        if (widget.enabled) {
          if (_shader != null && _shaderKey == key) {
            shader = _shader; // кеш: тот же инстанс, без dispose/create
          } else {
            _shader?.dispose();
            _shader = LiquidGlassShader.createShader(
              radiusPx: radiusPx,
              refractionPx: refractionPx,
              bevelPx: bevelPx,
              saturation: widget.saturation,
              specular: widget.specular,
              tint: widget.tint,
            );
            _shaderKey = _shader != null ? key : null;
            shader = _shader;
          }
        } else {
          _shader?.dispose();
          _shader = null;
          _shaderKey = null;
        }

        ui.ImageFilter filter;
        if (shader != null) {
          // Сначала искажение шейдером, ПОВЕРХ — настоящий движковый
          // гауссиан. Ручные тапы в шейдере на резком фоне давали
          // «троение» (разнесённые копии), а эффективная сила была
          // заметно меньше заявленной σ — картинка оставалась резкой.
          // Движковый блюр — даунсэмплинг, один оптимизированный проход.
          filter = ui.ImageFilter.compose(
            outer: ui.ImageFilter.blur(
              sigmaX: widget.blur,
              sigmaY: widget.blur,
            ),
            inner: ui.ImageFilter.shader(
              shader,
              filterQuality: FilterQuality.medium,
            ),
          );
        } else {
          // Fallback for Skia platforms / while the shader loads:
          // plain frosted blur, visually close to the old GlassBackdrop.
          filter = ui.ImageFilter.blur(
            sigmaX: widget.blur,
            sigmaY: widget.blur,
          );
        }

        return ClipRRect(
          borderRadius: br,
          child: BackdropFilter(filter: filter, child: widget.child),
        );
      },
    );
  }
}
