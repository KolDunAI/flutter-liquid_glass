import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, mapEquals;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'edge_melt.dart' show MeltEdges;
import 'liquid_surface.dart' show LensGroup, LensPart;
import 'magnetic_dock.dart' show HitOnly;
import 'slide_select.dart';

/// Which screen edge a [StretchDock] hugs. Items stretch away from it.
enum DockSide { left, right }

/// One entry of a [StretchDock]: [builder] gets the stretch amount
/// `t` (0 = collapsed square icon, 1 = fully stretched with label).
class StretchDockItem {
  const StretchDockItem({
    required this.id,
    required this.builder,
    this.open = false,
    this.inset = 0,
    this.stretch = true,
    this.enabled = true,
  });

  /// Недоступная кнопка в доке не показывается.
  final bool enabled;

  /// Stretches toward the pointer. Plain action buttons (undo, cancel…)
  /// keep their size.
  final bool stretch;

  /// Stable id (used to keep the item's animation and measurements).
  final String id;

  final Widget Function(BuildContext context, double t) builder;

  /// Forced fully stretched (active tool, opened layer).
  final bool open;

  /// Extra distance from the dock edge (nested layers are indented).
  final double inset;
}

/// Vertical dock that hugs a screen edge, BlueSketchy style: the items are
/// square icons; the closer the pointer (mouse, pen, finger) comes, the
/// wider the nearest items stretch away from the edge (macOS dock
/// magnification); the nearest one "snaps" fully open so it can be
/// clicked, and at full width it shows its label.
///
/// * [header] / [footer] are pinned outside the scrolling part.
/// * [groups] scroll when they do not fit; groups are separated by a gap.
/// * [overhang] is a panel that slides out *below* the item [overhangOf],
///   between that item's far edge and the column of collapsed icons, so it
///   never covers the other icons.
/// * Empty dock space lets touches through to whatever lies below
///   (the canvas), only the items themselves are hit.
class StretchDock extends StatefulWidget {
  const StretchDock({
    super.key,
    required this.groups,
    this.header = const [],
    this.footer = const [],
    this.pointer,
    this.side = DockSide.right,
    this.base = 48,
    this.grow = 150,
    this.spacing = 2,
    this.groupSpacing = 10,
    this.overhang,
    this.overhangOf,
    this.overhangWidth,
    this.endPadding = 14,
  });

  final List<List<StretchDockItem>> groups;
  final List<StretchDockItem> header;
  final List<StretchDockItem> footer;

  /// Pointer position (global) driving the magnification; null = away.
  final ValueListenable<Offset?>? pointer;
  final DockSide side;

  /// Collapsed item width (the icon column).
  final double base;

  /// Extra width at full stretch.
  final double grow;
  final double spacing;
  final double groupSpacing;

  final Widget? overhang;
  final String? overhangOf;

  /// Width of the [overhang]; defaults to `grow - 6`.
  final double? overhangWidth;

  /// Space below the last item at the end of the scroll.
  final double endPadding;

  @override
  State<StretchDock> createState() => _StretchDockState();
}

class _StretchDockState extends State<StretchDock> {
  final _keys = <String, GlobalKey>{};
  final _overhangKey = GlobalKey();
  Map<String, double> _t = const {};
  bool _room = true;

  @override
  void initState() {
    super.initState();
    widget.pointer?.addListener(_moved);
  }

  @override
  void didUpdateWidget(StretchDock old) {
    super.didUpdateWidget(old);
    if (old.pointer != widget.pointer) {
      old.pointer?.removeListener(_moved);
      widget.pointer?.addListener(_moved);
    }
    if (old.overhangOf != widget.overhangOf) _recheck();
  }

