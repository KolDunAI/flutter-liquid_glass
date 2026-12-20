import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'edge_interaction.dart';
import 'edge_merge.dart';
import 'magnetic_morph.dart';

/// Состояние «стабильности» прокручиваемого контейнера: указатель отпущен
/// и прокрутка осела. В этом состоянии обрезанные границами элементы
/// плавно убираются, а освободившееся место у границ заполняется
/// подгонкой размеров оставшихся элементов.
class EdgeStableInfo {
  const EdgeStableInfo({this.stable = false});
  final bool stable;
}

/// Совместное состояние контейнера, которым пользуются элементы-обёртки
/// ([EdgeMergeClip]): флаг стабильности и анимируемые коэффициенты
/// «заполнения» места у начала и у конца прокрутки.
class EdgeStableHandle {
  final ValueNotifier<EdgeStableInfo> info = ValueNotifier(
    const EdgeStableInfo(),
  );

  // Равномерный коэффициент масштаба оставшихся элементов в стабильном
  // состоянии (заполнение освобождённого места) и подгонка одиночного
  // элемента под маленький экран (≤1). Пропорционально по обеим осям.
  final ValueNotifier<double> fillFactor = ValueNotifier(1);

  // Сдвиги элементов в стабильном состоянии (глобальные px): закрытие
  // промежутков между соседями (спасение сжатых < половины элементов
  // вместо их скрытия) и центрация содержимого при нескольких элементах.
  final ValueNotifier<Map<Object, Offset>> contentShifts = ValueNotifier(
    const {},
  );

  // Элементы, которые в стабильном состоянии убраны (сжаты больше чем
  // на половину — упирание/сжатие не спасает).
  final ValueNotifier<Set<Object>> removedKeys = ValueNotifier(const {});

  // Поперечное сжатие упёртых в границу элементов (ключ → коэффициент
  // ≥ 0.5): высота в горизонтальном контейнере, ширина — в узком
  // вертикальном. Растяжения (коэффициенты > 1) в стабильном состоянии
  // нет: иконки остаются квадратными и одного размера.
  final ValueNotifier<Map<Object, double>> squeezeFactors = ValueNotifier(
    const {},
  );

  // Размер «стандартного односимвольного элемента» по прокручиваемой
  // оси (наименьший элемент контейнера): элементы больше стандарта не
  // исчезают, пока от них не останется части меньше половины стандарта.
  final ValueNotifier<double> standard = ValueNotifier(48);

  // Прогресс убирания обрезанных элементов в стабильном состоянии
  // (0 — обычный размер, 1 — элемент сошёлся на нет). Анимация идёт
  // контроллером контейнера из контекста стабилизации; элементы лишь
  // читают значение — свои контроллеры/твины в элементе не заводятся:
  // запуск анимации из фазы билда в этом дереве не тикал.
  final ValueNotifier<double> removedProgress = ValueNotifier(0);

  // Реестр элементов контейнера: обёртки докладывают свои глобальные
  // прямоугольники на перестроении, хост агрегирует «осталось ли место».
  final Map<Object, Rect> _rects = {};

  void report(Object key, Rect rect) => _rects[key] = rect;

  void unregister(Object key) => _rects.remove(key);

  Iterable<Rect> get rects => _rects.values;

  Iterable<MapEntry<Object, Rect>> get entries => _rects.entries;

  void dispose() {
    info.dispose();
    fillFactor.dispose();
    contentShifts.dispose();
    removedKeys.dispose();
    squeezeFactors.dispose();
    standard.dispose();
    removedProgress.dispose();
  }
}

/// Скоуп стабильного контейнера: обёртки-элементы ищут его через [maybeOf]
/// и читают состояние/факторы заполнения. Ставится обёрткой вокруг
/// прокручиваемого содержимого (готовый контейнер — [GlassEdgeScroll]).
class EdgeStableScope extends InheritedWidget {
  const EdgeStableScope({
    super.key,
    required this.handle,
    required super.child,
  });

  final EdgeStableHandle handle;

  static EdgeStableHandle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EdgeStableScope>()?.handle;

  @override
  bool updateShouldNotify(EdgeStableScope old) => old.handle != handle;
}

