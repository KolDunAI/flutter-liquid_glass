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
/// (магнитное притяжение), amount возвращается к 0 без перелёта в минус
/// (перелёт давал двойное мигание при снятии выделения).
/// Hover (мышь/стилус) — amount 0.45, нажатие — 1.0, отпустили — к 0.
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
      // Точка: k=240, ζ=0.9 → c≈27.9 (почти без перелёта через цель).
      final ap = (targetPoint - point) * 240.0 - _pointVel * 27.9;
      _pointVel += ap * h;
      point += _pointVel * h;
      // Количество: k=210, ζ=0.85 → c≈24.6 (без желейного перелёта:
      // обратный ход amount в минус давал второе мигание при снятии).
      final aa = (_targetAmount - amount) * 210.0 - _amountVel * 24.6;
      _amountVel += aa * h;
      amount += aa * h;
    }

    _recomputeNearest();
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
  /// внутри — гаусс с σ = influence/2.5. Для кнопки 48px это 72
  /// (полторы кнопки).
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

  @override
  void dispose() {
    MagneticPointer.instance.unregisterMorph(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final mp = MagneticPointer.instance;
    return AnimatedBuilder(
      animation: mp.revision,
      child: widget.child,
      builder: (context, child) {
        // Трансформ присутствует ВСЕГДА (в покое — единичная матрица):
        // структура дерева не переключается при активации, поэтому
        // элемент не перемонтируется на середине нажатия и распознаватели
        // жестов не теряются. Переключать plain↔Transform нельзя.
        Widget identity() => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity(),
          child: child,
        );
        if (!mp.hasPoint || mp.amount.abs() < 0.003) return identity();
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
        // Ближайший к указателю магнитится сильнее и растёт больше
        // остальных — но вес «ближайшести» непрерывный (гаусс по разнице
        // дистанций до ближайшего элемента, ниже после gate): жёсткое
        // переключение победителя давало скачок масштаба и двойное
        // мигание при снятии выделения.

        // Притяжение — строго по нормальному распределению и только
        // в радиусе `influence` от границ элемента (для кнопки 48px —
        // 72px, полторы кнопки): за радиусом гейт жёстко ноль, внутри —
        // гаусс с σ = radius/2.5 (на границе радиуса хвост ≈2%).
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
        // Непрерывный вес ближайшего: 1 уnearest-элемента, плавно
        // спадает с ростом отставания по дистанции до него.
        final ownDist = math.sqrt(dist2);
        final delta = (ownDist - mp.nearestDistance).clamp(
          0.0,
          double.infinity,
        );
        final winnerWeight = math.exp(-(delta * delta) / (2 * 18 * 18));
        // Дальние кнопки почти не двигаются: слабый отклик — только
        // у непосредственных соседей ближайшей.
        if (winnerWeight < 0.05 && gate < 0.55) return identity();

        // Без отрицательного перелёта: обратный ход в минус вызывал
        // второе мигание масштаба при снятии выделения.
        final amount = (mp.amount * gate).clamp(0.0, 1.15);
        if (amount.abs() < 0.003) return identity();

        // Сдвиг к указателю: пропорционален расстоянию от центра
        // (в центре кнопки тянуть некуда), с потолком maxShift;
        // ближайшая кнопка тянется и растёт заметно сильнее прочих.
        final center = Offset(size.width / 2, size.height / 2);
        final v = _local - center;
        final len = v.distance;
        final reach = len < 0.5 ? 0.0 : math.min(1.0, len / 36);
        final shiftFactor = 0.15 + (2.2 - 0.15) * winnerWeight;
        final shiftMag = amount * widget.maxShift * shiftFactor * reach;
        final shift = len < 0.5 ? Offset.zero : v * (shiftMag / len);
        var scale =
            1 +
            widget.scaleBoost * (0.25 + (2.4 - 0.25) * winnerWeight) * amount;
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
          child: child,
        );
      },
    );
  }
}
