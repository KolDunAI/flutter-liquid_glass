import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'glass_tuning.dart';
import 'liquid_surface.dart';

/// Блок горизонтального списка, который не обрезается краем контейнера.
///
/// Три шага, все привязаны к прокрутке. Блок упирается видимым краем в
/// стенку с зазором [inset] и дальше не едет. Потом сужается: скруглённый
/// конец остаётся целым, подпись уходит в прозрачность. Когда остался один
/// кружок со значком ([minWidth]), меняется форма: блок каплей перетекает в
/// стенку контейнера. До касания стенки с блоком ничего не происходит.
///
/// Капля — это сам материал блока: стекло ([LiquidSurface]) внутри
/// спрашивает у [RenderEdgeMelt] свою форму, поэтому линза, заливка и блики
/// деформируются вместе. Содержимое без стекла просто сжимается и гаснет.
///
/// Место блока в списке не меняется, поэтому прокрутка не дёргается.
/// Ребёнок должен уметь сужаться до [minWidth] (`GlassButton` с
/// `labelOverflow: fade`); для остальных — [squeeze] = false. Готовый ряд —
/// [GlassScrollRow].
class EdgeMelt extends StatelessWidget {
  const EdgeMelt({
    super.key,
    this.viewportExtent,
    this.minWidth,
    this.inset,
    this.squeeze = true,
    @Deprecated('Капля того же цвета, что стекло внутри') this.color,
    required this.child,
  });

  /// Ширина видимой области; по умолчанию — из прокрутки.
  final double? viewportExtent;

  /// Ширина, с которой блок начинает сливаться со стенкой; по умолчанию
  /// высота стекла, умноженная на [GlassParam.meltStart], то есть кружок.
  final double? minWidth;
  final Color? color;

  /// Зазор между видимым концом блока и стенкой контейнера, в который блок
  /// упирается; по умолчанию [GlassParam.meltGap].
  final double? inset;

  /// Сужать ребёнка до [minWidth]. false — не менять его ширину.
  final bool squeeze;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GlassTuning.instance,
    child: child,
    builder: (context, child) => _EdgeMeltBox(
      position: Scrollable.of(context).position,
      viewportExtent: viewportExtent,
      minWidth: minWidth,
      startAt: GlassParam.meltStart.value,
      gap: inset ?? GlassParam.meltGap.value,
      squeeze: squeeze,
      child: child,
    ),
  );
}

/// Ряд с горизонтальной прокруткой: у краёв блоки сливаются со стенкой
/// ([EdgeMelt]), колесо мыши прокручивает вбок.
class GlassScrollRow extends StatefulWidget {
  const GlassScrollRow({
    super.key,
    required this.children,
    this.controller,
    this.padding = const EdgeInsets.symmetric(horizontal: 8),
    this.inset,
    this.squeeze = false,
  });

  final List<Widget> children;
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;
  final double? inset;
  final bool squeeze;

  @override
  State<GlassScrollRow> createState() => _GlassScrollRowState();
}

class _GlassScrollRowState extends State<GlassScrollRow> {
  ScrollController? _own;
  ScrollController get _scroll =>
      widget.controller ?? (_own ??= ScrollController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      _scroll.jumpTo(
        (pos.pixels + e.scrollDelta.dy).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _onSignal,
    child: SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: Row(
        children: [
          for (final c in widget.children)
            EdgeMelt(
              key: c.key == null ? null : ValueKey(c.key),
              inset: widget.inset,
              squeeze: widget.squeeze,
              child: c,
            ),
        ],
      ),
    ),
  );
}

class _EdgeMeltBox extends SingleChildRenderObjectWidget {
  const _EdgeMeltBox({
    required this.position,
    required this.viewportExtent,
    required this.minWidth,
    required this.startAt,
    required this.gap,
    required this.squeeze,
    super.child,
  });

  final ScrollPosition position;
  final double? viewportExtent;
  final double? minWidth;
  final double startAt, gap;
  final bool squeeze;

  @override
  RenderEdgeMelt createRenderObject(BuildContext context) =>
      RenderEdgeMelt(position)
        ..viewportExtent = viewportExtent
        ..minWidth = minWidth
        ..squeeze = squeeze
        ..startAt = startAt
        ..gap = gap;

