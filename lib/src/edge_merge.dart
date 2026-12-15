import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Слияние объекта с краем прокручиваемого контейнера — «как вода»:
/// объект у границы вьюпорта сплющивается в скруглённый прямоугольник,
/// прижатый к краю (форма — его собственная видимая геометрия, никаких
/// дорисованных границ), а при превышении порога плавно растворяется
/// в край родительского контейнера (видимая часть сжимается к краю
/// и сходит на нет). Работает для вертикальной и горизонтальной осей.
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
  });

  final Widget child;
  final Axis axis;

  /// Базовый радиус углов объекта (его собственный скруглённый контур).
  final double radius;
  final bool enabled;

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
        final eff = computeEdgeMerge(
          itemRect: itemRect,
          viewportRect: vpRect,
          axis: widget.axis,
          baseRadius: widget.radius,
        );
        return ClipPath(
          clipper: EdgeMergeClipper(
            rect: eff.rect.shift(-itemOrigin),
            radius: eff.radius,
          ),
          child: child,
        );
      },
    );
  }
}

/// Видимая геометрия объекта у края вьюпорта после слияния:
/// пересечение с вьюпортом, сплющенное к краю при выходе за порог 25%
/// и растворённое к 100% выхода. Координаты — глобальные, как вход.
({Rect rect, double radius}) computeEdgeMerge({
  required Rect itemRect,
  required Rect viewportRect,
  required Axis axis,
  required double baseRadius,
}) {
  final visible = itemRect.intersect(viewportRect);
  if (visible.isEmpty) return (rect: Rect.zero, radius: baseRadius);
  if (axis == Axis.vertical) {
    final topOut = viewportRect.top - itemRect.top;
    final bottomOut = itemRect.bottom - viewportRect.bottom;
    if (topOut > 0 && topOut >= bottomOut) {
      return _squash(
        visible,
        (topOut / itemRect.height).clamp(0.0, 1.0),
        baseRadius,
        axis: axis,
        atStart: true,
      );
    }
    if (bottomOut > 0) {
      return _squash(
        visible,
        (bottomOut / itemRect.height).clamp(0.0, 1.0),
        baseRadius,
        axis: axis,
        atStart: false,
      );
    }
  } else {
    final leftOut = viewportRect.left - itemRect.left;
    final rightOut = itemRect.right - viewportRect.right;
    if (leftOut > 0 && leftOut >= rightOut) {
      return _squash(
        visible,
        (leftOut / itemRect.width).clamp(0.0, 1.0),
        baseRadius,
        axis: axis,
        atStart: true,
      );
    }
    if (rightOut > 0) {
      return _squash(
        visible,
        (rightOut / itemRect.width).clamp(0.0, 1.0),
        baseRadius,
        axis: axis,
        atStart: false,
      );
    }
  }
  return (rect: visible, radius: baseRadius);
}

/// [frac] — доля объекта за краем вьюпорта. До 25% — исходная геометрия;
/// дальше видимая часть сжимается к краю (atStart — к началу оси) и
/// растворяется, радиус растёт до «пилюли» по мере слияния.
({Rect rect, double radius}) _squash(
  Rect visible,
  double frac,
  double baseRadius, {
  required Axis axis,
  required bool atStart,
}) {
  if (frac <= 0.25) return (rect: visible, radius: baseRadius);
  final tRaw = ((frac - 0.25) / 0.75).clamp(0.0, 1.0);
  final t = tRaw * tRaw * (3 - 2 * tRaw); // smoothstep
  final Rect rect;
  final double cross;
  if (axis == Axis.vertical) {
    final shrink = visible.height * 0.85 * t;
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
    cross = visible.width;
  } else {
    final shrink = visible.width * 0.85 * t;
    rect = atStart
        ? Rect.fromLTRB(
            visible.left,
            visible.top,
            visible.right - shrink,
            visible.bottom,
          )
        : Rect.fromLTRB(
            visible.left + shrink,
            visible.top,
            visible.right,
            visible.bottom,
          );
    cross = visible.height;
  }
  if (rect.width <= 0.5 || rect.height <= 0.5) {
    return (rect: Rect.zero, radius: baseRadius);
  }
  final desired = baseRadius + (24 - baseRadius) * t;
  final radius = math.min(desired, math.min(rect.width, rect.height) / 2);
  // Поперечный размер пилюли не ограничиваем cross/2 при малой высоте:
  // r уже зажат высотой/шириной rect выше.
  assert(radius >= 0 && cross > 0);
  return (rect: rect, radius: radius);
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
    final r = rect.intersect(Offset.zero & size);
    if (r.isEmpty || r.width <= 0 || r.height <= 0) return Path();
    final rad = math.min(radius, math.min(r.width, r.height) / 2);
    return Path()
      ..addRRect(RRect.fromRectAndRadius(r, Radius.circular(math.max(0, rad))));
  }

  @override
  bool shouldReclip(EdgeMergeClipper old) =>
      old.rect != rect || old.radius != radius;
}
