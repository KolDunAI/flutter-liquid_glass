import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/scheduler.dart' show SchedulerBinding, Ticker;
import 'package:material_ui/material_ui.dart';

import 'glass_light.dart';
import 'glass_tuning.dart';

/// Глобальное магнитное состояние указателя: одна точка на всё приложение.
///
/// Оптимизация по замыслу: вместо тикера и стейта в КАЖДОМ элементе —
/// один тикер на приложение, который живёт только пока идёт анимация
/// (движение мыши / пружина после отпускания) и останавливается, когда
/// всё осело. Элементы слушают [revision] через AnimatedBuilder и при
/// этом не перестраивают своё содержимое (child кешируется).
///
/// Пружины: точка указателя догоняет реальную с лёгким отставанием
/// (магнитное притяжение), amount возвращается к 0 без перелёта в минус
/// (перелёт давал двойное мигание при снятии выделения).
/// Hover (мышь/стилус) — amount 0.4, нажатие — 0.9, отпустили — к 0.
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

  /// Указатель сейчас зажат (палец/кнопка стилуса/мыши внизу).
  bool get isDown => _phase == 2;

  // Реестр морф-элементов для выбора ближайшего к указателю: ближайший
  // магнитится сильнее и растёт больше остальных (winner-take-all),
  // остальные лишь слегка подтягиваются. Прямоугольники докладывают
  // сами MagneticMorph при каждом билде; ближайший пересчитывается
  // в тике до уведомления слушателей.
  final Map<Object, Rect> _morphRects = {};
  Object? _nearestKey;
  double _nearestDistance = double.infinity;

  Object? get nearestKey => _nearestKey;
  double get nearestDistance => _nearestDistance;

  void reportMorph(Object key, Rect globalRect) {
    _morphRects[key] = globalRect;
  }

  void unregisterMorph(Object key) {
    _morphRects.remove(key);
    if (identical(_nearestKey, key)) {
      _nearestKey = null;
      _nearestDistance = double.infinity;
    }
  }

  void _recomputeNearest() {
    var best = double.infinity;
    Object? bestKey;
    for (final e in _morphRects.entries) {
      final r = e.value;
      final dx = targetPoint.dx < r.left
          ? r.left - targetPoint.dx
          : (targetPoint.dx > r.right ? targetPoint.dx - r.right : 0.0);
      final dy = targetPoint.dy < r.top
          ? r.top - targetPoint.dy
          : (targetPoint.dy > r.bottom ? targetPoint.dy - r.bottom : 0.0);
      final d2 = dx * dx + dy * dy;
      if (d2 < best) {
        best = d2;
        bestKey = e.key;
      }
    }
    _nearestKey = bestKey;
    _nearestDistance = best == double.infinity
        ? double.infinity
        : math.sqrt(best);
  }

  /// 0 — нет указателя, 1 — hover, 2 — нажатие.
  int _phase = 0;
  // 0.9 и 0.4 — сила, под которую подобраны рост и сдвиг кнопок.
  double get _targetAmount => _phase == 2
      ? 0.9
      : _phase == 1
      ? 0.4
      : 0.0;

  Ticker? _ticker;
  SchedulerBinding? _binding;
  Duration? _lastElapsed;
  int _calmTicks = 0;

  void down(Offset global) {
    _phase = 2;
    targetPoint = global;
    _recomputeNearest();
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

  /// Курсор ушёл из окна: притяжение и блики гаснут. Зажатый указатель
  /// продолжает вести, его отпускание придёт отдельно.
  void leave() {
    if (_phase == 1) up();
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
    _calmTicks = 0;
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

    final speed = GlassParam.magnetSpeed.value;
    final stiff = speed * speed;

    // Подшаги: устойчивее при низком FPS и резком dt после паузы.
    for (var i = 0; i < 4; i++) {
      final h = dt / 4;
      // Точка: k=240, ζ=0.9 → c≈27.9 (почти без перелёта через цель).
      final ap =
          (targetPoint - point) * 240.0 * stiff - _pointVel * 27.9 * speed;
      _pointVel += ap * h;
      point += _pointVel * h;
      // Количество: k=210, ζ=0.85 → c≈24.6 (без желейного перелёта:
      // обратный ход amount в минус давал второе мигание при снятии).
      final aa =
          (_targetAmount - amount) * 210.0 * stiff - _amountVel * 24.6 * speed;
      _amountVel += aa * h;
      amount += _amountVel * h;
    }

    _recomputeNearest();
    revision.value++;

    // Указатель стоит на месте — кадры не нужны, даже если он над окном или
    // зажат; следующее движение снова запустит тикер. Ещё несколько тактов
    // даём элементам: они сглаживают передачу «ближайшего» сами.
    final settled =
        (_targetAmount - amount).abs() < 0.002 &&
        _amountVel.abs() < 0.02 &&
        (targetPoint - point).distance < 0.25 &&
        _pointVel.distance < 1.0;
    _calmTicks = settled ? _calmTicks + 1 : 0;
    if (_calmTicks >= 24) {
      amount = _targetAmount;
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
/// не притягивается; интерфейс при этом не ломается.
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
    GlassLight.instance.glow.reset();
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
      child: MouseRegion(
        // Не opaque: false — тогда предки считали бы касание промахом и
        // «тап мимо» (TapRegion) не работал бы.
        hitTestBehavior: HitTestBehavior.translucent,
        onExit: (_) => mp.leave(),
        child: widget.child,
      ),
    );
  }
}

