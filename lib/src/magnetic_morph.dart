import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/scheduler.dart' show SchedulerBinding, Ticker;
import 'package:material_ui/material_ui.dart';

/// Глобальное магнитное состояние указателя: одна точка на всё приложение.
///
/// Оптимизация по замыслу: вместо тикера и стейта в КАЖДОМ элементе —
/// один тикер на приложение, который живёт только пока идёт анимация
/// (движение мыши / пружина после отпускания) и останавливается, когда
/// всё осело. Элементы слушают [revision] через AnimatedBuilder и при
/// этом не перестраивают своё содержимое (child кешируется).
///
/// Пружины: точка указателя догоняет реальную с лёгким отставанием
/// (магнитное притяжение), amount подпрыгивает с перелётом при
/// отпускании (желейный возврат). Hover (мышь/стилус) — amount 0.45,
/// нажатие — 1.0, отпустили — пружина назад к 0.
class MagneticPointer {
  MagneticPointer._();

  static final MagneticPointer instance = MagneticPointer._();

  /// Бампится каждый кадр анимации; слушают MagneticMorph-виджеты.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  Offset targetPoint = Offset.zero;
  Offset point = Offset.zero;
  Offset _pointVel = Offset.zero;

  double amount = 0;
  double _amountVel = 0;

  bool _hasPoint = false;
  bool get hasPoint => _hasPoint;

  /// 0 — нет указателя, 1 — hover, 2 — нажатие.
  int _phase = 0;
  double get _targetAmount => _phase == 2
      ? 1.0
      : _phase == 1
      ? 0.45
      : 0.0;

  Ticker? _ticker;
  SchedulerBinding? _binding;
  Duration? _lastElapsed;

  void down(Offset global) {
    _phase = 2;
    targetPoint = global;
    if (!_hasPoint) {
      point = global;
      _hasPoint = true;
    }
    _start();
  }

  void move(Offset global, PointerDeviceKind kind) {
    if (_phase == 2) {
      targetPoint = global;
      _start();
    } else if (kind == PointerDeviceKind.mouse ||
        kind == PointerDeviceKind.stylus ||
        kind == PointerDeviceKind.invertedStylus) {
      hover(global);
    }
  }

  void hover(Offset global) {
    if (_phase == 2) {
      targetPoint = global;
      return;
    }
    _phase = 1;
    targetPoint = global;
    if (!_hasPoint) {
      point = global;
      _hasPoint = true;
    }
    _start();
  }

  void up() {
    _phase = 0;
    _start();
  }

  /// Полный сброс (корень экрана размонтирован — тесты/смена экранов).
  void reset() {
    _phase = 0;
    amount = 0;
    _amountVel = 0;
    _pointVel = Offset.zero;
    _hasPoint = false;
    _stopTicker();
    revision.value++;
  }

  void _start() {
    final b = SchedulerBinding.instance;
    if (_ticker == null || !identical(_binding, b)) {
      _ticker?.dispose();
      _binding = b;
      _lastElapsed = null;
      _ticker = Ticker(_onTick);
    }
    if (!_ticker!.isActive) {
      _lastElapsed = null;
      _ticker!.start();
    }
  }

  void _stopTicker() {
    _ticker?.stop(canceled: true);
    _lastElapsed = null;
  }

  void _onTick(Duration elapsed) {
    final last = _lastElapsed;
    _lastElapsed = elapsed;
    var dt = last == null ? 0.016 : (elapsed - last).inMicroseconds / 1e6;
    if (dt <= 0) dt = 0.016;
    dt = dt.clamp(0.001, 0.05);

    // Два подшага: устойчивее при низком FPS и резком dt после паузы.
    for (var i = 0; i < 2; i++) {
      final h = dt / 2;
      // Точка: k=240, ζ=0.7 → c≈21.7 (догоняет без сильного перелёта).
      final ap = (targetPoint - point) * 240.0 - _pointVel * 21.7;
      _pointVel += ap * h;
      point += _pointVel * h;
      // Количество: k=210, ζ=0.52 → c≈15.1 (желейный перелёт на отпускании).
      final aa = (_targetAmount - amount) * 210.0 - _amountVel * 15.1;
      _amountVel += aa * h;
      amount += aa * h;
    }

    revision.value++;

    final settled =
        _phase == 0 &&
        amount.abs() < 0.002 &&
        _amountVel.abs() < 0.02 &&
        (targetPoint - point).distance < 0.25 &&
        _pointVel.distance < 1.0;
    if (settled) {
      amount = 0;
      _amountVel = 0;
      point = targetPoint;
      _pointVel = Offset.zero;
      revision.value++;
      _stopTicker();
    }
  }
}

