import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// Слияние объекта с краем прокручиваемого контейнера — «как вода»:
/// объект у границы вьюпорта сплющивается в скруглённый прямоугольник,
/// прижатый к краю (форма — его собственная видимая геометрия, никаких
/// дорисованных границ), а при превышении порога плавно растворяется
/// в край родительского контейнера (видимая часть сжимается к краю
/// и сходит на нет). По горизонтальной оси анимация отзеркалена:
/// видимая часть закреплена за внутренним краем объекта и отходит
/// от границы контейнера, а не растворяется в ней.
///
/// Использование: обернуть элементы скролл-контейнера (кнопки дока,
/// строки списка) — виджет сам находит ближайший [Scrollable].
class EdgeMergeClip extends StatefulWidget {
  const EdgeMergeClip({
    super.key,
    required this.child,
    this.axis = Axis.vertical,
    this.radius = 16,
    this.enabled = true,
    this.borderColor,
    this.overflow = defaultOverflow,
  });

  final Widget child;
  final Axis axis;

  /// Базовый радиус углов объекта (его собственный скруглённый контур).
  final double radius;
  final bool enabled;

  /// Цвет обводки по контуру слияния; по умолчанию — glassBorder палитры.
  final Color? borderColor;

  /// Запас клипа вокруг полностью видимого объекта: увеличенная
  /// притяжением кнопка выходит за свой лэйаут-прямоугольник поверх
  /// соседей/контейнера и не должна срезаться клипом. У краёв
  /// (сплющивание/растворение) запас не применяется.
  final double overflow;

  static const defaultOverflow = 14.0;

  @override
  State<EdgeMergeClip> createState() => _EdgeMergeClipState();
}

