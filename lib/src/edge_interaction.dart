import 'package:material_ui/material_ui.dart';

/// Совместное состояние взаимодействия между скролл-контейнером
/// ([GlassEdgeScroll]) и интерактивными элементами внутри него
/// (кнопки, слайдеры, пикеры цвета и т.п.).
///
/// • [isScrolling] = true, пока пользователь тащит контент контейнера.
///   В это время интерактивные элементы внутри подавляют нажатия.
/// • [scrollBlocked] = true, пока пользователь нажимает на элемент
///   (без перемещения). В это время скролл контейнера блокируется.
///   При перетаскивании (drag) элемента скролл разблокируется — иначе
///   нельзя было бы прокручивать контейнер, тащась за элемент.
class EdgeInteractionHandle {
  final ValueNotifier<bool> isScrolling = ValueNotifier(false);
  final ValueNotifier<bool> scrollBlocked = ValueNotifier(false);

  void dispose() {
    isScrolling.dispose();
    scrollBlocked.dispose();
  }
}

/// Скоуп взаимодействия скролла и нажатий. Предоставляется
/// [GlassEdgeScroll]; дочерние интерактивные элементы читают handle через
/// [maybeOf].
class EdgeInteractionScope extends InheritedWidget {
  const EdgeInteractionScope({
    super.key,
    required this.handle,
    required super.child,
  });

  final EdgeInteractionHandle handle;

  static EdgeInteractionHandle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EdgeInteractionScope>()?.handle;

  @override
  bool updateShouldNotify(EdgeInteractionScope old) => old.handle != handle;
}

/// Оборачивает интерактивный элемент (кнопку, слайдер, пикер цвета и т.п.),
/// чтобы:
///
/// • при нажатии (без перемещения) блокировать скролл родительского
///   [GlassEdgeScroll] (через [EdgeInteractionHandle.scrollBlocked]);
/// • при перетаскивании элемента скролл разблокировать (прокрутка нужна);
/// • во время скролла контейнера ([isScrolling] == true) подавлять нажатия
///   на элемент (`IgnorePointer`).
class EdgePressGuard extends StatefulWidget {
  const EdgePressGuard({
    super.key,
    required this.child,
    this.enabled = true,
  });

  final Widget child;
  final bool enabled;

  @override
  State<EdgePressGuard> createState() => _EdgePressGuardState();
}

class _EdgePressGuardState extends State<EdgePressGuard> {
  EdgeInteractionHandle? _handle;
  bool _pressed = false;
  Offset? _pressStart;

  // Порог перемещения (px), при котором нажатие считается перетаскиванием:
  // меньше — tap (скролл заблокирован), больше — drag (скролл разблокирован).
  static const double _dragThreshold = 4.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _handle = EdgeInteractionScope.maybeOf(context);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled || _pressed) return;
    _pressed = true;
    _pressStart = event.position;
    _handle?.scrollBlocked.value = true;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pressed || _pressStart == null) return;
    final delta = (event.position - _pressStart!).distance;
    if (delta > _dragThreshold) {
      // Перетаскивание элемента — скролл разблокировать, иначе нельзя
      // прокручивать контейнер, тащась за элемент.
      _handle?.scrollBlocked.value = false;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (!_pressed) return;
    _pressed = false;
    _pressStart = null;
    _handle?.scrollBlocked.value = false;
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (!_pressed) return;
    _pressed = false;
    _pressStart = null;
    _handle?.scrollBlocked.value = false;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    final scrolling = _handle?.isScrolling.value ?? false;
    // Во время скролла контейнера нажатия на элемент подавляются.
    if (scrolling) {
      return IgnorePointer(child: widget.child);
    }

    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}