/// Подключаемый хост глобального указателя: один [Listener] на всё
/// приложение, питает [MagneticPointer] (курсор/палец/стилус, вкл. hover).
///
/// Использование: обернуть тело приложения один раз —
/// `MaterialApp(builder: (context, child) => MagneticPointerHost(child: child))`
/// (или в `builder` старше любого экрана). Без хоста MagneticMorph просто
/// не деформируется; интерфейс при этом не ломается.
class MagneticPointerHost extends StatefulWidget {
  const MagneticPointerHost({super.key, required this.child});

  final Widget child;

  @override
  State<MagneticPointerHost> createState() => _MagneticPointerHostState();
}

class _MagneticPointerHostState extends State<MagneticPointerHost> {
  @override
  void dispose() {
    // Глобальный тикер обязан умереть вместе с хостом: иначе висит
    // «animation still running» при размонтировании (тесты, смена рута).
    MagneticPointer.instance.reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mp = MagneticPointer.instance;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => mp.down(e.position),
      onPointerMove: (e) => mp.move(e.position, e.kind),
      onPointerHover: (e) => mp.hover(e.position),
      onPointerUp: (_) => mp.up(),
      onPointerCancel: (_) => mp.up(),
      child: widget.child,
    );
  }
}

/// Расширяет ТОЛЬКО контур элемента у указателя: граница возле
/// курсора/пальца/стилуса чуть выпячивается наружу сглаженной формой
/// нормального распределения (гаусс по расстоянию до указателя).
/// Никаких трансформов и перспектив всего контейнера — сам элемент,
/// его содержимое и раскладка неподвижны.
///
/// Сам виджет ничего не анимирует сам: кадр даёт глобальный
/// [MagneticPointer]. Вне зоны влияния ([influence] px от элемента)
/// возвращается чистый child — ни клиппа, ни репейнтов.
/// В покое (amount≈0) — тоже чистый child: нулевая цена в idle.
class MagneticMorph extends StatefulWidget {
  const MagneticMorph({
    super.key,
    required this.child,
    required this.radius,
    this.maxExpand = 5,
    this.strength = 1,
    this.influence = 120,
    this.enabled = true,
    this.expandFill,
    this.expandBorder,
  });

  final Widget child;

  /// Базовый радиус скругления контура.
  final double radius;

  /// Максимум расширения контура у указателя, px (пик гаусс-профиля).
  final double maxExpand;

  /// Сила расширения контура (множитель пика гаусса, обычно 1).
  final double strength;

  /// Дальше этого расстояния от элемента анимация не применяется.
  final double influence;

  final bool enabled;

  /// Заливка и кайма кольца расширения за элементом. Ожидается цвет
  /// заливки самого элемента (у кнопок — её fill/border): кольцо —
  /// тот же контур, расширенный гауссом у указателя; сам child при
  /// этом НЕ клипится и не смещается (hit-test не страдает).
  final Color? expandFill;
  final Color? expandBorder;

  @override
  State<MagneticMorph> createState() => _MagneticMorphState();
}