class _EdgeMergeClipState extends State<EdgeMergeClip> {
  RenderBox? _itemBox;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final scrollable = Scrollable.of(context);
    return AnimatedBuilder(
      animation: scrollable.position,
      child: widget.child,
      builder: (context, child) {
        final found = context.findRenderObject() as RenderBox?;
        if (found != null && found.hasSize) _itemBox = found;
        final itemBox = _itemBox;
        final vpBox = scrollable.context.findRenderObject() as RenderBox?;
        if (itemBox == null ||
            !itemBox.hasSize ||
            vpBox == null ||
            !vpBox.hasSize) {
          return child!;
        }
        final itemOrigin = itemBox.localToGlobal(Offset.zero);
        final itemRect = itemOrigin & itemBox.size;
        final vpOrigin = vpBox.localToGlobal(Offset.zero);
        final vpRect = vpOrigin & vpBox.size;
        final pos = scrollable.position;
        final eff = computeEdgeMerge(
          itemRect: itemRect,
          viewportRect: vpRect,
          axis: widget.axis,
          baseRadius: widget.radius,
          atStartExtent: pos.pixels <= pos.minScrollExtent + 0.5,
          atEndExtent: pos.pixels >= pos.maxScrollExtent - 0.5,
        );
        final fullyInside =
            eff.rect == itemRect &&
            itemRect.left >= vpRect.left &&
            itemRect.top >= vpRect.top &&
            itemRect.right <= vpRect.right &&
            itemRect.bottom <= vpRect.bottom;
        final baseLocal = eff.rect.shift(-itemOrigin);
        if (fullyInside) {
          // Полностью видимый объект: только расширенный клип под
          // морф-увеличение. Обводку не рисуем — у объекта своя,
          // совпадающая с его заливкой; лишняя рамка по расширенному
          // прямоугольнику давала несоразмерную кайму вокруг кнопки.
          return ClipPath(
            clipper: EdgeMergeClipper(
              rect: baseLocal.inflate(widget.overflow),
              radius: eff.radius + widget.overflow,
            ),
            child: child,
          );
        }
        // Обводка по контуру слияния: на срезанном крае собственная
        // обводка объекта клипится вместе с ним и пропадает — рисуем
        // её по видимой (сплющенной) форме тем же цветом стекла.
        final borderColor =
            widget.borderColor ?? GlassScope.paletteOf(context).glassBorder;
        return Stack(
          children: [
            ClipPath(
              clipper: EdgeMergeClipper(rect: baseLocal, radius: eff.radius),
              child: child,
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _EdgeBorderPainter(
                    rect: baseLocal,
                    radius: eff.radius,
                    color: borderColor,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

double _smooth(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// Видимая геометрия объекта у края вьюпорта после слияния, две фазы:
///
/// 1. **Приближение** (объект ещё целиком внутри, но в пределах 30px
///    от края): контур сплющивается к краю — видимая часть сжимается
///    со стороны середины до 55% исходной, радиус растёт к 24.
/// 2. **Преодоление порога** (объект начал выходить за край): плавное
///    растворение — видимая часть продолжает сжиматься к краю, пока
///    не сойдёт на нет при полном выходе.
///
/// Форма не дорисовывается: это та же геометрия объекта, обрезанная
/// скруглённым прямоугольником, прижатым к краю контейнера.
/// Координаты — глобальные, как вход.
({Rect rect, double radius}) computeEdgeMerge({
  required Rect itemRect,
  required Rect viewportRect,
  required Axis axis,
  required double baseRadius,
  bool atStartExtent = false,
  bool atEndExtent = false,
}) {
  final visible = itemRect.intersect(viewportRect);
  if (visible.isEmpty) return (rect: Rect.zero, radius: baseRadius);

  final isV = axis == Axis.vertical;
  final itemMain = isV ? itemRect.height : itemRect.width;
  final vpStart = isV ? viewportRect.top : viewportRect.left;
  final vpEnd = isV ? viewportRect.bottom : viewportRect.right;
  final itStart = isV ? itemRect.top : itemRect.left;
  final itEnd = isV ? itemRect.bottom : itemRect.right;

  final outStart = vpStart - itStart; // >0: объект выходит за начало
  final outEnd = itEnd - vpEnd; // >0: объект выходит за конец
  final gapStart = itStart - vpStart; // >0: запас внутри у начала
  final gapEnd = vpEnd - itEnd;

  ({Rect rect, double radius}) shape(
    bool atStart,
    double shrinkFrac,
    double radiusT, {
    double crossShrink = 0,
  }) {
    Rect rect;
    if (isV) {
      final shrink = visible.height * shrinkFrac;
      rect = atStart
          ? Rect.fromLTRB(
              visible.left,
              visible.top,
              visible.right,
              visible.bottom - shrink,
            )
          : Rect.fromLTRB(
              visible.left,
              visible.top + shrink,
              visible.right,
              visible.bottom,
            );
    } else {
      // По горизонтали анимация отзеркалена: якорь — внутренний край
      // объекта, а не контейнера: видимая часть отходит от границы
      // (при выходе) и возвращается к ней (при входе), а не
      // растворяется в стене контейнера.
      final shrink = visible.width * shrinkFrac;
      rect = atStart
          ? Rect.fromLTRB(
              visible.left + shrink,
              visible.top,
              visible.right,
              visible.bottom,
            )
          : Rect.fromLTRB(
              visible.left,
              visible.top,
              visible.right - shrink,
              visible.bottom,
            );
    }
    // После порога объект уменьшается и по поперечной оси (высота
    // кнопки в горизонтальном доке): сжимается к центру, пока не исчезнет.
    if (crossShrink > 0) {
      if (isV) {
        final dw = rect.width * crossShrink / 2;
        rect = Rect.fromLTRB(
          rect.left + dw,
          rect.top,
          rect.right - dw,
          rect.bottom,
        );
      } else {
        final dh = rect.height * crossShrink / 2;
        rect = Rect.fromLTRB(
          rect.left,
          rect.top + dh,
          rect.right,
          rect.bottom - dh,
        );
      }
    }
    if (rect.width <= 0.5 || rect.height <= 0.5) {
      return (rect: Rect.zero, radius: baseRadius);
    }
    final desired = baseRadius + (24 - baseRadius) * radiusT;
    final radius = math.min(desired, math.min(rect.width, rect.height) / 2);
    return (rect: rect, radius: radius);
  }

  const zone = 30.0;

  // Фаза 2: объект выходит за край — растворение в край; после порога
  // уменьшается и по поперечной оси (высота), сходя на нет у края.
  if (outStart > 0 && outStart >= outEnd) {
    final frac = (outStart / itemMain).clamp(0.0, 1.0);
    final tExit = _smooth((frac - 0.12) / 0.78);
    return shape(true, 0.45 + 0.47 * tExit, 1.0, crossShrink: 0.75 * tExit);
  }
  if (outEnd > 0) {
    final frac = (outEnd / itemMain).clamp(0.0, 1.0);
    final tExit = _smooth((frac - 0.12) / 0.78);
    return shape(false, 0.45 + 0.47 * tExit, 1.0, crossShrink: 0.75 * tExit);
  }

  // Фаза 1: объект целиком внутри, но близко к краю — сплющивание
  // в скруглённый прямоугольник, прижатый к краю, ещё до пересечения.
  // На границах прокрутки (atStartExtent/atEndExtent) фаза отключена:
  // крайний объект в покое уперся в край полностью видимым — сжимать
  // «боковые кнопки при прокрутке полосы до конца» не нужно.
  if (!atStartExtent &&
      gapStart >= 0 &&
      gapStart < zone &&
      gapStart <= gapEnd) {
    final s = _smooth(1 - gapStart / zone);
    return shape(true, 0.45 * s, s);
  }
  if (!atEndExtent && gapEnd >= 0 && gapEnd < zone) {
    final s = _smooth(1 - gapEnd / zone);
    return shape(false, 0.45 * s, s);
  }

  return (rect: visible, radius: baseRadius);
}

/// Клиппер слияния: видимый прямоугольник со скруглёнными углами
/// (радиус растёт при растворении в край). Границ не дорисовывает —
/// только форма самого объекта.
class EdgeMergeClipper extends CustomClipper<Path> {
  const EdgeMergeClipper({required this.rect, required this.radius});

  /// Видимая область в локальных координатах элемента.
  final Rect rect;
  final double radius;

  @override
  Path getClip(Size size) {
    // Без пересечения с size: при полностью видимом объекте rect
    // расширен на overflow под морф-увеличение — клипить по размеру
    // лэйаута нельзя, иначе увеличенная кнопка срежется.
    final r = rect;
    if (r.isEmpty || r.width <= 0 || r.height <= 0) return Path();
    final rad = math.min(radius, math.min(r.width, r.height) / 2);
    return Path()
      ..addRRect(RRect.fromRectAndRadius(r, Radius.circular(math.max(0, rad))));
  }

  @override
  bool shouldReclip(EdgeMergeClipper old) =>
      old.rect != rect || old.radius != radius;
}

/// Обводка по видимому контуру слияния: собственная обводка объекта
/// на срезанной стороне клипится вместе с ним, поэтому здесь контур
/// перерисовывается той же обводкой по сплющенной форме.
class _EdgeBorderPainter extends CustomPainter {
  const _EdgeBorderPainter({
    required this.rect,
    required this.radius,
    required this.color,
  });

  final Rect rect;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect;
    if (r.isEmpty || r.width <= 0 || r.height <= 0) return;
    final rad = math.min(radius, math.min(r.width, r.height) / 2);
    if (rad <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(rad)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_EdgeBorderPainter old) =>
      old.rect != rect || old.radius != radius || old.color != color;
}
