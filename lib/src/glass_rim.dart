import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'magnetic_morph.dart';

/// Свет, общий для всех стеклянных кромок приложения.
///
/// [angle] — направление на источник (радианы, ось Y вниз). В покое свет
/// сверху слева; после [enableTilt] он поворачивается вместе с наклоном
/// телефона. Поворот к пальцу/курсору каждая кромка считает сама.
class GlassLight {
  GlassLight._();

  static final GlassLight instance = GlassLight._();

  /// Сверху слева, чуть круче диагонали.
  static const double restAngle = -math.pi * 0.72;

  final ValueNotifier<double> angle = ValueNotifier<double>(restAngle);

  StreamSubscription<AccelerometerEvent>? _sensor;
  AppLifecycleListener? _lifecycle;
  double? _x;
  double _y = 0;

  /// Двигать блики от наклона устройства. Вызвать один раз в `main` после
  /// `WidgetsFlutterBinding.ensureInitialized()`. Работает на Android и iOS,
  /// на остальных платформах ничего не делает; в фоне датчик выключен.
  void enableTilt() {
    if (kIsWeb || _lifecycle != null) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    _lifecycle = AppLifecycleListener(onShow: _listen, onHide: _pause);
    _listen();
  }

  void disableTilt() {
    _lifecycle?.dispose();
    _lifecycle = null;
    _pause();
    angle.value = restAngle;
  }

  void _listen() {
    _sensor ??=
        accelerometerEventStream(
          samplingPeriod: const Duration(milliseconds: 50),
        ).listen(
          (e) => applyGravity(e.x, e.y),
          // Нет датчика — свет просто остаётся на месте.
          onError: (Object _) => _pause(),
          cancelOnError: true,
        );
  }

  void _pause() {
    _sensor?.cancel();
    _sensor = null;
    _x = null;
  }

  /// Показание акселерометра, м/с². Дрожь руки сглаживается, а мелкие
  /// изменения пропускаются: неподвижный телефон ничего не перерисовывает.
  @visibleForTesting
  void applyGravity(double x, double y) {
    const k = 0.25;
    _y = _x == null ? y : _y + (y - _y) * k;
    _x = _x == null ? x : _x! + (x - _x!) * k;
    const g = 9.81;
    final next =
        restAngle +
        (_x! / g).clamp(-1.0, 1.0) * 1.6 +
        (_y / g).clamp(-1.0, 1.0) * 0.8;
    if ((next - angle.value).abs() > 0.03) angle.value = next;
  }
}

/// Кромка стекла с переливом: блик на стороне, повёрнутой к свету, и на
/// противоположной, между ними кромка почти гаснет (шейдер
/// `shaders/glass_rim.frag`, работает и на Skia, и на Impeller).
///
/// Свет задаёт [GlassLight]; рядом с пальцем или курсором
/// ([MagneticPointer]) блик поворачивается к нему, а у большой поверхности
/// ([panel]) загорается ближайший участок края. Пока шейдер не загружен,
/// а также при [shimmer] = false рисуется обычная одноцветная рамка [color].
class GlassRim extends StatefulWidget {
  const GlassRim({
    super.key,
    required this.child,
    required this.radius,
    required this.color,
    this.unlit,
    this.width = 1,
    this.glint = 0.8,
    this.shimmer = true,
    this.panel = false,
  });

  final Widget child;
  final double radius;

  /// Цвет кромки; её блик — тот же цвет, сильно высветленный.
  final Color color;

  /// Цвет неосвещённой части; по умолчанию приглушённый [color]. На светлом
  /// стекле белый блик виден только рядом со слабой тенью.
  final Color? unlit;
  final double width;

  /// Непрозрачность блика в самой яркой точке.
  final double glint;
  final bool shimmer;

  /// Карточка, меню, диалог: блик тянется вдоль длинных сторон, а палец
  /// освещает край рядом с собой, не поворачивая свет всей панели.
  final bool panel;

  @override
  State<GlassRim> createState() => _GlassRimState();
}

class _GlassRimState extends State<GlassRim> {
  /// Дальше этого расстояния (σ, px) палец на блик почти не влияет.
  static const double _reach = 110;

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  static Future<void> _load() async {
    for (final key in const [
      'packages/glass_ui/shaders/glass_rim.frag',
      'shaders/glass_rim.frag',
    ]) {
      try {
        _program = await ui.FragmentProgram.fromAsset(key);
        return;
      } catch (_) {
        continue; // другой ключ; не нашли ни одного — обычная рамка
      }
    }
  }

  ui.FragmentShader? _shader;
  late final ValueNotifier<double> _angle = ValueNotifier<double>(
    GlassLight.instance.angle.value,
  );

  /// Пятно света от пальца: точка в координатах кромки и сила 0..1.
  final ValueNotifier<(Offset, double)> _spot = ValueNotifier((Offset.zero, 0));
  static const double _spotSize = 70;
  bool _still = false;