  /// The panel has come or changed its size under a pointer that rests.
  void _recheck() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _moved());

  @override
  void dispose() {
    widget.pointer?.removeListener(_moved);
    super.dispose();
  }

  void _moved() {
    if (!mounted) return;
    final next = _stretch();
    if (!mapEquals(next, _t)) setState(() => _t = next);
  }

  Rect? _rectOf(GlobalKey k) {
    final box = k.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Horizontal closeness (0…1) and vertical distance to the item centre.
  ({double fx, double dy})? _near(Rect r, Offset at) {
    final right = widget.side == DockSide.right;
    final anchor = right
        ? Offset(r.right - widget.base / 2, r.center.dy)
        : Offset(r.left + widget.base / 2, r.center.dy);
    final dy = (at.dy - anchor.dy).abs();
    // positive = pointer on the side the items stretch towards
    final dx = right ? anchor.dx - at.dx : at.dx - anchor.dx;
    if (dx > 220 || dx < -60) return null;
    final fx = dx <= 0 ? 1.0 : (1 - dx / 220).clamp(0.0, 1.0);
    return (fx: fx, dy: dy);
  }

  static const _snapAt = 0.35;
  static const _sigma = 34.0;

  Map<String, double> _stretch() {
    final at = widget.pointer?.value;
    if (at == null) return const {};
    final over = widget.overhang == null ? null : _rectOf(_overhangKey);
    // pointer on the slid-out panel: nothing stretches under it
    if (over != null && over.inflate(4).contains(at)) return const {};
    final near = <String, ({double fx, double dy})>{};
    final still = {
      for (final g in widget.groups)
        for (final it in g)
          if (!it.stretch) it.id,
      for (final it in [...widget.header, ...widget.footer])
        if (!it.stretch) it.id,
    };
    for (final e in _keys.entries) {
      if (still.contains(e.key)) continue;
      final r = _rectOf(e.value);
      if (r == null) continue;
      // items next to the panel stay collapsed (they would grow under it)
      if (over != null &&
          e.key != widget.overhangOf &&
          r.bottom > over.top &&
          r.top < over.bottom) {
        continue;
      }
      // a fully open item stays open while the pointer is anywhere on it
      // (its far end can be out of reach of the magnification)
      final n = _t[e.key] == 1 && r.contains(at)
          ? (fx: 1.0, dy: (at.dy - r.center.dy).abs())
          : _near(r, at);
      if (n != null) near[e.key] = n;
    }
    if (near.isEmpty) return const {};
    final nearest = near.entries.reduce(
      (a, b) => a.value.dy <= b.value.dy ? a : b,
    );
    final snapped =
        nearest.value.fx >= _snapAt && nearest.value.dy <= widget.base * 0.7;
    final out = <String, double>{};
    for (final e in near.entries) {
      final v = snapped && e.key == nearest.key
          ? 1.0
          : math.exp(-(e.value.dy * e.value.dy) / (2 * _sigma * _sigma)) *
                (snapped ? 0.6 : e.value.fx);
      // round so tiny pointer moves do not rebuild the dock
      out[e.key] = (v * 50).round() / 50;
    }
    return out;
  }

  Widget _item(StretchDockItem it) {
    final k = _keys.putIfAbsent(it.id, GlobalKey.new);
    final t = math.max(
      it.stretch ? _t[it.id] ?? 0.0 : 0.0,
      it.open && _room ? 1.0 : 0.0,
    );
    return TweenAnimationBuilder<double>(
      key: k,
      tween: Tween(end: t),
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      builder: (context, v, _) => it.builder(context, v),
    );
  }

  bool _onItem(Offset global) {
    for (final k in [..._keys.values, _overhangKey]) {
      final r = _rectOf(k);
      if (r != null && r.inflate(1).contains(global)) return true;
    }
    return false;
  }

  Widget _group(List<StretchDockItem> items, List<double> gaps) =>
      LensPart(child: _flow(items, gaps));

  Widget _flow(List<StretchDockItem> items, List<double> gaps) {
    final overIdx = widget.overhang == null
        ? -1
        : items.indexWhere((i) => i.id == widget.overhangOf);
    return _DockFlow(
      side: widget.side,
      gaps: gaps,
      insets: [for (final i in items) i.inset],
      base: widget.base,
      overhangAfter: overIdx < 0 ? null : overIdx,
      overhangWidth: widget.overhangWidth ?? widget.grow - 6,
      // nothing below the open item: the panel may cover the icon column
      overhangFull: overIdx >= 0 && overIdx == items.length - 1,
      children: [
        for (final i in items) _item(i),
        if (overIdx >= 0)
          KeyedSubtree(
            key: _overhangKey,
            child: NotificationListener<SizeChangedLayoutNotification>(
              onNotification: (_) {
                _recheck();
                return false;
              },
              // она ложится поверх соседних строк: свой снимок
              child: LensGroup(
                child: SizeChangedLayoutNotifier(child: widget.overhang!),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    List<StretchDockItem> usable(List<StretchDockItem> items) => [
      for (final it in items)
        if (it.enabled) it,
    ];
    final groups = widget.groups.map(usable).where((g) => g.isNotEmpty);
    final header = usable(widget.header), footer = usable(widget.footer);
    final ids = {
      for (final g in groups)
        for (final it in g) it.id,
      for (final it in header) it.id,
      for (final it in footer) it.id,
    };
    _keys.removeWhere((id, _) => !ids.contains(id));

    final body = <StretchDockItem>[];
    final gaps = <double>[];
    for (final g in groups) {
      for (final (ii, it) in g.indexed) {
        body.add(it);
        gaps.add(
          body.length == 1
              ? 0
              : (ii == 0 ? widget.groupSpacing : widget.spacing),
        );
      }
    }
    List<double> plainGaps(int n) => [
      for (var i = 0; i < n; i++) i == 0 ? 0 : widget.spacing,
    ];
    final right = widget.side == DockSide.right;
    // room for the scale-up, glow and shadows of the items: the scrolling
    // part clips at its edges, so the padding keeps them inside
    const pad = 18.0;
    return LayoutBuilder(
      builder: (context, box) {
        _room = box.maxWidth >= widget.base + widget.grow;
        final column = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (header.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: pad),
                child: _group(header, plainGaps(header.length)),
              ),
            ],
            if (body.isNotEmpty)
              Flexible(
                child: MeltEdges(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    clipBehavior: Clip.hardEdge,
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      14,
                      pad,
                      widget.endPadding,
                    ),
                    child: _group(body, gaps),
                  ),
                ),
              ),
            if (footer.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: pad),
                child: _group(footer, plainGaps(footer.length)),
              ),
            ],
          ],
        );
        // empty dock space passes touches to the canvas
        return HitOnly(
          test: _onItem,
          // нажать на одну кнопку и отвести к другой
          child: SlideSelect(axis: Axis.vertical, child: column),
        );
      },
    );
  }
}