/// Магнитное притяжение элемента к указателю — ТОЛЬКО положением и
/// размером: элемент сдвигается к курсору/пальцу/стилусу (на [maxShift] px
/// максимум) и чуть растёт ([scaleBoost]). Никакой деформации контура,
/// клипов и трансформов с перекосом: форма элемента не меняется,
/// hit-test не страдает (трансформ — только отрисовка).
///
/// Кадр даёт глобальный [MagneticPointer]; сам виджет ничего не
/// анимирует. Вне зоны влияния ([influence] px от элемента) и в покое
/// (amount≈0) возвращается чистый child — нулевая цена в idle.
class MagneticMorph extends StatefulWidget {
  const MagneticMorph({
    super.key,
    required this.child,
    this.maxShift = 6,
    this.scaleBoost = 0.07,
    this.maxGrowth = 9,
    this.influence = 90,
    this.enabled = true,
  });

  final Widget child;

  /// Максимум, на сколько элемент сдвигается к указателю, px.
  final double maxShift;

  /// Прирост масштаба при полном притяжении (1.0 → 1.07).
  final double scaleBoost;

  /// Абсолютный потолок роста границы с каждой стороны, px: большие
  /// кнопки (капсулы, вкладки) растут не сильнее маленьких.
  final double maxGrowth;

  /// Радиус притяжения от границ элемента, px: за ним притяжения нет,
  /// внутри — гаусс с σ = influence/2.5. В Multiedy кнопки используют 36
  /// (чуть меньше кнопки), вкладки сегментов — 24.
  final double influence;

  final bool enabled;

  @override
  State<MagneticMorph> createState() => _MagneticMorphState();
}

class _MagneticMorphState extends State<MagneticMorph> {
  // Кеш геометрии: AnimatedBuilder-контекст в первом кадре может не найти
  // render-object; последние валидные размер/локальная точка служат фолбэком.
  RenderBox? _naturalBox;
  Size? _size;
  Offset _local = Offset.zero;
  // Сглаженный вес «я ближайший»: 1 у победителя, 0 у остальных;
  // экспоненциальное сглаживание по такту даёт плавную передачу.
  double _w = 0;