  /// Поверх открыт диалог или меню: указатель светит им, а не нам.
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    if (_program != null) {
      _shader = _program!.fragmentShader();
    } else {
      (_loading ??= _load()).then((_) {
        if (!mounted || _program == null) return;
        setState(() => _shader = _program!.fragmentShader());
      });
    }
    GlassLight.instance.angle.addListener(_aim);
    MagneticPointer.instance.revision.addListener(_aim);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _covered = !(ModalRoute.isCurrentOf(context) ?? true);
    if (_covered) _aim();
    if (_still) {
      _angle.value = GlassLight.restAngle;
      _spot.value = (Offset.zero, 0);
    }
  }

  @override
  void dispose() {
    GlassLight.instance.angle.removeListener(_aim);
    MagneticPointer.instance.revision.removeListener(_aim);
    _angle.dispose();
    _spot.dispose();
    _shader?.dispose();
    super.dispose();
  }

  void _aim() {
    if (_still || !widget.shimmer || !mounted) return;
    if (widget.panel) _spot.value = _spotTarget();
    final next = widget.panel ? GlassLight.instance.angle.value : _target();
    // Блик симметричен, поэтому угол важен только по модулю π.
    if (math.sin(next - _angle.value).abs() > 0.01) _angle.value = next;
  }

  (Offset, double) _spotTarget() {
    const none = (Offset.zero, 0.0);
    final mp = MagneticPointer.instance;
    if (_covered || !mp.hasPoint || mp.amount < 0.003) return none;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return none;
    final at = box.globalToLocal(mp.point);
    final rect = Offset.zero & box.size;
    // Далеко от края (внутри или снаружи) пятно не видно — не рисуем.
    const far = _spotSize * 3;
    if (!rect.inflate(far).contains(at) || rect.deflate(far).contains(at)) {
      return none;
    }
    return (at, math.min(1.0, mp.amount * 2));
  }

  double _target() {
    final rest = GlassLight.instance.angle.value;
    final mp = MagneticPointer.instance;
    if (_covered || !mp.hasPoint || mp.amount < 0.003) return rest;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return rest;
    final v = mp.point - box.localToGlobal(box.size.center(Offset.zero));
    final d = v.distance;
    if (d < 1) return rest;
    final pull =
        math.min(1.0, mp.amount * 2) *
        math.exp(-d * d / (2 * _reach * _reach)) *
        // над самым центром направление неопределённо — не дёргаем блик
        math.min(1.0, d / 12);
    if (pull < 0.01) return rest;
    // Смешиваем удвоенные углы: L и −L дают одну картинку, и блик идёт
    // к пальцу коротким путём без скачка на ±180°.
    final to = v.direction;
    return 0.5 *
        math.atan2(
          math.sin(2 * rest) * (1 - pull) + math.sin(2 * to) * pull,
          math.cos(2 * rest) * (1 - pull) + math.cos(2 * to) * pull,
        );
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _RimPainter(
      shader: widget.shimmer ? _shader : null,
      angle: _angle,
      spot: _spot,
      spotSize: _spotSize,
      spread: widget.panel ? 0.6 : 0,
      radius: widget.radius,
      color: widget.color,
      unlit:
          widget.unlit ?? widget.color.withValues(alpha: widget.color.a * 0.45),
      width: widget.width,
      glint: widget.glint,
      pixel: 1 / (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1),
    ),
    child: widget.child,
  );
}

class _RimPainter extends CustomPainter {
  _RimPainter({
    required this.shader,
    required this.angle,
    required this.spot,
    required this.spotSize,
    required this.spread,
    required this.radius,
    required this.color,
    required this.unlit,
    required this.width,
    required this.glint,
    required this.pixel,
  }) : super(repaint: Listenable.merge([angle, spot]));

  final ui.FragmentShader? shader;
  final ValueNotifier<double> angle;
  final ValueNotifier<(Offset, double)> spot;
  final double spotSize;
  final double spread;
  final double radius;
  final Color color;
  final Color unlit;
  final double width;
  final double glint;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final s = shader;
    if (s == null) {
      final r = math.min(radius, size.shortestSide / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.deflate(width / 2),
          Radius.circular(math.max(0, r - width / 2)),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color,
      );
      return;
    }
    final bright = Color.lerp(color, Colors.white, 0.8)!;
    s
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, radius)
      ..setFloat(3, width)
      ..setFloat(4, pixel)
      ..setFloat(5, math.cos(angle.value))
      ..setFloat(6, math.sin(angle.value))
      ..setFloat(7, 0.1)
      ..setFloat(8, unlit.r)
      ..setFloat(9, unlit.g)
      ..setFloat(10, unlit.b)
      ..setFloat(11, unlit.a)
      ..setFloat(12, bright.r)
      ..setFloat(13, bright.g)
      ..setFloat(14, bright.b)
      ..setFloat(15, glint)
      ..setFloat(16, spread)
      ..setFloat(17, spot.value.$1.dx)
      ..setFloat(18, spot.value.$1.dy)
      ..setFloat(19, spot.value.$2)
      ..setFloat(20, spotSize);
    // Шейдер считаем только у края: середина большой панели пуста.
    final inset = width + 2 * pixel;
    final r = math.min(radius, size.shortestSide / 2);
    if (size.shortestSide <= 2 * inset) {
      canvas.drawRect(rect, Paint()..shader = s);
    } else {
      canvas.drawDRRect(
        RRect.fromRectAndRadius(rect, Radius.zero),
        RRect.fromRectAndRadius(
          rect.deflate(inset),
          Radius.circular(math.max(0, r - inset)),
        ),
        Paint()..shader = s,
      );
    }
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.shader != shader ||
      old.angle != angle ||
      old.spot != spot ||
      old.spread != spread ||
      old.radius != radius ||
      old.color != color ||
      old.unlit != unlit ||
      old.width != width ||
      old.glint != glint ||
      old.pixel != pixel;
}