class _DockFlow extends MultiChildRenderObjectWidget {
  const _DockFlow({
    required this.side,
    required this.gaps,
    required this.insets,
    required this.base,
    required this.overhangAfter,
    required this.overhangWidth,
    required this.overhangFull,
    required super.children,
  });

  final bool overhangFull;

  final DockSide side;
  final List<double> gaps;
  final List<double> insets;
  final double base;
  final int? overhangAfter;
  final double overhangWidth;

  @override
  _RenderDockFlow createRenderObject(BuildContext context) => _RenderDockFlow()
    ..side = side
    ..gaps = gaps
    ..insets = insets
    ..base = base
    ..overhangAfter = overhangAfter
    ..overhangWidth = overhangWidth
    ..overhangFull = overhangFull;

  @override
  void updateRenderObject(BuildContext context, _RenderDockFlow r) {
    r
      ..side = side
      ..gaps = gaps
      ..insets = insets
      ..base = base
      ..overhangAfter = overhangAfter
      ..overhangWidth = overhangWidth
      ..overhangFull = overhangFull
      ..markNeedsLayout();
  }
}

class _DockFlowParentData extends ContainerBoxParentData<RenderBox> {}

/// Lays the items out top to bottom, aligned to the dock edge; the
/// optional last child (overhang) hangs below item [overhangAfter], next
/// to the collapsed icon column.
class _RenderDockFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DockFlowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DockFlowParentData> {
  DockSide side = DockSide.right;
  List<double> gaps = const [];
  List<double> insets = const [];
  double base = 48;
  int? overhangAfter;
  double overhangWidth = 140;
  bool overhangFull = false;

  static const _gapX = 6.0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _DockFlowParentData) {
      child.parentData = _DockFlowParentData();
    }
  }

  @override
  void performLayout() {
    final maxW = constraints.maxWidth;
    final items = <RenderBox>[];
    RenderBox? over;
    var child = firstChild;
    var i = 0;
    final itemCount = insets.length;
    while (child != null) {
      if (i < itemCount) {
        items.add(child);
      } else {
        over = child;
      }
      child = childAfter(child);
      i++;
    }
    var width = base;
    for (final (k, c) in items.indexed) {
      final inset = insets[k];
      c.layout(
        BoxConstraints(maxWidth: math.max(0, maxW - inset)),
        parentUsesSize: true,
      );
      width = math.max(width, c.size.width + inset);
    }
    final ow = overhangFull ? overhangWidth + base + _gapX : overhangWidth;
    final overIdx = overhangAfter;
    if (over != null && overIdx != null) {
      over.layout(BoxConstraints.tightFor(width: ow), parentUsesSize: true);
      width = math.max(width, overhangFull ? ow : base + _gapX + ow);
    }
    width = math.min(width, maxW.isFinite ? maxW : width);
    var y = 0.0;
    var bottom = 0.0;
    for (final (k, c) in items.indexed) {
      y += k < gaps.length ? gaps[k] : 0;
      final inset = insets[k];
      final x = side == DockSide.right ? width - inset - c.size.width : inset;
      (c.parentData! as _DockFlowParentData).offset = Offset(x, y);
      y += c.size.height;
      bottom = math.max(bottom, y);
      if (over != null && overIdx == k) {
        final ox = overhangFull
            ? (side == DockSide.right ? width - ow : 0.0)
            : side == DockSide.right
            ? width - base - _gapX - ow
            : base + _gapX;
        (over.parentData! as _DockFlowParentData).offset = Offset(ox, y + 2);
        bottom = math.max(bottom, y + 2 + over.size.height);
      }
    }
    size = constraints.constrain(Size(width, bottom));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