  @override
  void dispose() {
    MagneticPointer.instance.unregisterMorph(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final mp = MagneticPointer.instance;
    // Под открытым диалогом или меню элементы не тянутся к указателю.
    final covered = !(ModalRoute.isCurrentOf(context) ?? true);
    if (covered) mp.unregisterMorph(this);
    return AnimatedBuilder(
      animation: mp.revision,
      child: widget.child,
      builder: (context, child) {
        // Трансформ присутствует ВСЕГДА (в покое — единичная матрица):
        // структура дерева не переключается при активации, поэтому
        // элемент не перемонтируется на середине нажатия и распознаватели
        // жестов не теряются. Переключать plain↔Transform нельзя.
        // Касания — по исходной форме, не по притянутой к пальцу:
        // кнопка не нажимается, если палец рядом, а не на ней.
        Widget identity() => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity(),
          transformHitTests: false,
          child: child,
        );
        if (covered || !mp.hasPoint || mp.amount.abs() < 0.003) {
          return identity();
        }
        if (MediaQuery.disableAnimationsOf(context)) return identity();

        final found = context.findRenderObject() as RenderBox?;
        if (found != null && found.hasSize) {
          _naturalBox = found;
          _size = found.size;
        }
        final box = _naturalBox ?? found;
        if (box != null && box.hasSize) {
          _size = box.size;
          _local = box.globalToLocal(mp.point);
          // Докладываем геометрию для выбора ближайшего элемента.
          mp.reportMorph(this, box.localToGlobal(Offset.zero) & box.size);
        }
        final size = _size;
        if (size == null || size.width <= 0 || size.height <= 0) {
          return identity();
        }
        // Строгий winner-take-all: притягивается ТОЛЬКО один элемент —
        // ближайший к указателю (и при нажатии, и при курсоре); соседи
        // остаются в полном покое. Вес «ближайшести» сглаживается по
        // такту: при смене победителя прежний элемент не скачком возвращается
        // к обычному размеру (жёсткое переключение давало скачок масштаба
        // в один кадр — видимое мигание), а плавно гаснет, пока новый
        // плавно растёт.
        final isNearest = identical(mp.nearestKey, this);
        _w += ((isNearest ? 1.0 : 0.0) - _w) * 0.18;
        if (_w < 0.02) return identity();

        // Притяжение — строго по нормальному распределению и только
        // в радиусе `influence` от границ элемента: за радиусом гейт
        // жёстко ноль, внутри — гаусс с σ = radius/2.5.
        final dx = _local.dx < 0
            ? -_local.dx
            : (_local.dx > size.width ? _local.dx - size.width : 0.0);
        final dy = _local.dy < 0
            ? -_local.dy
            : (_local.dy > size.height ? _local.dy - size.height : 0.0);
        final dist2 = dx * dx + dy * dy;
        final radius = widget.influence;
        if (dist2 > radius * radius) return identity();
        final sigma = radius / 2.5;
        final gate = math.exp(-dist2 / (2 * sigma * sigma));

        // Без отрицательного перелёта: обратный ход в минус вызывал
        // второе мигание масштаба при снятии выделения.
        final amount =
            (mp.amount * gate * _w).clamp(0.0, 1.15) * GlassParam.magnet.value;
        if (amount.abs() < 0.003) return identity();

        // Сдвиг к указателю: пропорционален расстоянию от центра
        // (в центре кнопки тянуть некуда), с потолком maxShift.
        final center = Offset(size.width / 2, size.height / 2);
        final v = _local - center;
        final len = v.distance;
        final reach = len < 0.5 ? 0.0 : math.min(1.0, len / 36);
        final shiftMag = amount * widget.maxShift * _w * reach;
        final shift = len < 0.5 ? Offset.zero : v * (shiftMag / len);
        var scale = 1 + widget.scaleBoost * (0.3 + (2.4 - 0.3) * _w) * amount;
        // Абсолютный порог роста: граница уходит наружу не больше
        // чем на maxGrowth px с каждой стороны, какими бы ни были
        // номинальные размеры элемента.
        final longest = math.max(size.width, size.height);
        if (longest > 0) {
          final cap = 1 + (2 * widget.maxGrowth) / longest;
          if (scale > cap) scale = cap;
        }

        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..translateByDouble(shift.dx, shift.dy, 0, 1)
            ..scaleByDouble(scale, scale, 1, 1),
          transformHitTests: false,
          child: child,
        );
      },
    );
  }
}