  @override
  void updateRenderObject(BuildContext context, RenderEdgeMelt renderObject) {
    renderObject
      ..position = position
      ..viewportExtent = viewportExtent
      ..minWidth = minWidth
      ..squeeze = squeeze
      ..startAt = startAt
      ..gap = gap
      ..checkAfterFrame();
  }
}

/// Тот, у кого стекло ([RenderLiquidSurface]) спрашивает форму у края.
abstract interface class MeltHost {
  void surfaceAttached(RenderLiquidSurface s);
  void surfaceDetached(RenderLiquidSurface s);

  /// null — стекло целое.
  GlassShape? dropFor(RenderLiquidSurface s);
}

/// Форма блока [r], который на [t] (0..1) ушёл в край [wall] контейнера
/// [box]. Конец блока, обращённый внутрь, едет к стенке и при этом
/// распрямляется: дуга становится шире и положе, пока не совпадёт с линией
/// стенки. Переход между ними скруглён. Всё в одних координатах. [room] —
/// сколько места вдоль стенки до середины промежутков с соседями.
GlassShape _dropShape({
  required Rect r,
  required double radius,
  required double wall,
  required Rect box,
  required double boxRadius,
  required double t,
  required bool start,
  required bool vertical,
  double room = double.infinity,
}) {
  final cross = vertical ? r.width : r.height;
  final along = vertical ? r.height : r.width;
  final boxCross = vertical ? box.width : box.height;
  final far = vertical
      ? (start ? r.bottom : r.top)
      : (start ? r.right : r.left);
  final tip = far + (wall - far) * t;
  final ease = t * t * (3 - 2 * t) * GlassParam.meltStraighten.value;
  final wide = math.max(
    cross,
    math.min(room, math.min(boxCross * 2, cross * (vertical ? 2 : 3.4))),
  );
  final c = cross + (wide - cross) * ease;
  final l = math.max(along, c);
  final rect = vertical
      ? Rect.fromLTWH(r.center.dx - c / 2, start ? tip - l : tip, c, l)
      : Rect.fromLTWH(start ? tip - l : tip, r.center.dy - c / 2, l, c);
  final own = math.min(radius, math.min(along, cross) / 2);
  final grow = (t / 0.35).clamp(0.0, 1.0);
  return (
    rect: rect,
    radius: own + (c / 2 - own) * ease.clamp(0.0, 1.0),
    side: start ? -1 : 1,
    wall: box,
    wallRadius: boxRadius,
    // не больше самого выступа: у стенки переход исчезает вместе с ним;
    // дуге шире контейнера переход не нужен, она сама доходит до углов
    blend:
        (1 - 0.9 * (c / boxCross - 1).clamp(0.0, 1.0)) *
        math.min(
          GlassParam.meltBlend.value * grow * grow * (3 - 2 * grow),
          math.min((wall - tip).abs() * 1.8, math.max(4, room - cross)),
        ),
    melt: t,
    vertical: vertical,
  );
}

/// Края вертикальной прокрутки, с которыми сливается стекло внутри: обернуть
/// сам список. Всё невысокое стекло (кнопки, поля, плитки, строки) у
/// верхнего и нижнего края упирается в него с зазором, распрямляется и
/// перетекает в него так же, как в [EdgeMelt]. Если у списка нет своего
/// стеклянного контейнера (док над холстом), сливаться не с чем: стекло
/// сжимается у края скруглённым. Раскладка не меняется.
class MeltEdges extends StatelessWidget {
  const MeltEdges({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => _MeltEdgesBox(
    child: Builder(
      builder: (context) {
        void moved(int depth, ScrollMetrics m) {
          if (depth != 0 || m.axis != Axis.vertical) return;
          context.findAncestorRenderObjectOfType<RenderMeltEdges>()?.check(
            before: m.extentBefore,
            after: m.extentAfter,
          );
        }

        return NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            moved(n.depth, n.metrics);
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) {
              moved(n.depth, n.metrics);
              return false;
            },
            child: child,
          ),
        );
      },
    ),
  );
}

