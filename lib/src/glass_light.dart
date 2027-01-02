import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'glass_tuning.dart';

/// Свет, общий для всего стекла приложения.
///
/// Как в iOS, блики на кромке зависят от формы стекла и от направления
/// света ([angle]); после [enableTilt] свет чуть поворачивается вместе с
/// телефоном. Палец блики не двигает: касание зажигает стекло изнутри
/// ([glow]).
class GlassLight {
  GlassLight._();

  static final GlassLight instance = GlassLight._();

  /// Направление на источник в покое (радианы, ось Y вниз): сверху слева.
  static double get restAngle => GlassParam.glintAngle.value * math.pi / 180;

  /// Поворот света от наклона, радианы.
  final ValueNotifier<double> tilt = ValueNotifier<double>(0);

  double get angle => restAngle + tilt.value;

  final GlassGlow glow = GlassGlow._();

  StreamSubscription<AccelerometerEvent>? _sensor;
  AppLifecycleListener? _lifecycle;
  double? _x;
  double _y = 0;

  /// Бликам есть куда догонять наклон; в руке, которая просто держит
  /// телефон, — нет.
  bool _turning = false;
  int _still = 0;

  /// Поворот света, радианы: меньший — дрожь руки, его не видно, а каждый
  /// кадр перерисовывает весь экран.
  static const _wake = 0.07, _step = 0.012;
  static const _period = Duration(milliseconds: 33);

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
    tilt.value = 0;
  }

  void _listen() {
    _sensor ??= accelerometerEventStream(samplingPeriod: _period).listen(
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

  /// Показание акселерометра, м/с². Дрожь руки сглаживается; свет трогается
  /// с места, только когда телефон правда наклонили, дальше идёт плавно и
  /// замирает, когда наклон закончился. Телефон, который просто держат,
  /// ничего не перерисовывает.
  @visibleForTesting
  void applyGravity(double x, double y) {
    final lag = GlassParam.glintLag.value;
    final k = lag <= 0
        ? 1.0
        : 1 - math.exp(-_period.inMilliseconds / 1000 / lag);
    _y = _x == null ? y : _y + (y - _y) * k;
    _x = _x == null ? x : _x! + (x - _x!) * k;
    const g = 9.81;
    final next =
        GlassParam.glintTilt.value *
        ((_x! / g).clamp(-1.0, 1.0) + 0.5 * (_y / g).clamp(-1.0, 1.0));
    final by = (next - tilt.value).abs();
    if (!_turning && by < _wake) return;
    _turning = true;
    if (by > _step) {
      _still = 0;
      // первый шаг — от места, где свет стоял: без скачка
      tilt.value += (next - tilt.value) * 0.4;
    } else if (++_still > 10) {
      _turning = false;
      _still = 0;
    }
  }
}

/// Свечение внутри стекла от касания: вспыхивает под пальцем, расходится по
/// элементу и слабее — по соседнему стеклу, после отпускания гаснет.
class GlassGlow extends ChangeNotifier {
  GlassGlow._();

  Offset _target = Offset.zero;
  Offset point = Offset.zero;
  double strength = 0;
  double sigma = 0;

  /// Стекло, на которое нажали, и его экран: стекло под открытым диалогом
  /// от касания диалога не светится.
  Object? owner;
  Object? route;

  int? _pointer;
  Ticker? _ticker;
  SchedulerBinding? _binding;
  Duration? _last;

  bool get isLit => strength > 0;

  /// Касание попало на стекло. Из вложенных друг в друга элементов первым
  /// событие получает внутренний, он и светит.
  void press(PointerDownEvent e, Object owner, Object? route) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    this.owner = owner;
    this.route = route;
    point = _target = e.position;
    sigma = GlassParam.glowStart.value;
    GestureBinding.instance.pointerRouter.addRoute(e.pointer, _route);
    _run();
  }

  void _route(PointerEvent e) {
    if (e is PointerMoveEvent) {
      _target = e.position;
      _run();
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _release();
      _run();
    }
  }

  void _release() {
    final p = _pointer;
    if (p == null) return;
    GestureBinding.instance.pointerRouter.removeRoute(p, _route);
    _pointer = null;
  }

  /// Погасить сразу (корень приложения размонтирован).
  void reset() {
    _release();
    _ticker?.stop(canceled: true);
    _last = null;
    strength = 0;
    owner = route = null;
  }

  void _run() {
    final b = SchedulerBinding.instance;
    if (_ticker == null || !identical(_binding, b)) {
      _ticker?.dispose();
      _binding = b;
      _ticker = Ticker(_tick);
    }
    if (!_ticker!.isActive) {
      _last = null;
      _ticker!.start();
    }
  }

  void _tick(Duration t) {
    final dt = ((t - (_last ?? t)).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = t;
    final down = _pointer != null;
    // время в настройках — до 95 % пути, это три постоянных времени
    double k(double tau) => tau <= 0 ? 1 : 1 - math.exp(-dt / tau);
    strength +=
        ((down ? 1 : 0) - strength) *
        k((down ? GlassParam.glowAttack : GlassParam.glowRelease).value / 3);
    final end = math.max(GlassParam.glowStart.value, GlassParam.glowEnd.value);
    sigma += (end - sigma) * k(0.22);
    point += (_target - point) * k(GlassParam.glowLag.value);
    final settled = down
        ? strength > 0.995 &&
              (sigma - end).abs() < 0.5 &&
              (point - _target).distance < 0.3
        : strength < 0.005;
    if (settled) {
      strength = down ? 1 : 0;
      if (!down) owner = route = null;
      _ticker!.stop(canceled: true);
      _last = null;
    }
    notifyListeners();
  }
}
