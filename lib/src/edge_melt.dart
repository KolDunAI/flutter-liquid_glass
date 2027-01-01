import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive_ink.dart';
import 'glass.dart' show GlassScope;

/// Блок горизонтального списка, который не обрезается краем контейнера.
///
/// Пока блок пересекает край, он раскладывается уже — ровно по видимой
/// части, поэтому его скруглённый конец остаётся целым, а подпись уходит в
/// прозрачность. От [minWidth] (кружок со значком) и до нуля блок каплей
/// перетекает в стенку контейнера. Всё привязано к прокрутке: блок всегда
/// занимает ровно оставшееся место, пустоты у края не бывает.
///
/// Работает внутри ленивого горизонтального списка (`ListView`). Место блока
/// в списке не меняется, поэтому прокрутка не дёргается. Ребёнок должен
/// уметь сужаться до [minWidth] (`GlassButton` с `labelOverflow: fade`).
class EdgeMelt extends StatelessWidget {
  const EdgeMelt({
    super.key,
    required this.viewportExtent,
    this.minWidth = 44,
    this.color,
    this.inset = 6,
    required this.child,
  });

  /// Ширина видимой области списка (из `LayoutBuilder`).
  final double viewportExtent;

  /// Ширина, с которой блок начинает сливаться со стенкой.
  final double minWidth;

  /// Цвет капли — заливка блока. null — обычное стекло кнопки, которое
  /// светлеет и темнеет вместе с ней ([AdaptiveInk]).
  final Color? color;

  /// Зазор между концом блока и стенкой контейнера.
  final double inset;
  final Widget child;

  @override
  Widget build(BuildContext context) => AdaptiveInk(
    fill: GlassScope.paletteOf(context).glassFill,
    builder: (context, p) => _EdgeMeltBox(
      position: Scrollable.of(context).position,
      viewportExtent: viewportExtent,
      minWidth: minWidth,
      inset: inset,
      color: color ?? p.glassFill,
      dark: p.isDark,
      child: child,
    ),
  );
}

class _EdgeMeltBox extends SingleChildRenderObjectWidget {
  const _EdgeMeltBox({
    required this.position,
    required this.viewportExtent,
    required this.minWidth,
    required this.inset,
    required this.color,
    required this.dark,
    super.child,
  });

  final ScrollPosition position;
  final double viewportExtent, minWidth, inset;
  final Color color;
  final bool dark;

  @override
  RenderEdgeMelt createRenderObject(BuildContext context) =>
      RenderEdgeMelt(position)
        ..viewportExtent = viewportExtent
        ..minWidth = minWidth
        ..inset = inset
        ..dark = dark
        ..color = color;

  @override
  void updateRenderObject(BuildContext context, RenderEdgeMelt renderObject) {
    renderObject
      ..position = position
      ..viewportExtent = viewportExtent
      ..minWidth = minWidth
      ..inset = inset
      ..dark = dark
      ..color = color
      ..checkAfterFrame();
  }
}

class RenderEdgeMelt extends RenderProxyBox {
  RenderEdgeMelt(this._position);

  ScrollPosition _position;
  set position(ScrollPosition v) {
    if (v == _position) return;
    if (attached) {
      _position.removeListener(_onScroll);
      v.addListener(_onScroll);
    }
    _position = v;
  }

  double viewportExtent = 0, minWidth = 44, inset = 6;
  bool dark = false;
  Color _color = const Color(0x00000000);
  set color(Color v) {
    if (v == _color) return;
    _color = v;
    markNeedsPaint();
  }

  /// Сколько срезано слева и справа — с этим разложен ребёнок.
  double _cutLeft = 0, _cutRight = 0;