class _MeltEdgesBox extends SingleChildRenderObjectWidget {
  const _MeltEdgesBox({super.child});

  @override
  RenderMeltEdges createRenderObject(BuildContext context) => RenderMeltEdges();
}

class RenderMeltEdges extends RenderProxyBox implements MeltHost {
  /// Выше этого — панель, а не элемент: её просто обрезает край.
  static const double maxHeight = 80;

  final _surfaces = <RenderLiquidSurface>{};
  final _melting = <RenderLiquidSurface>{};
  bool _scheduled = false;

  @override
  void surfaceAttached(RenderLiquidSurface s) => _surfaces.add(s);
  @override
  void surfaceDetached(RenderLiquidSurface s) {
    _surfaces.remove(s);
    _melting.remove(s);
  }

  /// Сколько прокручено и сколько осталось: то, что и без прокрутки стоит у
  /// самого края, с ним не сливается.
  double _before = 0, _after = 0;

  /// Список сдвинулся: перерисовать стекло у краёв. Ленивый список
  /// переставит блоки только при раскладке, поэтому ещё раз после кадра.
  void check({required double before, required double after}) {
    _before = before;
    _after = after;
    _mark();
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (attached) _mark(near: false);
    });
  }

  void _mark({bool near = true}) {
    for (final s in _surfaces) {
      if (!s.attached || !s.hasSize) continue;
      final was = _melting.contains(s);
      final place = _place(s);
      final on = place != null && (place.cut > 0 || (near && place.cut > -60));
      if (was || on) s.markNeedsPaint();
    }
  }

  ({RenderBox view, Rect r, bool start, double cut})? _place(
    RenderLiquidSurface s,
  ) {
    if (s.size.isEmpty || s.size.height > maxHeight) return null;
    RenderObject? n = s.parent;
    while (n != null && n != this && n is! RenderAbstractViewport) {
      n = n.parent;
    }
    if (n is! RenderAbstractViewport || n is! RenderBox) return null;
    final view = n as RenderBox;
    if (!view.hasSize) return null;
    final r = MatrixUtils.transformRect(
      s.getTransformTo(view),
      Offset.zero & s.size,
    );
    final gap = GlassParam.meltGap.value;
    final top = math.min(gap - r.top, _before);
    final bottom = math.min(r.bottom - (view.size.height - gap), _after);
    return top >= bottom
        ? (view: view, r: r, start: true, cut: top)
        : (view: view, r: r, start: false, cut: bottom);
  }

  @override
  GlassShape? dropFor(RenderLiquidSurface s) {
    final place = s.attached && s.hasSize ? _place(s) : null;
    if (place == null || place.cut <= 0 || place.r.height <= 0) {
      _melting.remove(s);
      return null;
    }
    _melting.add(s);
    final (:view, :r, :start, :cut) = place;
    final t = (cut / (r.height + GlassParam.meltGap.value)).clamp(0.0, 1.0);
    final back = Matrix4.tryInvert(s.getTransformTo(view));
    if (back == null) return null;
    final around = _glassAround(view);
    final (box, round) = around ?? (Offset.zero & view.size, 0.0);
    final scale = s.size.height / r.height;
    Rect local(Rect r) => MatrixUtils.transformRect(back, r);
    final wall = start ? box.top : box.bottom;
    final edge = local(Rect.fromLTRB(0, wall, 1, wall)).top;
    if (around == null) {
      // стенки здесь нет, сливаться не с чем: блок сжимается у края,
      // оставаясь скруглённым со всех сторон
      final whole = local(r.shift(Offset(0, start ? cut : -cut)));
      final h = whole.height * (1 - t);
      final w = whole.width * (1 - t * t);
      return (
        rect: Rect.fromLTWH(
          whole.center.dx - w / 2,
          start ? whole.top : whole.bottom - h,
          w,
          h,
        ),
        radius: math.min(s.radius, h / 2),
        side: start ? -1 : 1,
        wall: local(box.inflate(60)),
        wallRadius: 0,
        blend: 0,
        melt: t,
        vertical: true,
      );
    }
    return _dropShape(
      r: local(r.shift(Offset(0, start ? cut : -cut))),
      radius: s.radius,
      wall: edge,
      box: local(box),
      boxRadius: round * scale,
      t: t,
      start: start,
      vertical: true,
      room: _room(s, view, r) * scale,
    );
  }

  /// Ширина, до которой блок растекается, не заходя на соседей по ряду.
  double _room(RenderLiquidSurface s, RenderBox view, Rect r) {
    var half = double.infinity;
    for (final o in _surfaces) {
      if (o == s || !o.attached || !o.hasSize || o.size.isEmpty) continue;
      final at = MatrixUtils.transformRect(
        o.getTransformTo(view),
        Offset.zero & o.size,
      );
      if (at.bottom <= r.top || at.top >= r.bottom) continue;
      final space = at.left >= r.right
          ? at.left - r.right
          : (at.right <= r.left ? r.left - at.right : double.infinity);
      half = math.min(half, r.width / 2 + space / 2);
    }
    return half * 2;
  }

  /// Стекло, край которого совпадает с краями прокрутки; null — его нет.
  static (Rect, double)? _glassAround(RenderBox view) {
    final own = Offset.zero & view.size;
    for (
      RenderObject? up = view.parent;
      up is RenderBox && up.hasSize;
      up = up.parent
    ) {
      final at = MatrixUtils.transformPoint(
        view.getTransformTo(up),
        Offset.zero,
      );
      final r = Rect.fromLTWH(-at.dx, -at.dy, up.size.width, up.size.height);
      if ((r.top - own.top).abs() > 3 || (r.bottom - own.bottom).abs() > 6) {
        break;
      }
      final radius = switch (up) {
        RenderLiquidSurface(:final radius) => radius,
        RenderClipRRect(:final borderRadius) =>
          borderRadius.resolve(TextDirection.ltr).topLeft.x,
        _ => 0.0,
      };
      if (radius > 0) return (r, math.min(radius, r.shortestSide / 2));
    }
    return null;
  }
}

