import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive_ink.dart';
import 'glass.dart';
import 'liquid_surface.dart';
import 'magnetic_morph.dart';
import 'palette.dart';

/// Стеклянный слайдер: дорожка и круг из жидкого стекла ([LiquidSurface]). Ползунок «прилипает» к пальцу/курсору/стилусу через
/// глобальный [MagneticPointer]: тянется за указатель и растёт при
/// наведении/перетаскивании. В покое глобальный
/// тикер остановлен — перерисовок нет вообще.
class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.divisions,
    this.activeColor,
    this.focusNode,
    this.magnetic = true,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  /// Начало и конец перетаскивания ползунка (тап по треку не считается).
  final VoidCallback? onChangeStart;
  final VoidCallback? onChangeEnd;
  final int? divisions;

  /// Одноцветная активная заливка вместо сине-фиолетового градиента
  /// (например, альфа-ползунок красится в текущий hue).
  final Color? activeColor;
  final FocusNode? focusNode;

  /// Магнитное притяжение ползунка к указателю. При false ползунок не
  /// тянется за курсором и не меняет размер при наведении.
  final bool magnetic;

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _StepIntent extends Intent {
  const _StepIntent(this.delta);
  final double delta;
}

class _GlassSliderState extends State<GlassSlider> {
  FocusNode? _ownFocus;
  bool _focused = false;
  bool _dragging = false;
  Size? _size;

  FocusNode get _focusNode => widget.focusNode ?? (_ownFocus ??= FocusNode());

  double get _range => widget.max - widget.min;
  double get _fraction =>
      _range <= 0 ? 0 : ((widget.value - widget.min) / _range).clamp(0.0, 1.0);

  double get _semanticsStep {
    final div = widget.divisions;
    return (div != null && div > 0) ? 1 / div : 0.01;
  }

