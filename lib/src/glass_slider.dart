import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'magnetic_morph.dart';

/// Стеклянный слайдер: стеклянная капсула-трека с глянцем и стеклянный
/// шарик-ползунок. Ползунок «прилипает» к пальцу/курсору/стилусу через
/// глобальный [MagneticPointer]: тянется за указатель и растёт при
/// наведении/перетаскивании. Один CustomPaint-проход; в покое глобальный
/// тикер остановлен — перерисовок нет вообще.
class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.activeColor,
    this.focusNode,
    this.magnetic = true,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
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
    final p = GlassScope.paletteOf(context);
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
              onHorizontalDragStart: (_) {
                if (!_dragging) setState(() => _dragging = true);
              },
              onHorizontalDragUpdate: (d) => _setFromLocalX(d.localPosition.dx),
              onHorizontalDragEnd: (_) {
                if (_dragging) setState(() => _dragging = false);
              },
              onHorizontalDragCancel: () {
                if (_dragging) setState(() => _dragging = false);
              },
              child: AnimatedBuilder(
                animation: widget.magnetic
                    ? MagneticPointer.instance.revision
                    : const AlwaysStoppedAnimation(0),
                builder: (context, _) {
                  // Магнитное притяжение ползунка к указателю: глобальная
                  // точка → локальная, гейт расстоянием до ползунка.
                  var magOffset = 0.0;
                  var magScale = 1.0;
                  var magAmount = 0.0;
                  if (widget.magnetic) {
                    final mp = MagneticPointer.instance;
                    final box = context.findRenderObject() as RenderBox?;
                    if (box != null && box.hasSize && mp.hasPoint) {
                      _size = box.size;
                      final local = box.globalToLocal(mp.point);
                      const inset = 17.0;
                      final thumbX =
                          inset + _displayFraction * (box.size.width - 2 * inset);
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
                      magAmount = (mp.amount * gate).clamp(0.0, 1.0);
                      magOffset = (dx * 0.30 * magAmount).clamp(-7.0, 7.0);
                      magScale = 1 + 0.20 * magAmount;
                    }
                  }
                  return CustomPaint(
                    size: Size.infinite,
                    painter: _GlassSliderPainter(
                      fraction: _displayFraction,
                      focused: _focused,
                      dragging: _dragging,
                      thumbOffset: magOffset,
                      thumbScale: magScale,
                      thumbGlow: magAmount,
                      inactiveFill: p.glassFill,
                      border: p.glassBorder,
                      // Прозрачному ползунку в светлой теме нужна видимая
                      // кайма: белая на белом не читается — берём акцент.
                      orbBorder: p.isDark
                          ? p.highlightBorder
                          : p.accent.withValues(alpha: 0.5),
                      shadow: p.shadow,
                      accent: p.accent,
                      activeColor: widget.activeColor,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassSliderPainter extends CustomPainter {
  const _GlassSliderPainter({
    required this.fraction,
    required this.focused,
    required this.dragging,
    required this.thumbOffset,
    required this.thumbScale,
    required this.thumbGlow,
    required this.inactiveFill,
    required this.border,
    required this.orbBorder,
    required this.shadow,
    required this.accent,
    required this.activeColor,
  });

  final double fraction;
  final bool focused;
  final bool dragging;
  final double thumbOffset;
  final double thumbScale;
  final double thumbGlow;
  final Color inactiveFill;
  final Color border;
  final Color orbBorder;
  final Color shadow;
  final Color accent;
  final Color? activeColor;

  static const _inset = 17.0;
  static const _thumbR = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 2 * _inset || h <= 0) return;
    final cy = h / 2;
    final trackW = w - 2 * _inset;
    final thumbX0 = _inset + fraction * trackW;
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(_inset, cy - 4, trackW, 8),
      const Radius.circular(4),
    );

    // Кольцо фокуса (клавиатура).
    if (focused) {
      final ring = RRect.fromRectAndRadius(
        Rect.fromLTWH(_inset - 6, cy - 10, trackW + 12, 20),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        ring,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = accent,
      );
    }

    // Неактивная часть трека — стекло.
    canvas.drawRRect(trackRect, Paint()..color = inactiveFill);

    // Активная часть: белая линия (или сплошной hue-цвет),
    // обрезанная по капсуле трека, без глянца.
    final activeW = math.max(0.0, thumbX0 - _inset);
    if (activeW > 0) {
      canvas.save();
      canvas.clipRRect(trackRect);
      // Активная линия — белая (не синяя); hue-цвет — только если задан явно.
      final colors = activeColor != null
          ? [activeColor!, activeColor!]
          : [
              Colors.white.withValues(alpha: 0.96),
              Colors.white.withValues(alpha: 0.78),
            ];
      canvas.drawRect(
        Rect.fromLTWH(_inset, cy - 4, activeW, 8),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(_inset, 0),
            Offset(_inset + trackW, 0),
            colors,
          ),
      );
      canvas.restore();
    }

    // Кайма трека.
    canvas.drawRRect(
      trackRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = border,
    );

    // Ползунок-шарик: тень, ПРОЗРАЧНОЕ стекло (фон светится сквозь),
    // кайма. Без блика.
    final center = Offset(thumbX0 + thumbOffset, cy);
    final r = _thumbR * thumbScale;
    canvas.drawCircle(
      center + const Offset(0, 2),
      r,
      Paint()
        ..color = shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          center + Offset(-r * 0.35, -r * 0.35),
          r * 1.45,
          // Прозрачный движок: равномерное слабое белое тонирование,
          // без блика; читается за счёт каймы и тени.
          [
            Colors.white.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.06),
          ],
          [0, 1],
        ),
    );
    if (thumbGlow > 0.01) {
      canvas.drawCircle(
        center,
        r,
        Paint()..color = accent.withValues(alpha: 0.16 * thumbGlow),
      );
    }
    if (dragging) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = accent.withValues(alpha: 0.8),
      );
    }
    canvas.drawCircle(
      center,
      r - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = orbBorder,
    );
    // Блика нет (убрано по требованию): только прозрачное тело, кайма, тень.
  }

  @override
  bool shouldRepaint(_GlassSliderPainter old) =>
      old.fraction != fraction ||
      old.focused != focused ||
      old.dragging != dragging ||
      old.thumbOffset != thumbOffset ||
      old.thumbScale != thumbScale ||
      old.thumbGlow != thumbGlow ||
      old.inactiveFill != inactiveFill ||
      old.border != border ||
      old.orbBorder != orbBorder ||
      old.shadow != shadow ||
      old.accent != accent ||
      old.activeColor != activeColor;
}