/// Готовый контейнер-помощник: прокручиваемый блок, в котором элементы
/// у границ плавно исчезают, а место у границы заполняется ростом
/// оставшихся элементов. Работает с любым содержимым и в любом проекте:
/// clipBehavior — Clip.none, как у ручных скроллов приложения (свечение
/// притяжения не обрезается границами контейнера).
class GlassEdgeScroll extends StatefulWidget {
  const GlassEdgeScroll({
    super.key,
    required this.axis,
    required this.content,
    this.physics,
    this.padding,
    this.leading,
    this.trailing,
    this.edgeStable = true,
  });

  final Axis axis;
  final Widget content;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry? padding;

  /// Несдвигаемые элементы по обе стороны контейнера (для горизонтального
  /// — слева и справа, для вертикального — сверху и снизу): граница
  /// прокручиваемой полосы доходит до них, анимация пропадания на них не
  /// заходит (они лежат вне прокручиваемого скоупа).
  final Widget? leading;
  final Widget? trailing;

  /// Включено ли стабильное состояние, слияние с краем и координация
  /// скролла с нажатиями. При `false` контейнер работает как обычный
  /// `SingleChildScrollView` без анимаций краёв, без блокировки скролла
  /// при нажатии на элементы и без примагничивания.
  final bool edgeStable;

  @override
  State<GlassEdgeScroll> createState() => _GlassEdgeScrollState();
}