class RenderEdgeMelt extends RenderProxyBox implements MeltHost {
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

  double? viewportExtent;
  double? minWidth;
  double startAt = 1, gap = 3;
  bool squeeze = true;

  /// Стекло внутри рисует каплю само.
  final _surfaces = <RenderLiquidSurface>{};
  @override
  void surfaceAttached(RenderLiquidSurface s) => _surfaces.add(s);
  @override
  void surfaceDetached(RenderLiquidSurface s) => _surfaces.remove(s);

  /// Поля вокруг видимого стекла внутри блока (область нажатия шире самой
  /// кнопки) и его высота; меряются, пока блок целый.
  double _padLeft = 0, _padRight = 0, _faceHeight = 44;

  /// Где край блока, когда его видимый край упёрся в стенку.
  double get _insetLeft => gap - _padLeft;
  double get _insetRight => gap - _padRight;

  double get _minWidth =>
      minWidth ?? _faceHeight * startAt + _padLeft + _padRight;

  void _measure() {
    Rect? face;
    for (final s in _surfaces) {
      if (!s.attached || !s.hasSize || s.size.isEmpty) continue;
      final r = MatrixUtils.transformRect(
        s.getTransformTo(child),
        Offset.zero & s.size,
      );
      face = face?.expandToInclude(r) ?? r;
    }
    _padLeft = face?.left ?? 0;
    _padRight = face == null ? 0 : size.width - face.right;
    _faceHeight = face?.height ?? math.min(44, size.height);
  }