class _MagneticMorphState extends State<MagneticMorph> {
  // Кеш «естественного» render-object (в обычном, не-overflow состоянии):
  // через него считаем локальную точку и размер в обоих состояниях.
  RenderBox? _naturalBox;
  Size? _size;
  Offset _local = Offset.zero;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final mp = MagneticPointer.instance;
    return AnimatedBuilder(
      animation: mp.revision,
      child: widget.child,
      builder: (context, child) {
        if (MediaQuery.disableAnimationsOf(context)) return child!;

        // Естественный render-object: в покое это сам child, в активном
        // состоянии — наш Stack с явным SizedBox исходного размера;
        // в обоих случаях его size/globalToLocal дают естественную
        // геометрию элемента (без «роста» слота).
        final found = context.findRenderObject() as RenderBox?;
        if (found != null && found.hasSize) {
          _naturalBox = found;
          _size = found.size;
        }
        final box = _naturalBox ?? found;
        if (box != null && box.hasSize) {
          _size = box.size;
          _local = mp.hasPoint
              ? box.globalToLocal(mp.point)
              : Offset(box.size.width / 2, box.size.height / 2);
        }
        final size = _size;
        if (size == null || size.width <= 0 || size.height <= 0) {
          return child!;
        }

        // Граница экрана в локальных координатах элемента. Контур,
        // пересекающий её, не обрезается прямоугольным клипом, а
        // уплощается вдоль границы и растекается (см. _MagneticClipper).
        final view = View.of(context);
        final screen = view.physicalSize / view.devicePixelRatio;
        final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
        final globalRect = origin & size;
        final crossing =
            globalRect.left < 0 ||
            globalRect.top < 0 ||
            globalRect.right > screen.width ||
            globalRect.bottom > screen.height;
        final hasAmount = mp.hasPoint && mp.amount.abs() >= 0.003;
        if (!hasAmount && !crossing) return child!;

        // Гейт близости: далеко от указателя контур не трогаем —
        // но пересечение с границей экрана обрабатываем всегда.
        final dx = _local.dx < 0
            ? -_local.dx
            : (_local.dx > size.width ? _local.dx - size.width : 0.0);
        final dy = _local.dy < 0
            ? -_local.dy
            : (_local.dy > size.height ? _local.dy - size.height : 0.0);
        final dist2 = dx * dx + dy * dy;
        final inf = widget.influence;
        final gate = math.exp(-dist2 / (2 * inf * inf));
        if (!crossing && gate < 0.02) return child!;

        // Небольшой отрицательный минимум — обратное «желе» при отпускании.
        final amount = hasAmount ? (mp.amount * gate).clamp(-0.25, 1.15) : 0.0;
        if (amount.abs() < 0.003 && !crossing) return child!;

        // Чистое слияние с границей экрана (amount≈0, элемент реально
        // пересекает край): клипим в естественных координатах (inset 0)
        // — контур уплощается внутри существующей геометрии.
        if (amount.abs() < 0.003) {
          return ClipPath(
            clipper: _MagneticClipper(
              radius: widget.radius,
              press: _local,
              amount: 0,
              strength: widget.strength,
              maxExpand: widget.maxExpand,
              inset: 0,
              childSize: size,
              bounds: Rect.fromLTRB(
                -origin.dx,
                -origin.dy,
                screen.width - origin.dx,
                screen.height - origin.dy,
              ),
              center: Offset(size.width / 2, size.height / 2),
            ),
            child: child,
          );
        }

        // Активное расширение: ребёнка НЕ клипим и НЕ трансформируем —
        // за ним отдельным слоем рисуется кольцо по расширенному гауссом
        // контуру (заливка+кайма элемента). Слот при этом остаётся ровно
        // исходного размера (SizedBox), кольцо рисуется поверх через
        // Stack с Clip.none и не участвует в hit-test.
        final room = widget.maxExpand + 3;
        return SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -room,
                top: -room,
                width: size.width + 2 * room,
                height: size.height + 2 * room,
                child: CustomPaint(
                  painter: _ExpandRingPainter(
                    radius: widget.radius,
                    press: _local + Offset(room, room),
                    amount: amount,
                    strength: widget.strength,
                    maxExpand: widget.maxExpand,
                    inset: room,
                    childSize: size,
                    bounds: Rect.fromLTRB(
                      -origin.dx + room,
                      -origin.dy + room,
                      screen.width - origin.dx + room,
                      screen.height - origin.dy + room,
                    ),
                    center: Offset(
                      size.width / 2 + room,
                      size.height / 2 + room,
                    ),
                    fill: widget.expandFill,
                    border: widget.expandBorder,
                  ),
                ),
              ),
              child!,
            ],
          ),
        );
      },
    );
  }
}