class _GlassEdgeScrollState extends State<GlassEdgeScroll>
    with TickerProviderStateMixin {
  final ScrollController _controller = ScrollController();
  final EdgeStableHandle _handle = EdgeStableHandle();
  final EdgeInteractionHandle _interaction = EdgeInteractionHandle();
  Timer? _settleTimer;
  bool _wasDown = false;
  // Эпизод доводки (снап к чистому положению) на одно отпускание.
  bool _snappedEpisode = false;
  bool _programmaticSnap = false;
  late final AnimationController _fill;
  late final AnimationController _removed;

  static const _settleDelay = Duration(milliseconds: 140);
  bool _isScrollingListenerAttached = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
    if (widget.edgeStable) {
      MagneticPointer.instance.revision.addListener(_onPointer);
      _initAnimationControllers();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // ScrollController прикрепляется к ScrollView после initState — в
    // didChangeDependencies он уже доступен, и можно подписаться на
    // isScrollingNotifier (EdgeInteractionScope использует это для
    // подавления нажатий на элементы во время скролла).
    if (widget.edgeStable &&
        !_isScrollingListenerAttached &&
        _controller.hasClients) {
      try {
        _controller.position.isScrollingNotifier.addListener(_onScrollIsScrolling);
        _isScrollingListenerAttached = true;
      } catch (_) {}
    }
  }

  // Ограниченные контроллеры: у unbounded forward() без цели уходит
  // в Infinity и ломает Opacity на стороне элементов. Фактору заполнения
  // нужен upperBound > 1, убиранию — стандартный 0..1.
  void _initAnimationControllers() {
    _fill = AnimationController(
      vsync: this,
      lowerBound: 0,
      upperBound: 2,
      duration: const Duration(milliseconds: 200),
    );
    // Стартовое значение 1 (обычный размер): controller по умолчанию
    // стартует с lowerBound=0, и при первой анимации к 1 промежуточные
    // значения <1 схлопнули бы все элементы «подгонкой» на ходу.
    _fill.value = 1;
    _removed = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _fill.addListener(() => _handle.fillFactor.value = _fill.value);
    _removed.addListener(() => _handle.removedProgress.value = _removed.value);
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    _watchedPos?.isScrollingNotifier.removeListener(_onScrollIdle);
    _watchedPos = null;
    if (_isScrollingListenerAttached) {
      try {
        _controller.position.isScrollingNotifier.removeListener(_onScrollIsScrolling);
      } catch (_) {}
    }
    _controller.removeListener(_onScroll);
    _controller.dispose();
    if (widget.edgeStable) {
      MagneticPointer.instance.revision.removeListener(_onPointer);
      _fill.dispose();
      _removed.dispose();
      _handle.dispose();
      _interaction.dispose();
    }
    super.dispose();
  }

  void _onScroll() {
    if (!widget.edgeStable) return;
    // Любое движение прокрутки — контейнер не стабилен: спасённые/
    // убранные возвращаются, заполнение сворачивается.
    _settleTimer?.cancel();
    _computeStable(stable: false);
    final pos = _controller.hasClients ? _controller.position : null;
    if (pos != null) _watchPosition(pos);
    if (_programmaticSnap) {
      // Свой же снап: эпизод не сбрасываем, но остановку обрабатываем —
      // после доводки должно прийти стабильное состояние.
      if (pos != null && !pos.isScrollingNotifier.value) _scheduleSettle();
      return;
    }
    _snappedEpisode = false;
    // Прокрутка остановилась (в т.ч. конец инерции) — планируем доводку.
    if (pos != null && !pos.isScrollingNotifier.value) _scheduleSettle();
  }

  /// Отслеживает состояние скролла контейнера и выставляет
  /// [EdgeInteractionHandle.isScrolling], чтобы интерактивные элементы
  /// внутри подавляли нажатия во время прокрутки.
  void _onScrollIsScrolling() {
    try {
      final pos = _controller.hasClients ? _controller.position : null;
      _interaction.isScrolling.value = pos?.isScrollingNotifier.value ?? false;
    } catch (_) {}
  }

  ScrollPosition? _watchedPos;

  // Резервный источник: переход в idle не всегда порождает уведомление
  // ScrollController — слушаем isScrollingNotifier напрямую.
  void _watchPosition(ScrollPosition pos) {
    if (identical(_watchedPos, pos)) return;
    _watchedPos?.isScrollingNotifier.removeListener(_onScrollIdle);
    _watchedPos = pos;
    pos.isScrollingNotifier.addListener(_onScrollIdle);
  }

  void _onScrollIdle() {
    final pos = _watchedPos;
    if (pos != null && !pos.isScrollingNotifier.value) _scheduleSettle();
  }

  void _onPointer() {
    if (!widget.edgeStable) return;
    final down = MagneticPointer.instance.isDown;
    if (_wasDown && !down) {
      // Отпустили палец/кнопку мыши/стилуса: если прокрутка осела —
      // контейнер переходит в доводку (снап) и стабильное состояние.
      _scheduleSettle();
    }
    if (down) _snappedEpisode = false; // новый зажим — новый эпизод доводки
    _wasDown = down;
  }

  void _scheduleSettle() {
    if (!widget.edgeStable) return;
    _settleTimer?.cancel();
    _settleTimer = Timer(_settleDelay, () {
      if (!mounted) return;
      final pos = _controller.hasClients ? _controller.position : null;
      if (pos != null && pos.isScrollingNotifier.value) {
        _scheduleSettle(); // ещё летит инерция — перепланируем
        return;
      }
      // Доводка: к ближайшему «чистому» положению (граница иконки у
      // границы вьюпорта), один раз за эпизод отпускания. После снапа
      // прокрутка снова остановится — здесь же сработает стабильное
      // состояние: обрезанная иконка гаснет, место заполняется ростом.
      if (!_snappedEpisode && pos != null) {
        final target = _nearestCleanOffset(pos);
        if (target != null && (target - pos.pixels).abs() > 1.0) {
          _snappedEpisode = true;
          _programmaticSnap = true;
          pos
              .animateTo(
                target,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
              )
              .whenComplete(() {
                _programmaticSnap = false;
                // Переход в idle не всегда порождает уведомление контроллера
                // — планируем стабилизацию сами, иначе после доводки не
                // придёт ни удаление обрезанных, ни заполнение места.
                _scheduleSettle();
              });
          return;
        }
      }
      // Стабильное состояние из контекста таймера (этот контекст в
      // тестах тикает стабильно): спасение/убирание/заполнение/центрация.
      _computeStable(stable: true);
    });
  }

  double? _nearestCleanOffset(ScrollPosition pos) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final vp = box.localToGlobal(Offset.zero) & box.size;
    final t = computeSnapOffset(
      rects: _handle.rects,
      viewportRect: vp,
      axis: widget.axis,
      currentPixels: pos.pixels,
      minExtent: pos.minScrollExtent,
      maxExtent: pos.maxScrollExtent,
    );
    return t;
  }

  /// Стабильное состояние контейнера (после отпускания и доводки):
  ///
  /// • ОДИН элемент в контейнере: стабилизация не включается — свободная
  ///   прокрутка и без центрации; если элемент не влазит по высоте, он
  ///   уменьшается (подгонка под маленький экран), fillFactor ≤ 1.
  ///
  /// • НЕСКОЛЬКО элементов: обрезанные краями элементы спасаются
  ///   закрытием промежутков между соседями (сдвиг содержимого), если
  ///   это даёт им размер не меньше половины; те, что всё равно не
  ///   влазят, убираются (removedKeys). Освободившееся место заполняется
  ///   ОДИНАКОВЫМ коэффициентом для всех оставшихся (fillFactor > 1).
  ///   Если оставшихся больше одного и они короче вьюпорта — содержимое
  ///   центрируется (contentShifts).
  void _computeStable({required bool stable}) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final vp = box.localToGlobal(Offset.zero) & box.size;
    final isV = widget.axis == Axis.vertical;
    final vpStart = isV ? vp.top : vp.left;
    final vpEnd = isV ? vp.bottom : vp.right;
    final vpMain = isV ? vp.height : vp.width;

    double startOf(Rect r) => isV ? r.top : r.left;
    double endOf(Rect r) => isV ? r.bottom : r.right;
    double sizeOf(Rect r) => endOf(r) - startOf(r);
    Offset shiftOffset(double d) => isV ? Offset(0, d) : Offset(d, 0);

    final entries = _handle.entries.toList()
      ..sort((a, b) => startOf(a.value).compareTo(startOf(b.value)));

    // Одиночный элемент: свободная прокрутка + подгонка под экран.
    if (entries.length == 1) {
      final r = entries.single.value;
      _fill.animateTo(
        sizeOf(r) > vpMain ? vpMain / sizeOf(r) : 1.0,
        duration: const Duration(milliseconds: 200),
      );
      _handle.contentShifts.value = const {};
      _handle.removedKeys.value = const {};
      _handle.info.value = const EdgeStableInfo();
      return;
    }

    // «Стандарт» — наименьший элемент по прокручиваемой оси (условно
    // односимвольная иконка): большие элементы (текстовое поле, канвас)
    // не исчезают, пока от них не останется части меньше половины
    // стандарта; они не сжимаются и не упorачиваются — остаются
    // обрезанными на границе, как обычный скролл-контент.
    final sizes = _handle.rects
        .map(isV ? (Rect r) => r.height : (Rect r) => r.width)
        .where((s) => s > 0)
        .toList();
    final standard = sizes.isEmpty ? 48.0 : sizes.reduce(math.min);
    _handle.standard.value = standard;

    if (!stable) {
      _handle.contentShifts.value = const {};
      _handle.removedKeys.value = const {};
      _handle.squeezeFactors.value = const {};
      _fill.animateTo(1, duration: const Duration(milliseconds: 200));
      _removed.reverse();
      _handle.info.value = const EdgeStableInfo();
      return;
    }

    // Обрезанные элементы.
    final clipped = <(Object, Rect, double, double)>[]; // key, rect, outS, outE
    for (final e in entries) {
      final outS = vpStart - startOf(e.value);
      final outE = endOf(e.value) - vpEnd;
      if (outS > 0 || outE > 0) clipped.add((e.key, e.value, outS, outE));
    }

    // Обрезанные элементы: больше половины сжатия (exitFrac > 0.5) —
    // убираются; меньше половины — не прячем: элемент УПИРАЕТСЯ в
    // границу (сдвиг внутрь до границы вьюпорта, без вылёта за неё) и
    // сжимается по поперечной оси не меньше половины (высота в
    // горизонтальном контейнере; ширина — только в узком вертикальном).
    final removed = <Object>{};
    final shift = <Object, Offset>{};
    final squeeze = <Object, double>{};
    for (final (Object key, Rect r, double outS, double outE) in clipped) {
      final main = sizeOf(r);
      final out = outS >= outE ? outS : outE;
      // Большой элемент по прокручиваемой оси: видимость считается
      // против половины стандарта; сжатия/упора нет — остаётся обрезанным
      // на границе и исчезает только когда от него останется меньше
      // половины стандартного односимвольного элемента.
      if (main > standard * 1.05) {
        if (main - out < 0.5 * standard) removed.add(key);
        continue;
      }
      final frac = main <= 0 ? 0.0 : (out / main).clamp(0.0, 1.0);
      if (frac > 0.5) {
        // Больше половины сжатия — не прячем нельзя: убираем.
        removed.add(key);
        continue;
      }
      // Упор в границу: элемент не «улетает» за границу вьюпорта —
      // сдвиг inward до кромки.
      var d = 0.0;
      if (outS >= outE && outS > 0) {
        d = outS;
      } else if (outE > 0) {
        d = -outE;
      }
      if (d != 0) shift[key] = shiftOffset(d);
      // Поперечное сжатие: горизонталь — высота; вертикаль — ширина
      // только в узком контейнере (в широком ширина не меняется вообще).
      if (!isV || _crossNarrow(vp)) {
        final s = (1 - frac).clamp(0.5, 1.0);
        if (s < 0.999) squeeze[key] = s;
      }
    }

    // Свободное место: оставшееся содержимое прижимается к началу
    // (влево/вверх), вместо центрации.
    var pin = 0.0;
    double? minS;
    for (final e in entries) {
      if (removed.contains(e.key)) continue;
      final base = shift[e.key] ?? Offset.zero;
      final s = startOf(e.value) + (isV ? base.dy : base.dx);
      minS = minS == null ? s : math.min(minS, s);
    }
    if (minS != null) pin = vpStart - minS;

    _handle.contentShifts.value = {
      for (final e in entries)
        if (!removed.contains(e.key))
          e.key: (shift[e.key] ?? Offset.zero) + shiftOffset(pin),
    };
    _handle.squeezeFactors.value = squeeze;
    _handle.removedKeys.value = removed;
    // Растяжения в стабильном состоянии нет: иконки остаются квадратными
    // и одного размера, высота/ширина контейнеров не меняются.
    _fill.animateTo(1, duration: const Duration(milliseconds: 200));
    if (removed.isNotEmpty) {
      _removed.forward();
    } else {
      _removed.reverse();
    }
    _handle.info.value = const EdgeStableInfo(stable: true);
  }

  /// Вертикальный контейнер считается узким, когда его поперечный размер
  /// (ширина) мал — тогда ширина иконок у краёв может меняться.
  static bool _crossNarrow(Rect vp) => vp.width < 320;

  /// Обычный скролл без стабильного состояния, слияния с краем и
  /// координации скролла с нажатиями. Даёт контенту ограничение по
  /// размеру вьюпорта, чтобы Expanded внутри контента работал.
  Widget _buildPlainScroll(BuildContext context) {
    final scroll = LayoutBuilder(
      builder: (context, viewportConstraints) {
        return SingleChildScrollView(
          controller: _controller,
          clipBehavior: Clip.hardEdge,
          scrollDirection: widget.axis,
          physics: widget.physics,
          padding: widget.padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: widget.axis == Axis.vertical
                  ? (viewportConstraints.maxHeight.isFinite
                      ? viewportConstraints.maxHeight
                      : 0.0)
                  : 0.0,
              maxHeight: widget.axis == Axis.vertical
                  ? double.infinity
                  : (viewportConstraints.maxHeight.isFinite
                      ? viewportConstraints.maxHeight
                      : double.infinity),
              minWidth: widget.axis == Axis.horizontal
                  ? (viewportConstraints.maxWidth.isFinite
                      ? viewportConstraints.maxWidth
                      : 0.0)
                  : 0.0,
              maxWidth: widget.axis == Axis.horizontal
                  ? double.infinity
                  : (viewportConstraints.maxWidth.isFinite
                      ? viewportConstraints.maxWidth
                      : double.infinity),
            ),
            child: widget.content,
          ),
        );
      },
    );
    if (widget.leading == null && widget.trailing == null) return scroll;
    return widget.axis == Axis.vertical
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leading != null) widget.leading!,
              Expanded(child: scroll),
              if (widget.trailing != null) widget.trailing!,
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leading != null) widget.leading!,
              Expanded(child: scroll),
              if (widget.trailing != null) widget.trailing!,
            ],
          );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.edgeStable) {
      return _buildPlainScroll(context);
    }

    final scroll = LayoutBuilder(
      builder: (context, viewportConstraints) {
        // Если контент короче вьюпорта по главной оси, растягиваем его на
        // всю доступную высоту/ширину, чтобы не оставалось пустого места
        // снизу/справа. Когда контент длиннее вьюпорта, min-ограничение не
        // влияет — скролл работает как обычно.
        final minMain = widget.axis == Axis.vertical
            ? (viewportConstraints.maxHeight.isFinite
                ? viewportConstraints.maxHeight
                : 0.0)
            : 0.0;
        final minCross = widget.axis == Axis.horizontal
            ? (viewportConstraints.maxWidth.isFinite
                ? viewportConstraints.maxWidth
                : 0.0)
            : 0.0;
        return EdgeInteractionScope(
          handle: _interaction,
          child: EdgeStableScope(
            handle: _handle,
            child: ValueListenableBuilder(
              valueListenable: _interaction.scrollBlocked,
              builder: (context, blocked, child) {
                return SingleChildScrollView(
                  controller: _controller,
                  clipBehavior: Clip.hardEdge,
                  scrollDirection: widget.axis,
                  // При нажатом/перетаскиваемом элементе внутри скролл
                  // блокируется — иначе палец одновременно тащит контент
                  // и активирует кнопку под ним.
                  physics: blocked
                      ? const NeverScrollableScrollPhysics()
                      : widget.physics,
                  padding: widget.padding,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: minMain,
                      minWidth: minCross,
                    ),
                    child: widget.content,
                  ),
                );
              },
            ),
          ),
        );
      },
    );
    // Подписка на isScrolling контейнера (EdgeInteractionScope использует
    // это для подавления нажатий на элементы во время скролла).
    if (!_isScrollingListenerAttached && _controller.hasClients) {
      try {
        _controller.position.isScrollingNotifier.addListener(_onScrollIsScrolling);
        _isScrollingListenerAttached = true;
      } catch (_) {}
    }

    if (widget.leading == null && widget.trailing == null) return scroll;
    // Несдвигаемые элементы по краям: прокручиваемая полоса — только
    // между ними.
    return widget.axis == Axis.vertical
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leading != null) widget.leading!,
              Expanded(child: scroll),
              if (widget.trailing != null) widget.trailing!,
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leading != null) widget.leading!,
              Expanded(child: scroll),
              if (widget.trailing != null) widget.trailing!,
            ],
          );
  }
}