  double get _extent =>
      viewportExtent ??
      (_position.hasViewportDimension ? _position.viewportDimension : 0);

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
      if (data is! SliverMultiBoxAdaptorParentData &&
          up is RenderAbstractViewport) {
        // обычная прокрутка: всё содержимое разложено сразу
        return up.getOffsetToReveal(this, 0, rect: Offset.zero & size).offset;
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
    if (_cutLeft == 0 && _cutRight == 0) _measure();
    final left = math.max(0.0, _insetLeft - x);
    final right = math.max(0.0, x + size.width - (_extent - _insetRight));
    if (left != _cutLeft || right != _cutRight) {
      _cutLeft = left;
      _cutRight = right;
      for (final s in _surfaces) {
        s.markNeedsPaint();
      }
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
    if (squeeze && room < natural) {
      final w = math.max(room, math.min(_minWidth, natural));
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
    // несжимаемый блок начинает уходить в стенку сразу всей шириной
    final from = squeeze ? math.min(_minWidth, size.width) : size.width;
    return from <= 0 ? 1 : (1 - room / from).clamp(0.0, 1.0);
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
    final pull = (_atLeft ? -gap : gap) * t;
    return Matrix4.translationValues(ax + pull, h / 2, 0)
      ..multiply(Matrix4.diagonal3Values(1 - t, 1 - t, 1))
      ..multiply(Matrix4.translationValues(_childX - ax, -h / 2, 0));
  }

  /// Форма стекла [surface] в его координатах, пока блок сливается со
  /// стенкой: дальний конец приближается к ней, ближний уходит за неё, а
  /// между ними материал растекается. null — блок целый.
  @override
  GlassShape? dropFor(RenderLiquidSurface surface) {
    final t = _t;
    if (t <= 0 || child == null) return null;
    final m = surface.getTransformTo(child);
    final r = MatrixUtils.transformRect(
      m,
      Offset.zero & surface.size,
    ).shift(Offset(_childX, 0));
    final wall = _atLeft
        ? _cutLeft - _insetLeft
        : size.width - _cutRight + _insetRight;
    final back = Matrix4.tryInvert(m);
    if (back == null) return null;
    final (box, round) = _container(wall);
    Rect local(Rect r) =>
        MatrixUtils.transformRect(back, r.shift(Offset(-_childX, 0)));
    return _dropShape(
      r: local(r),
      radius: surface.radius,
      wall: local(Rect.fromLTRB(wall, 0, wall, 1)).left,
      box: local(box),
      boxRadius: round * surface.size.height / r.height,
      t: t,
      start: _atLeft,
      vertical: false,
    );
  }

  /// Контейнер списка в координатах блока: стекло или скруглённая обрезка
  /// той же ширины, что видимая область; иначе сама область.
  (Rect, double) _container(double wall) {
    RenderObject? n = parent;
    while (n != null && n is! RenderAbstractViewport) {
      n = n.parent;
    }
    final view = n;
    final left = _atLeft ? wall : wall - _extent;
    if (view is! RenderBox) {
      return (Rect.fromLTWH(left, 0, _extent, size.height), 0);
    }
    final dy = MatrixUtils.transformPoint(getTransformTo(view), Offset.zero).dy;
    for (
      RenderObject? up = view.parent;
      up is RenderBox && up.hasSize;
      up = up.parent
    ) {
      final at = MatrixUtils.transformPoint(
        view.getTransformTo(up),
        Offset.zero,
      );
      if (at.dx.abs() > 3 || (up.size.width - _extent).abs() > 6) break;
      final radius = switch (up) {
        RenderLiquidSurface(:final radius) => radius,
        RenderClipRRect(:final borderRadius) =>
          borderRadius.resolve(TextDirection.ltr).topLeft.x,
        _ => 0.0,
      };
      if (radius > 0) {
        final r = Rect.fromLTWH(
          left - at.dx,
          -dy - at.dy,
          up.size.width,
          up.size.height,
        );
        return (r, math.min(radius, r.shortestSide / 2));
      }
    }
    return (Rect.fromLTWH(left, -dy, _extent, view.size.height), 0);
  }

  /// Пока блок сливается, это место и размер видимой капли.
  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    // Почти слитый блок уже не нажимается; прокрутка к нему (фокус, экранный
    // диктор) должна вести на его настоящее место, а не к стенке.
    if (_t <= 0.5) transform.multiply(_childTransform);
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
    if (t == 0 || (_surfaces.isNotEmpty && t < 1)) {
      _opacity.layer = null;
      context.paintChild(child!, offset + Offset(_childX, 0));
      return;
    }
    if (t >= 1) {
      _opacity.layer = null;
      return;
    }
    final alpha = ((1 - t * GlassParam.meltFade.value).clamp(0.0, 1.0) * 255)
        .round();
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
}