/// Точки контура прямоугольника [rect]: каждая выпячена НАРУЖУ по
/// нормали гауссом от расстояния до [press] (пик — `maxExpand` у
/// указателя, гладкое затухание вдаль) и слита с границей [bounds]
/// (точки за границей уплощаются на неё и растекаются вдоль).
/// Возвращает точки с фактической величиной смещения для каймы.
List<({Offset point, double disp})> _magneticContourPoints({
  required Rect rect,
  required double radius,
  required Offset press,
  required double amount,
  required double strength,
  required double maxExpand,
  required Rect bounds,
  required Offset center,
}) {
  final w = rect.width;
  final h = rect.height;
  final o = rect.topLeft;
  if (w <= 0 || h <= 0) return const [];
  final r = math.min(radius, math.min(w, h) / 2);
  final sigma = math.max(14.0, math.min(w, h) * 0.5);
  const unit = 7.0;

  Offset merge(Offset q) {
    var p = q;
    if (p.dy < bounds.top) {
      final excess = math.min(bounds.top - p.dy, 12.0);
      final spread = 1 + 0.3 * (excess / 12);
      p = Offset(center.dx + (p.dx - center.dx) * spread, bounds.top + 0.5);
    } else if (p.dy > bounds.bottom) {
      final excess = math.min(p.dy - bounds.bottom, 12.0);
      final spread = 1 + 0.3 * (excess / 12);
      p = Offset(center.dx + (p.dx - center.dx) * spread, bounds.bottom - 0.5);
    }
    if (p.dx < bounds.left) {
      final excess = math.min(bounds.left - p.dx, 12.0);
      final spread = 1 + 0.3 * (excess / 12);
      p = Offset(bounds.left + 0.5, center.dy + (p.dy - center.dy) * spread);
    } else if (p.dx > bounds.right) {
      final excess = math.min(p.dx - bounds.right, 12.0);
      final spread = 1 + 0.3 * (excess / 12);
      p = Offset(bounds.right - 0.5, center.dy + (p.dy - center.dy) * spread);
    }
    return p;
  }

  final pts = <({Offset point, double disp})>[];
  void addPoint(Offset p, Offset normal) {
    final d = (press - p).distance;
    final fall = math.exp(-(d * d) / (2 * sigma * sigma));
    final mag = fall * amount * strength * maxExpand;
    pts.add((point: merge(p + normal * mag), disp: mag.abs()));
  }

  void edge(Offset a, Offset b, Offset normal) {
    final len = (b - a).distance;
    final steps = math.max(1, (len / unit).ceil());
    for (var i = 0; i < steps; i++) {
      addPoint(Offset.lerp(a, b, i / steps)!, normal);
    }
  }

  void corner(Offset c, double startAngle) {
    final steps = math.max(2, ((math.pi / 2 * r) / unit).ceil());
    for (var i = 0; i < steps; i++) {
      final a = startAngle + (math.pi / 2) * (i / steps);
      final n = Offset(math.cos(a), math.sin(a));
      addPoint(Offset(c.dx + n.dx * r, c.dy + n.dy * r), n);
    }
  }

  edge(Offset(o.dx + r, o.dy), Offset(o.dx + w - r, o.dy), const Offset(0, -1));
  corner(Offset(o.dx + w - r, o.dy + r), -math.pi / 2);
  edge(
    Offset(o.dx + w, o.dy + r),
    Offset(o.dx + w, o.dy + h - r),
    const Offset(1, 0),
  );
  corner(Offset(o.dx + w - r, o.dy + h - r), 0);
  edge(
    Offset(o.dx + w - r, o.dy + h),
    Offset(o.dx + r, o.dy + h),
    const Offset(0, 1),
  );
  corner(Offset(o.dx + r, o.dy + h - r), math.pi / 2);
  edge(Offset(o.dx, o.dy + h - r), Offset(o.dx, o.dy + r), const Offset(-1, 0));
  corner(Offset(o.dx + r, o.dy + r), math.pi);
  return pts;
}

/// Замкнутый сглаженный путь через точки (квадратичные кривые по серединам).
Path _smoothClosedPath(List<Offset> pts) {
  final path = Path();
  if (pts.length < 3) return path;
  var mid = (pts.last + pts.first) / 2;
  path.moveTo(mid.dx, mid.dy);
  for (var i = 0; i < pts.length; i++) {
    final p = pts[i];
    final next = pts[(i + 1) % pts.length];
    final m = (p + next) / 2;
    path.quadraticBezierTo(p.dx, p.dy, m.dx, m.dy);
  }
  path.close();
  return path;
}

/// Контур скруглённого прямоугольника: каждая точка периметра
/// выпячивается НАРУЖУ по нормали гауссом (нормальным распределением)
/// от расстояния до [press] — пик у указателя, гладкое затухание вдаль.
/// Затем сглажен квадратичными кривыми (кривые, а не полигон).
/// Прямоугольник элемента лежит внутри [inset]-запаса вокруг него.
class _MagneticClipper extends CustomClipper<Path> {
  const _MagneticClipper({
    required this.radius,
    required this.press,
    required this.amount,
    required this.strength,
    required this.maxExpand,
    required this.inset,
    required this.childSize,
    required this.bounds,
    required this.center,
  });