/// Ближайшее «чистое» положение прокрутки: из всех границ элементов
/// выбирается та, что ближе всего к выравниванию с границей вьюпорта
/// (начало элемента к началу вьюпорта или конец к концу — слева/справа
/// либо сверху/снизу), и возвращается прокрутка, выравнивающая её.
/// null — если ничего не обрезано или ближайшее выравнивание уже
/// текущее положение (снап не нужен). Координаты rects/viewportRect —
/// глобальные; currentPixels — текущее положение прокрутки.
double? computeSnapOffset({
  required Iterable<Rect> rects,
  required Rect viewportRect,
  required Axis axis,
  required double currentPixels,
  required double minExtent,
  required double maxExtent,
}) {
  final isV = axis == Axis.vertical;
  final vpStart = isV ? viewportRect.top : viewportRect.left;
  final vpEnd = isV ? viewportRect.bottom : viewportRect.right;

  var clipped = false;
  for (final r in rects) {
    if ((isV ? r.top : r.left) - vpStart < 0 ||
        (isV ? r.bottom : r.right) - vpEnd > 0) {
      clipped = true;
      break;
    }
  }
  if (!clipped) return null;

  double? best;
  var bestAbs = double.infinity;
  for (final r in rects) {
    // Δ прокрутки, выравнивающее начало/конец элемента с краем вьюпорта.
    final dStart = (isV ? r.top : r.left) - vpStart;
    final dEnd = (isV ? r.bottom : r.right) - vpEnd;
    for (final d in [dStart, dEnd]) {
      final raw = currentPixels + d;
      // Недостижимое выравнивание (за пределами прокрутки) пропускаем:
      // зажатый кандидат с ad=0 ложно показывал «уже чисто».
      if (raw < minExtent || raw > maxExtent) continue;
      final ad = (raw - currentPixels).abs();
      if (ad < bestAbs) {
        bestAbs = ad;
        best = raw;
      }
    }
  }
  return bestAbs > 1.0 ? best : null;
}
