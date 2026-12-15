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

        // Расширению контура нужно место для отрисовки ВНЕ исходного
        // прямоугольника: вокруг элемента — запас `room`, элемент
        // центрируется в нём с исходным размером (раскладка слота не
        // меняется: увеличенный бокс рисуется поверх через Stack).
        // При чистом слиянии с границей (amount≈0) запас не нужен —
        // контур уплощается внутри существующей геометрии.
        final room = amount.abs() < 0.003 ? 0.0 : widget.maxExpand + 3;
        final pressRoom = _local + Offset(room, room);
        final centerRoom = Offset(
          size.width / 2 + room,
          size.height / 2 + room,
        );
        final boundsLocal = Rect.fromLTRB(
          -origin.dx + room,
          -origin.dy + room,
          screen.width - origin.dx + room,
          screen.height - origin.dy + room,
        );
        final clip = ClipPath(
          clipper: _MagneticClipper(
            radius: widget.radius,
            press: pressRoom,
            amount: amount,
            strength: widget.strength,
            maxExpand: widget.maxExpand,
            inset: room,
            childSize: size,
            bounds: boundsLocal,
            center: centerRoom,
          ),
          child: child,
        );
        if (room == 0) return clip;
        // ВАЖНО: не OverflowBox — он занимает constraints.biggest слота
        // (весь доступный размер) и при активации элемент «прыгает»/
        // растягивается на весь слот, ломая попадания. Здесь слоту
        // отдаётся ровно исходный размер (SizedBox), а увеличенный
        // внутренний бокс рисуется поверх через Stack с Clip.none.
        return SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                width: size.width + 2 * room,
                height: size.height + 2 * room,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: size.width,
                      maxHeight: size.height,
                    ),
                    child: clip,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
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

  /// Слияние с границей экрана «как вода»: точка за границей уплощается
  /// на линию границы и растекается вдоль неё от центра элемента —
  /// получается плоский контактный участок с мягкими менисками по краям
  /// (сглаживание квадратичными кривыми довершает форму), а не жёсткая
  /// обрезка прямоугольным клипом экрана.
  Offset _mergeIntoBounds(Offset q) {
    var p = q;
    // Растекание вдоль касательной пропорционально глубине захода.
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

  @override
  Path getClip(Size size) {
    final w = childSize.width;
    final h = childSize.height;
    final o = inset; // левый/верхний край исходного прямоугольника
    if (w <= 0 || h <= 0) return Path()..addRect(Offset.zero & size);
    final r = math.min(radius, math.min(w, h) / 2);
    // σ гаусса: широкая, гладкая «линза» вокруг указателя.
    final sigma = math.max(14.0, math.min(w, h) * 0.5);
    const unit = 7.0;

    final pts = <Offset>[];
    void addPoint(Offset p, Offset normal) {
      final d = (press - p).distance;
      final fall = math.exp(-(d * d) / (2 * sigma * sigma));
      final disp = normal * (fall * amount * strength * maxExpand);
      pts.add(_mergeIntoBounds(p + disp));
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

    edge(Offset(o + r, o), Offset(o + w - r, o), const Offset(0, -1));
    corner(Offset(o + w - r, o + r), -math.pi / 2);
    edge(Offset(o + w, o + r), Offset(o + w, o + h - r), const Offset(1, 0));
    corner(Offset(o + w - r, o + h - r), 0);
    edge(Offset(o + w - r, o + h), Offset(o + r, o + h), const Offset(0, 1));
    corner(Offset(o + r, o + h - r), math.pi / 2);
    edge(Offset(o, o + h - r), Offset(o, o + r), const Offset(-1, 0));
    corner(Offset(o + r, o + r), math.pi);

    final path = Path();
    if (pts.length < 3) {
      path.addRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(o, o, w, h), Radius.circular(r)),
      );
      return path;
    }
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
