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

  /// Указатель сейчас зажат (палец/кнопка стилуса/мыши внизу).
  bool get isDown => _phase == 2;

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
    this.influence = 90,
    this.enabled = true,
  });

  final Widget child;

  /// Максимум, на сколько элемент сдвигается к указателю, px.
  final double maxShift;

  /// Прирост масштаба при полном притяжении (1.0 → 1.07).
  final double scaleBoost;

  /// Дальше этого расстояния от элемента притяжение не применяется.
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
        }
        final size = _size;
        if (size == null || size.width <= 0 || size.height <= 0) {
          return identity();
        }

        // Гейт близости: далеко от указателя элемент не трогаем вообще.
        final dx = _local.dx < 0
            ? -_local.dx
            : (_local.dx > size.width ? _local.dx - size.width : 0.0);
        final dy = _local.dy < 0
            ? -_local.dy
            : (_local.dy > size.height ? _local.dy - size.height : 0.0);
        final dist2 = dx * dx + dy * dy;
        final inf = widget.influence;
        final gate = math.exp(-dist2 / (2 * inf * inf));
        if (gate < 0.02) return identity();

        // Небольшой отрицательный минимум — обратное «желе» при отпускании.
        final amount = (mp.amount * gate).clamp(-0.25, 1.15);
        if (amount.abs() < 0.003) return identity();

        // Сдвиг к указателю: пропорционален расстоянию от центра
        // (в центре кнопки тянуть некуда), с потолком maxShift.
        final center = Offset(size.width / 2, size.height / 2);
        final v = _local - center;
        final len = v.distance;
        final reach = len < 0.5 ? 0.0 : math.min(1.0, len / 36);
        final shiftMag = amount * widget.maxShift * reach;
        final shift = len < 0.5 ? Offset.zero : v * (shiftMag / len);
        final scale = 1 + widget.scaleBoost * amount;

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