  final double radius;
  final Offset press;
  final double amount;
  final double strength;
  final double maxExpand;

  /// Запас вокруг исходного прямоугольника (0 при чистом слиянии).
  final double inset;
  final Size childSize;

  /// Экран в локальных координатах: контур сливается с его границами.
  final Rect bounds;
  final Offset center;

  @override
  Path getClip(Size size) {
    final w = childSize.width;
    final h = childSize.height;
    if (w <= 0 || h <= 0) return Path()..addRect(Offset.zero & size);
    final pts = _magneticContourPoints(
      rect: Rect.fromLTWH(inset, inset, w, h),
      radius: radius,
      press: press,
      amount: amount,
      strength: strength,
      maxExpand: maxExpand,
      bounds: bounds,
      center: center,
    );
    if (pts.length < 3) {
      final r = math.min(radius, math.min(w, h) / 2);
      return Path()..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(inset, inset, w, h),
          Radius.circular(r),
        ),
      );
    }
    return _smoothClosedPath([for (final p in pts) p.point]);
  }

  @override
  bool shouldReclip(_MagneticClipper old) =>
      old.press != press ||
      old.amount != amount ||
      old.radius != radius ||
      old.strength != strength ||
      old.maxExpand != maxExpand ||
      old.inset != inset ||
      old.childSize != childSize ||
      old.bounds != bounds ||
      old.center != center;
}

/// Рисует кольцо расширения ЗА элементом: расширенный гауссом контур,
/// залитый [fill] элемента, и кайма только на дуге, где контур реально
/// выдвинут (disp > 0.8px). Сам элемент поверх не клипится и не двигается.
class _ExpandRingPainter extends CustomPainter {
  const _ExpandRingPainter({
    required this.radius,
    required this.press,
    required this.amount,
    required this.strength,
    required this.maxExpand,
    required this.inset,
    required this.childSize,
    required this.bounds,
    required this.center,
    required this.fill,
    required this.border,
  });

  final double radius;
  final Offset press;
  final double amount;
  final double strength;
  final double maxExpand;
  final double inset;
  final Size childSize;
  final Rect bounds;
  final Offset center;
  final Color? fill;
  final Color? border;

  @override
  void paint(Canvas canvas, Size size) {
    if (childSize.width <= 0 || childSize.height <= 0) return;
    final pts = _magneticContourPoints(
      rect: Rect.fromLTWH(inset, inset, childSize.width, childSize.height),
      radius: radius,
      press: press,
      amount: amount,
      strength: strength,
      maxExpand: maxExpand,
      bounds: bounds,
      center: center,
    );
    if (pts.length < 3) return;

    final fillColor = fill;
    if (fillColor != null) {
      canvas.drawPath(
        _smoothClosedPath([for (final p in pts) p.point]),
        Paint()..color = fillColor,
      );
    }

    final borderColor = border;
    if (borderColor != null) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = borderColor;
      // Дуги, где контур выдвинут: последовательные точки с disp>0.8.
      final n = pts.length;
      var i = 0;
      while (i < n) {
        if (pts[i].disp <= 0.8) {
          i++;
          continue;
        }
        final run = <Offset>[pts[i].point];
        var j = i + 1;
        while (j < i + n && pts[j % n].disp > 0.8) {
          run.add(pts[j % n].point);
          j++;
        }
        if (run.length > 1) {
          final path = Path()..moveTo(run.first.dx, run.first.dy);
          for (var k = 1; k < run.length; k++) {
            path.lineTo(run[k].dx, run[k].dy);
          }
          canvas.drawPath(path, paint);
        }
        i = j;
      }
    }
  }

  @override
  bool shouldRepaint(_ExpandRingPainter old) =>
      old.press != press ||
      old.amount != amount ||
      old.radius != radius ||
      old.strength != strength ||
      old.maxExpand != maxExpand ||
      old.inset != inset ||
      old.childSize != childSize ||
      old.bounds != bounds ||
      old.center != center ||
      old.fill != fill ||
      old.border != border;
}
