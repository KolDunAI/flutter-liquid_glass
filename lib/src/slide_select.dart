import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Выбор одним движением: нажать на одну кнопку, не отпуская отвести
/// указатель к другой — она подсветится — и отпустить: она сработает.
/// Отпустить мимо кнопок — не сработает ничего.
///
/// Мышь ведёт сразу. Палец — после короткой задержки: движение без неё
/// прокручивает список, если он прокручивается; поперёк списка ([axis])
/// палец тоже ведёт сразу. Участвуют [SlideTarget] внутри [child]:
/// `GlassButton` и `GlassTile` с действием — уже они. [StretchDock]
/// обёрнут сам.
class SlideSelect extends StatefulWidget {
  const SlideSelect({super.key, required this.child, this.axis});

  final Widget child;

  /// Направление прокрутки внутри; null — прокрутки нет.
  final Axis? axis;

  @override
  State<SlideSelect> createState() => _SlideSelectState();
}

class _SlideSelectState extends State<SlideSelect> {
  final _selection = SlideSelection();
  SlideTargetState? _origin;

  late final _slide = SlideGestureRecognizer(debugOwner: this)
    ..onSlide = ((_, at) => _selection.update(at, skip: _skip))
    ..onEnd = ((at, slid, _) {
      if (slid) _selection.release(at, skip: _skip);
    })
    ..onCancel = _selection.cancel;

  /// Долгое нажатие на исходную кнопку уже сделало своё дело.
  SlideTargetState? get _skip => _slide.lost ? _origin : null;

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _slide.freeAxis = switch (widget.axis) {
      Axis.vertical => Axis.horizontal,
      Axis.horizontal => Axis.vertical,
      null => null,
    };
    return _SlideScope(
      selection: _selection,
      child: Listener(
        onPointerDown: (e) {
          final origin = _selection.targetAt(e.position, e.viewId);
          if (origin == null) return;
          _origin = origin;
          _slide.addPointer(e);
        },
        child: widget.child,
      ),
    );
  }
}

class _SlideScope extends InheritedWidget {
  const _SlideScope({required this.selection, required super.child});

  final SlideSelection selection;

  @override
  bool updateShouldNotify(_SlideScope old) => old.selection != selection;
}

/// Кнопки одного [SlideSelect] и та из них, что сейчас под указателем.
/// Жест, который ведёт само приложение, пользуется им напрямую:
/// [update] на каждом движении, [release] или [cancel] в конце.
class SlideSelection {
  final _targets = <SlideTargetState>{};
  SlideTargetState? _over;

  static SlideSelection? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SlideScope>()?.selection;

  /// Кнопка, которую видно и можно нажать в точке [global].
  SlideTargetState? targetAt(Offset global, int viewId) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, global, viewId);
    for (final entry in hit.path) {
      for (final t in _targets) {
        if (t.mounted &&
            identical(t.context.findRenderObject(), entry.target)) {
          return t;
        }
      }
    }
    return null;
  }

  /// Подсветить кнопку в точке [global]; true — она там есть.
  bool update(Offset global, {SlideTargetState? skip}) {
    if (_targets.isEmpty) return false;
    var t = targetAt(global, View.of(_targets.first.context).viewId);
    if (identical(t, skip)) t = null;
    if (!identical(t, _over)) {
      _over?._set(false);
      _over = t?.._set(true);
      if (t != null) HapticFeedback.selectionClick();
    }
    return t != null;
  }

  /// Отпустили: кнопка в точке [global] срабатывает.
  bool release(Offset global, {SlideTargetState? skip}) {
    update(global, skip: skip);
    final t = _over;
    cancel();
    t?.widget.onActivate();
    return t != null;
  }

  void cancel() {
    _over?._set(false);
    _over = null;
  }
}

/// Кнопка для [SlideSelect]: [builder] получает true, пока на неё отвели
/// нажатый указатель.
class SlideTarget extends StatefulWidget {
  const SlideTarget({
    super.key,
    required this.onActivate,
    required this.builder,
  });

  final VoidCallback onActivate;
  final Widget Function(BuildContext context, bool over) builder;

  @override
  State<SlideTarget> createState() => SlideTargetState();
}

class SlideTargetState extends State<SlideTarget> {
  SlideSelection? _selection;
  bool _over = false;

  void _set(bool v) {
    if (mounted && _over != v) setState(() => _over = v);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = context
        .dependOnInheritedWidgetOfExactType<_SlideScope>()
        ?.selection;
    if (identical(next, _selection)) return;
    _leave();
    _selection = next?.._targets.add(this);
  }

  void _leave() {
    final s = _selection;
    if (s == null) return;
    s._targets.remove(this);
    if (identical(s._over, this)) s._over = null;
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _over);
}