  // Плавный ход: отображаемая позиция ползунка пружиной догоняет
  // целевую (тап по треку / значение извне), при драге — с лёгким
  // отставанием за пальцем. Тикер живёт только пока идёт доводка.
  late double _displayFraction;
  double _displayVel = 0;
  Ticker? _ticker;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) _ownFocus = FocusNode();
    _displayFraction = _fraction;
  }

  @override
  void didUpdateWidget(GlassSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((_fraction - _displayFraction).abs() > 0.0005) _startTicker();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _startTicker() {
    _ticker ??= Ticker(_onTick);
    if (!_ticker!.isActive) {
      _lastTick = null;
      _ticker!.start();
    }
  }

  void _onTick(Duration elapsed) {
    final last = _lastTick;
    _lastTick = elapsed;
    var dt = last == null ? 0.016 : (elapsed - last).inMicroseconds / 1e6;
    if (dt <= 0) dt = 0.016;
    dt = dt.clamp(0.001, 0.05);
    final target = _fraction;
    for (var i = 0; i < 2; i++) {
      final h = dt / 2;
      // k=280, ζ≈0.9: почти без перелёта, доводка ~200мс.
      final a = (target - _displayFraction) * 280 - _displayVel * 30.1;
      _displayVel += a * h;
      _displayFraction = (_displayFraction + _displayVel * h).clamp(0.0, 1.0);
    }
    if ((target - _displayFraction).abs() < 0.0006 &&
        _displayVel.abs() < 0.003) {
      _displayFraction = target;
      _displayVel = 0;
      setState(() {});
      _ticker?.stop(canceled: true);
      _lastTick = null;
      return;
    }
    setState(() {});
  }

  void _drag(bool on) {
    if (_dragging == on) return;
    setState(() => _dragging = on);
    (on ? widget.onChangeStart : widget.onChangeEnd)?.call();
  }

  double? get _width {
    final box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      _size = box.size;
      return box.size.width;
    }
    return _size?.width;
  }

  void _setFraction(double f) {
    final range = _range;
    if (range <= 0) return;
    var frac = f.clamp(0.0, 1.0);
    final div = widget.divisions;
    if (div != null && div > 0) {
      frac = (frac * div).round() / div;
    }
    final v = widget.min + frac * range;
    if (v != widget.value) widget.onChanged(v);
  }

  void _setFromLocalX(double x) {
    final w = _width;
    if (w == null || w <= 0) return;
    const inset = 17.0;
    final usable = w - 2 * inset;
    _setFraction(usable <= 0 ? 0 : (x - inset) / usable);
  }

  void _step(double delta) {
    final range = _range;
    if (range <= 0) return;
    final step = range / (widget.divisions ?? 100);
    _setFraction(_fraction + delta * step / range);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: Semantics(
        slider: true,
        value: '${(_fraction * 100).round()}%',
        increasedValue:
            '${((_fraction + _semanticsStep).clamp(0.0, 1.0) * 100).round()}%',
        decreasedValue:
            '${((_fraction - _semanticsStep).clamp(0.0, 1.0) * 100).round()}%',
        onIncrease: () => _step(1),
        onDecrease: () => _step(-1),
        child: FocusableActionDetector(
          focusNode: _focusNode,
          onShowFocusHighlight: (v) {
            if (v != _focused) setState(() => _focused = v);
          },
          shortcuts: {
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                const _StepIntent(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp):
                const _StepIntent(1),
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                const _StepIntent(-1),
            const SingleActivator(LogicalKeyboardKey.arrowDown):
                const _StepIntent(-1),
            const SingleActivator(LogicalKeyboardKey.pageUp): const _StepIntent(
              10,
            ),
            const SingleActivator(LogicalKeyboardKey.pageDown):
                const _StepIntent(-10),
          },
          actions: {
            _StepIntent: CallbackAction<_StepIntent>(
              onInvoke: (intent) {
                _step(intent.delta);
                return null;
              },
            ),
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeLeftRight,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _setFromLocalX(d.localPosition.dx),
              onHorizontalDragStart: (_) => _drag(true),
              onHorizontalDragUpdate: (d) => _setFromLocalX(d.localPosition.dx),
              onHorizontalDragEnd: (_) => _drag(false),
              onHorizontalDragCancel: () => _drag(false),
              child: AnimatedBuilder(
                animation: widget.magnetic
                    ? MagneticPointer.instance.revision
                    : const AlwaysStoppedAnimation(0),
                builder: (context, _) {
                  // Магнитное притяжение ползунка к указателю: глобальная
                  // точка → локальная, гейт расстоянием до ползунка.
                  var magOffset = 0.0;
                  var magScale = 1.0;
                  if (widget.magnetic) {
                    final mp = MagneticPointer.instance;
                    final box = context.findRenderObject() as RenderBox?;
                    if (box != null && box.hasSize && mp.hasPoint) {
                      _size = box.size;
                      final local = box.globalToLocal(mp.point);
                      const inset = 17.0;
                      final thumbX =
                          inset +
                          _displayFraction * (box.size.width - 2 * inset);
                      final dx = local.dx - thumbX;
                      final dy = local.dy - box.size.height / 2;
                      final dist2 = dx * dx + dy * dy;
                      // Притяжение ползунка — строго локальное: нормальное
                      // распределение (σ = R/2.5) с жёсткой обрезкой на
                      // радиусе R=64px от центра ползунка. Дальние слайдеры
                      // не реагируют вообще.
                      const magRadius = 64.0;
                      const magSigma = magRadius / 2.5;
                      final gate = dist2 > magRadius * magRadius
                          ? 0.0
                          : math.exp(-dist2 / (2 * magSigma * magSigma));
                      final magAmount = (mp.amount * gate).clamp(0.0, 1.0);
                      magOffset = (dx * 0.30 * magAmount).clamp(-7.0, 7.0);
                      magScale = 1 + 0.20 * magAmount;
                    }
                  }
                  return _look(magOffset, magScale);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _inset = 17.0;
  static const _thumbR = 14.0;
  static const _trackH = 8.0;

  /// Дорожка и круг — стекло. Кругу нужен свой снимок фона: он преломляет и
  /// то, что под слайдером, и саму дорожку. Светлота — по месту: слайдер
  /// бывает и прямо над фото, без панели.
  Widget _look(double shift, double grow) {
    final light = GlassScope.lightOf(context);
    return LensGroup(
      onlyIfNone: true,
      child: AdaptiveInk(
        builder: (context, p) => LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            if (!w.isFinite || w <= 2 * _inset) return const SizedBox.expand();
            const h = 36.0;
            final trackW = w - 2 * _inset;
            final x = _inset + _displayFraction * trackW + shift;
            final ink = widget.activeColor ?? p.text;
            final active = ink.withValues(alpha: ink.a * 0.62);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (_focused)
                  Positioned(
                    left: _inset - 6,
                    top: h / 2 - 10,
                    width: trackW + 12,
                    height: 20,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.accent, width: 2),
                      ),
                    ),
                  ),
                Positioned(
                  left: _inset,
                  top: (h - _trackH) / 2,
                  width: trackW,
                  height: _trackH,
                  child: LiquidSurface(
                    radius: _trackH / 2,
                    color: p.glassFill,
                    dark: p.isDark,
                    plain: light,
                    shadow: p.shadow,
                    shadowBlur: 5,
                    shadowOffset: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(_trackH / 2),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: _displayFraction,
                          heightFactor: 1,
                          child: ColoredBox(color: active),
                        ),
                      ),
                    ),
                  ),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(end: _thumbR * (_dragging ? 1.2 : 1)),
                  duration: Motion.of(context, Motion.standard),
                  curve: Curves.easeOutBack,
                  child: const SizedBox.expand(),
                  builder: (context, v, child) {
                    final r = v * grow;
                    return Positioned(
                      left: x - r,
                      top: h / 2 - r,
                      width: 2 * r,
                      height: 2 * r,
                      child: LiquidSurface(
                        radius: r,
                        color: p.glassFill,
                        dark: p.isDark,
                        plain: light,
                        blur: 0,
                        rim: p.text.withValues(alpha: p.isDark ? 0.3 : 0.22),
                        glint: 1.5,
                        shadow: p.shadow,
                        shadowBlur: 6,
                        halo: p.accent.withValues(alpha: _dragging ? 1 : 0),
                        haloBlur: 10,
                        underlay: (
                          rect: Rect.fromLTWH(
                            _inset - x + r,
                            r - _trackH / 2,
                            trackW,
                            _trackH,
                          ),
                          radius: _trackH / 2,
                          split: r - shift,
                          left: active,
                          right: GlassMaterial.button.fill(
                            p.glassFill,
                            dark: p.isDark,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