  bool _scheduled = false;
  final _opacity = LayerHandle<OpacityLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(_onScroll);
    checkAfterFrame();
  }

  @override
  void detach() {
    _position.removeListener(_onScroll);
    super.detach();
  }

  @override
  void dispose() {
    _opacity.layer = null;
    super.dispose();
  }

  /// Сдвигает блок сразу, а после раскладки сверяет: при большом прыжке
  /// список мог пересчитать места блоков.
  void _onScroll() {
    _check();
    checkAfterFrame();
  }

  /// Места соседей известны только после раскладки списка.
  void checkAfterFrame() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (attached) _check();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Начало блока в координатах прокрутки; null — ещё не разложен.
  double? get _start {
    RenderObject? node = this;
    while (node != null) {
      final data = node.parentData;
      final up = node.parent;
      if (data is SliverMultiBoxAdaptorParentData && up is RenderSliver) {
        final at = data.layoutOffset;
        return at == null ? null : at + up.constraints.precedingScrollExtent;
      }
      node = up;
    }
    return null;
  }

  void _check() {
    if (!hasSize || !_position.hasPixels) return;
    final start = _start;
    if (start == null) return;
    final x = start - _position.pixels;
    final left = math.max(0.0, inset - x);
    final right = math.max(0.0, x + size.width - (viewportExtent - inset));
    if (left != _cutLeft || right != _cutRight) {
      _cutLeft = left;
      _cutRight = right;
      markNeedsLayout();
    }
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(child.size);
    final natural = child.size.width;
    final room = natural - _cutLeft - _cutRight;
    if (room < natural) {
      final w = math.max(room, math.min(minWidth, natural));
      child.layout(
        constraints.copyWith(minWidth: 0, maxWidth: w),
        parentUsesSize: true,
      );
    }
  }

  bool get _atLeft => _cutLeft > 0;

  /// Слияние: 0 — блок целый, 1 — весь ушёл в стенку.
  double get _t {
    final room = size.width - _cutLeft - _cutRight;
    return (1 - room / math.min(minWidth, size.width)).clamp(0.0, 1.0);
  }

  /// Левый край ребёнка: блок прижат к той стороне, за которую уходит.
  double get _childX {
    if (_cutLeft <= 0 && _cutRight <= 0) return 0;
    return _atLeft ? _cutLeft : size.width - _cutRight - child!.size.width;
  }

  Matrix4 get _childTransform {
    final t = _t;
    final w = child!.size.width, h = child!.size.height;
    final ax = _atLeft ? _childX : _childX + w;
    // к стенке: по мере слияния закрывается и зазор
    final pull = (_atLeft ? -inset : inset) * t;
    return Matrix4.translationValues(ax + pull, h / 2, 0)
      ..multiply(Matrix4.diagonal3Values(1 - t, 1 - t, 1))
      ..multiply(Matrix4.translationValues(_childX - ax, -h / 2, 0));
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    // Слитый блок не рисуется; прокрутка к нему (фокус, экранный диктор)
    // должна вести на его настоящее место, а не к стенке.
    if (_t < 1) transform.multiply(_childTransform);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_t > 0.5) return false;
    return result.addWithPaintOffset(
      offset: Offset(_childX, 0),
      position: position,
      hitTest: (r, p) => child!.hitTest(r, position: p),
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_t < 1) super.visitChildrenForSemantics(visitor);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final t = _t;
    if (t == 0) {
      _opacity.layer = null;
      context.paintChild(child!, offset + Offset(_childX, 0));
      return;
    }
    if (t >= 1) {
      _opacity.layer = null;
      return;
    }
    _paintDrop(context.canvas, offset, t);
    final alpha = ((1 - t * 1.5).clamp(0.0, 1.0) * 255).round();
    if (alpha == 0) {
      _opacity.layer = null;
      return;
    }
    _opacity.layer = context.pushOpacity(
      offset,
      alpha,
      (c, o) => c.pushTransform(
        needsCompositing,
        o,
        _childTransform,
        (c, o) => c.paintChild(child!, o),
      ),
      oldLayer: _opacity.layer,
    );
  }

  /// Капля: полукруглый конец блока, который вогнутыми плечами растекается
  /// по стенке и уходит в неё.
  void _paintDrop(Canvas canvas, Offset offset, double t) {
    final dir = _atLeft ? 1.0 : -1.0;
    final wall = _atLeft ? _cutLeft - inset : size.width - _cutRight + inset;
    final reach = (child!.size.width + inset) * (1 - t); // вылет от стенки
    final cy = size.height / 2;
    final spread = Curves.easeOut.transform(math.min(1, t * 2));
    final foot = 14 + 10 * spread; // половина основания у стенки
    final neck = 18 * (1 - 0.45 * t); // половина высоты тела
    final tip = math.min(reach, neck);
    Offset at(double dx, double dy) =>
        offset + Offset(wall + dir * dx, cy + dy);
    void cubic(Path p, Offset a, Offset b, Offset c) =>
        p.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
    final body = reach - tip;
    final path = Path()..moveTo(at(0, -foot).dx, at(0, -foot).dy);
    cubic(path, at(0, -neck), at(body * 0.4, -neck), at(body, -neck));
    cubic(
      path,
      at(body + tip * 0.55, -neck),
      at(reach, -neck * 0.55),
      at(reach, 0),
    );
    cubic(
      path,
      at(reach, neck * 0.55),
      at(body + tip * 0.55, neck),
      at(body, neck),
    );
    cubic(path, at(body * 0.4, neck), at(0, neck), at(0, foot));
    path.close();
    // проступает, пока гаснет сам блок, и растворяется в стенке
    final a = math.min(1.0, t * 4) * (1 - math.pow(t, 6));
    canvas.drawPath(
      path,
      Paint()..color = _color.withValues(alpha: _color.a * a),
    );
    // тот же глянец, что у GlassButton
    final gloss = dark ? 0.10 : 0.45;
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.42, 0.55, 1],
          colors: [
            Colors.white.withValues(alpha: gloss * a),
            Colors.white.withValues(alpha: gloss * 0.35 * a),
            Colors.transparent,
            Colors.black.withValues(alpha: (dark ? 0.28 : 0.10) * a),
          ],
        ).createShader(path.getBounds()),
    );
  }
}