/// Нажать и вести. Мышь ведёт с первого пикселя, палец и перо — после
/// [hold] или сразу вдоль [freeAxis]; до этого жест может забрать
/// прокрутка. Без соперников ведёт любое движение.
class SlideGestureRecognizer extends OneSequenceGestureRecognizer {
  SlideGestureRecognizer({
    super.debugOwner,
    this.hold = const Duration(milliseconds: 200),
    this.claimOnHold = false,
  });

  final Duration hold;

  /// Забрать жест уже по истечении [hold], без движения.
  final bool claimOnHold;

  /// Направление, в котором ничего не прокручивается.
  Axis? freeAxis;

  VoidCallback? onHold;

  /// Откуда и где сейчас указатель.
  void Function(Offset from, Offset at)? onSlide;

  /// Отпустили: вели ли указатель и прошёл ли [hold].
  void Function(Offset at, bool slid, bool held)? onEnd;
  VoidCallback? onCancel;

  static const _slop = 8.0;

  Timer? _timer;
  int? _pointer;
  Offset _from = Offset.zero;
  bool _precise = false, _held = false, _won = false, _slid = false;

  /// Другой жест (долгое нажатие) победил уже после [hold].
  bool get lost => _lost;
  bool _lost = false;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      _pointer == null &&
      event.buttons == kPrimaryButton &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    _from = event.position;
    _precise = event.kind == PointerDeviceKind.mouse;
    _held = _won = _slid = _lost = false;
    _timer = Timer(hold, () {
      _held = true;
      if (claimOnHold && !_won) resolve(GestureDisposition.accepted);
      onHold?.call();
    });
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      final d = event.position - _from;
      if (!_slid) {
        final free = switch (freeAxis) {
          Axis.horizontal => d.dx.abs() > d.dy.abs(),
          Axis.vertical => d.dy.abs() > d.dx.abs(),
          null => false,
        };
        if (d.distance < (_precise ? 1 : _slop)) return;
        if (!_precise && !_held && !_won && !free) return;
        _slid = true;
        _timer?.cancel();
        if (!_won && !_lost) resolve(GestureDisposition.accepted);
      }
      onSlide?.call(_from, event.position);
    } else if (event is PointerUpEvent) {
      final slid = _slid, held = _held;
      _finish();
      onEnd?.call(event.position, slid, held);
    } else if (event is PointerCancelEvent) {
      _finish();
      onCancel?.call();
    }
  }

  void _finish() {
    final p = _pointer;
    if (p == null) return;
    _timer?.cancel();
    _pointer = null;
    if (!_won && !_lost) resolve(GestureDisposition.rejected);
    stopTrackingPointer(p);
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer == _pointer) _won = true;
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer != _pointer) return;
    if (_held || _slid) {
      _lost = true; // ведём дальше: соперник уже своё сделал
      return;
    }
    _timer?.cancel();
    _pointer = null;
    stopTrackingPointer(pointer);
    onCancel?.call();
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  String get debugDescription => 'slide select';
}

/// Исчезает вместе с содержимым: когда всё внутри [EmptyProbe] скрыто и
/// ничего не занимает, [child] не рисуется и места не занимает. Размер,
/// заданный снаружи жёстко, остаётся как есть.
class HideWhenEmpty extends SingleChildRenderObjectWidget {
  const HideWhenEmpty({super.key, required this.probe, super.child});

  final EmptyProbeLink probe;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHideWhenEmpty(probe);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderHideWhenEmpty).probe = probe;
}

/// Связь [HideWhenEmpty] с [EmptyProbe] внутри него.
class EmptyProbeLink {
  bool _empty = false;
  _RenderHideWhenEmpty? _host;

  void _report(bool empty) {
    if (_empty == empty) return;
    _empty = empty;
    // между ними может быть граница раскладки: тогда хозяин сам не узнает
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final h = _host;
      if (h != null && h.attached && h._shown == _empty) h.markNeedsLayout();
    });
  }
}

class _RenderHideWhenEmpty extends RenderProxyBox {
  _RenderHideWhenEmpty(this._probe) {
    _probe._host = this;
  }

  EmptyProbeLink _probe;
  set probe(EmptyProbeLink v) {
    if (identical(v, _probe)) return;
    _probe = v.._host = this;
    markNeedsLayout();
  }

  bool _shown = true;

  @override
  void performLayout() {
    super.performLayout();
    _shown = !_probe._empty || constraints.isTight;
    if (!_shown) size = constraints.smallest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shown) super.paint(context, offset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      _shown && super.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_shown) super.visitChildrenForSemantics(visitor);
  }
}

/// Сообщает [HideWhenEmpty], занимает ли [child] место.
class EmptyProbe extends SingleChildRenderObjectWidget {
  const EmptyProbe({super.key, required this.link, super.child});

  final EmptyProbeLink link;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEmptyProbe(link);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderEmptyProbe)
        ..link = link
        ..markNeedsLayout();
}

class _RenderEmptyProbe extends RenderProxyBox {
  _RenderEmptyProbe(this.link);
  EmptyProbeLink link;

  @override
  void performLayout() {
    super.performLayout();
    link._report(size.isEmpty);
  }
}
