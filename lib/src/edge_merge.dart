import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'edge_stable.dart';

/// Слияние объекта с краем прокручиваемого контейнера — «как вода»:
/// объект у границы вьюпорта **уменьшается целиком** (заливка, символ и
/// внешнее свечение пропорционально сжимаются к закреплённому краю), а
/// при полном выходе за край плавно сходит на нет. Символ при этом
/// всегда остаётся в центре видимой формы: сжатие — пропорциональный
/// трансформ вокруг якоря, а не клип.
///
/// Для содержимого с текстом исчезание идёт **по элементам текста**:
/// по вертикали — по строкам, по горизонтали — по словам (самая внешняя
/// строка/слово гаснет первой, за ней следующая). Если внутри нет
/// [RenderParagraph] (иконки, кнопки), исчезает весь объект целиком.
///
/// В стабильном состоянии контейнера ([GlassEdgeScroll]) обрезанные
/// границами элементы плавно убираются полностью, а освободившееся
/// место у границы заполняется ростом оставшихся элементов.
///
/// Клипа нет намеренно: увеличенная притяжением кнопка и её внешнее
/// свечение никогда не обрезаются границами контейнера (текст клипится
/// по вьюпорту — иначе он рисовался бы за пределами карточки).
///
/// Использование: обернуть элементы скролл-контейнера (кнопки дока,
/// строки списка) — виджет сам находит ближайший [Scrollable] и,
/// если он лежит внутри [EdgeStableScope], подключается к его
/// стабильному состоянию.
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
  EdgeStableHandle? _scope;

  // Кеш геометрии текста: строки/слова пересчитываются только при
  // смене текста или размера абзаца.
  RenderParagraph? _para;
  String? _paraText;
  Size? _paraSize;
  bool _atStart = false;
  List<Rect> _regions = const [];

  @override
  void initState() {
    super.initState();
    // В первом кадре render-объектов ещё нет: без пересчёта после кадра
    // крайние элементы оставались бы нераздутыми до первого внешнего
    // перестроения и «скачили» бы форму посреди работы.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _scope?.unregister(this);
    super.dispose();
  }

  static RenderParagraph? _findParagraph(RenderObject? node) {
    if (node == null) return null;
    if (node is RenderParagraph) return node;
    RenderParagraph? found;
    node.visitChildren((child) => found ??= _findParagraph(child));
    return found;
  }

  /// Иконочный символ (код-поинт из приватной области Unicode, как в
  /// MaterialIcons) — не текстовое содержимое: для таких абзацев работает
  /// сжатие у края, а не построчное гашение.
  static bool _isIconParagraph(RenderParagraph p) {
    final t = p.text.toPlainText();
    if (t.trim().isEmpty) return true;
    return t.codeUnits.every((c) => c >= 0xE000 && c <= 0xF8FF);
  }

  // Кеш вложенных регионов (Leaf-блоки subtree): пересчёт при смене
  // root-объекта, размера или стороны выхода.
  RenderObject? _nestedRoot;
  Size? _nestedSize;
  bool _nestedAtStart = false;
  List<Rect> _nestedRegions = const [];

  /// Регионы = «листья» вложенности render-дерева ребёнка (самые
  /// внутренние блоки — дочерние элементы дочерних элементов): по ним
  /// иконки/блоки сворачиваются поштучно у границы, а не секцией
  /// целиком. null — вложенности нет (< 2 листьев).
  List<Rect>? _nestedLeafRegions(RenderObject root, bool isV, bool atStart) {
    final rootBox = root is RenderBox ? root : null;
    if (rootBox == null || !rootBox.hasSize) return null;
    if (_nestedRoot == root &&
        _nestedSize == rootBox.size &&
        _nestedAtStart == atStart) {
      return _nestedRegions.isEmpty ? null : _nestedRegions;
    }
    final leaves = <RenderBox>[];
    void visit(RenderObject n) {
      if (n is RenderBox && n.hasSize) {
        var hasBoxChild = false;
        n.visitChildren((c) {
          if (c is RenderBox && c.hasSize) hasBoxChild = true;
        });
        if (!hasBoxChild) leaves.add(n);
      }
      n.visitChildren(visit);
    }

    visit(root);
    if (leaves.length < 2) {
      _nestedRoot = root;
      _nestedSize = rootBox.size;
      _nestedAtStart = atStart;
      _nestedRegions = const [];
      return null;
    }
    final rects = leaves
        .map(
          (b) => rootBox.globalToLocal(b.localToGlobal(Offset.zero)) & b.size,
        )
        .where((r) => r.width > 1 && r.height > 1)
        .toList();
    // Ряд/колонка вложенных элементов ПОПЕРЁК оси прокрутки (горизонтальный
    // ряд в вертикальном скролле, вертикальная колонка в горизонтальном)
    // пересекает границу сразу целиком — такой ряд исчезает одной линией
    // (единый регион), а не поэлементно; стек ВДОЛЬ оси пересекает границу
    // в разное время — там уместно поэлементное сворачивание.
    final union = rects.reduce((a, b) => a.expandToInclude(b));
    final mainSpread = isV ? union.height : union.width;
    final crossSpread = isV ? union.width : union.height;
    var maxMain = 0.0;
    var maxCross = 0.0;
    for (final r in rects) {
      maxMain = math.max(maxMain, isV ? r.height : r.width);
      maxCross = math.max(maxCross, isV ? r.width : r.height);
    }
    if (crossSpread > 1.5 * maxCross && mainSpread <= 1.5 * maxMain) {
      _nestedRoot = root;
      _nestedSize = rootBox.size;
      _nestedAtStart = atStart;
      _nestedRegions = [union];
      return _nestedRegions;
    }
    rects.sort(
      (a, b) => isV
          ? (atStart ? a.top.compareTo(b.top) : b.top.compareTo(a.top))
          : (atStart ? a.left.compareTo(b.left) : b.left.compareTo(a.left)),
    );
    _nestedRoot = root;
    _nestedSize = rootBox.size;
    _nestedAtStart = atStart;
    _nestedRegions = rects;
    return rects.isEmpty ? null : rects;
  }

  Rect? _boxes(RenderParagraph p, int start, int end) {
    if (end <= start) return null;
    try {
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
      );
      if (boxes.isEmpty) return null;
      Rect r = boxes.first.toRect();
      for (final b in boxes.skip(1)) {
        r = r.expandToInclude(b.toRect());
      }
      return r;
    } catch (_) {
      return null;
    }
  }

  double? _caretY(RenderParagraph p, int offset) {
    try {
      return p.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
    } catch (_) {
      return null;
    }
  }

  /// Элементы текста в локальных координатах ребёнка, от самого внешнего
  /// к внутреннему: строки (вертикаль) или слова (горизонталь).
  List<Rect>? _computeRegions(
    RenderParagraph p, {
    required bool isV,
    required bool atStart,
  }) {
    final text = p.text.toPlainText();
    if (text.trim().isEmpty) return null;
    final rects = <Rect>[];
    if (isV) {
      // Строки: сканcaret-ом по символам, группы по одинаковому dy.
      var i = 0;
      while (i < text.length) {
        final dy = _caretY(p, i);
        var j = i + 1;
        if (dy != null) {
          while (j < text.length && _caretY(p, j) == dy) {
            j++;
          }
        } else {
          j = i + 1;
        }
        final r = _boxes(p, i, j);
        if (r != null) rects.add(r);
        i = j;
      }
      rects.sort(
        (a, b) => atStart ? a.top.compareTo(b.top) : b.top.compareTo(a.top),
      );
    } else {
      // Слова: диапазоны без пробелов между ними.
      var i = 0;
      while (i < text.length) {
        while (i < text.length && text[i].trim().isEmpty) {
          i++;
        }
        final s = i;
        while (i < text.length && text[i].trim().isNotEmpty) {
          i++;
        }
        final r = _boxes(p, s, i);
        if (r != null) rects.add(r);
      }
      rects.sort(
        (a, b) => atStart ? a.left.compareTo(b.left) : b.left.compareTo(a.left),
      );
    }
    return rects.isEmpty ? null : rects;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final scrollable = Scrollable.of(context);
    final scope = EdgeStableScope.maybeOf(context);
    _scope = scope;
    final isV = widget.axis == Axis.vertical;
    return AnimatedBuilder(
      animation: scope == null
          ? scrollable.position
          : Listenable.merge([
              scrollable.position,
              scope.info,
              scope.fillFactor,
              scope.removedProgress,
              scope.contentShifts,
              scope.removedKeys,
              scope.squeezeFactors,
              scope.standard,
            ]),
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
        scope?.report(this, itemRect);

        final outStart = isV
            ? vpRect.top - itemRect.top
            : vpRect.left - itemRect.left;
        final outEnd = isV
            ? itemRect.bottom - vpRect.bottom
            : itemRect.right - vpRect.right;
        final atStart = outStart > 0 && outStart >= outEnd;
        final exiting = outStart > 0 || outEnd > 0;
        final itemMain = isV ? itemRect.height : itemRect.width;
        final exitFrac = exiting
            ? ((atStart ? outStart : outEnd) / itemMain).clamp(0.0, 1.0)
            : 0.0;
        final rampT = exiting ? _smooth(exitFrac) : 0.0;

        // Стабильное состояние: убранные контейнером элементы плавно
        // сжимаются и гаснут; прогресс даёт контроллер контейнера —
        // элемент лишь читает значение (свои контроллеры в билде не
        // тикали). Спасённые закрытием промежутков не убираются.
        final removedT = scope != null && scope.removedKeys.value.contains(this)
            ? scope.removedProgress.value
            : 0.0;

        // Большие элементы по прокручиваемой оси (текстовое поле,
        // канвас): пропорциональное сжатие выключено (размер не меняется),
        // построчное/пословное гашение текста сохраняется, не-текст
        // клипается по вьюпорту без изменения размера.
        final standard = scope?.standard.value ?? 48;
        final mainSize = isV ? itemBox.size.height : itemBox.size.width;
        final large = mainSize > standard * 1.05;

        // Текст: строки/слова гаснут поэлементно вместо сжатия блока.
        // Абзац-иконка (символ из приватной области) текстом не считается:
        // иначе иконки дока теряли сжатие у края и просто гасли.
        // Если текстового содержимого нет — регионы = вложенные Leaf-
        // блоки («дочерние элементы дочерних элементов»): они сворачиваются
        // поштучно у границы вместо секции целиком.
        List<Rect>? regions;
        var regionsScaled = false;
        if (exiting) {
          final p = _findParagraph(found);
          if (p != null && !_isIconParagraph(p)) {
            if (_para != p ||
                _paraText != p.text.toPlainText() ||
                _paraSize != p.size ||
                _atStart != atStart) {
              _para = p;
              _paraText = p.text.toPlainText();
              _paraSize = p.size;
              _atStart = atStart;
              _regions =
                  _computeRegions(p, isV: isV, atStart: atStart) ?? const [];
            }
            regions = _regions.isEmpty ? null : _regions;
          }
          if (regions == null && !large && found != null) {
            // Вложенные блоки: сворачивание поштучно, не секцией целиком.
            final nested = _nestedLeafRegions(found, isV, atStart);
            if (nested != null) {
              regions = nested;
              regionsScaled = true;
            }
          }
        }

        // Матрица пропорционального сжатия у края (не для текста) в
        // локальных координатах ребёнка.
        final size = itemBox.size;
        final center = Offset(size.width / 2, size.height / 2);
        Matrix4 m = Matrix4.identity();
        var active = false;
        void applyAround(Offset p, double sx, double sy) {
          if (sx == 1 && sy == 1) return;
          active = true;
          final next = _scaleAround(p, sx, sy);
          next.multiply(m);
          m = next;
        }

        final textFront = rampT;
        final front = large ? 0.0 : rampT;
        if (regions == null && front > 0.001) {
          final eff = computeEdgeMerge(
            itemRect: itemRect,
            viewportRect: vpRect,
            axis: widget.axis,
            baseRadius: widget.radius,
          );
          final sx = itemRect.width <= 0
              ? 1.0
              : (eff.rect.width / itemRect.width).clamp(0.0001, 1.0);
          final sy = itemRect.height <= 0
              ? 1.0
              : (eff.rect.height / itemRect.height).clamp(0.0001, 1.0);
          final a = eff.anchor;
          applyAround(
            Offset((a.x + 1) / 2 * size.width, (a.y + 1) / 2 * size.height),
            sx,
            sy,
          );
        }

        // Равномерный коэффициент: заполнение освобождённого места (>1)
        // или подгонка одиночного элемента под маленький экран (<1).
        // Заполнение в стабильном состоянии меняет ТОЛЬКО поперечную ось
        // (в горизонтальной прокрутке — высоту, не расширяя контейнеры;
        // в вертикальной — ширину); подгонка одиночного элемента —
        // пропорционально по обеим осям (без искажения иконок).
        final ff = scope?.fillFactor.value ?? 1;
        if (ff > 1.001) {
          applyAround(center, isV ? ff : 1, isV ? 1 : ff);
        } else if ((ff - 1).abs() > 0.001) {
          applyAround(center, ff, ff);
        }

        // Поперечное сжатие упёртых в границу элементов в стабильном
        // состоянии: высота в горизонтальном контейнере, ширина — в
        // узком вертикальном; растяжения нет (иконки квадратные).
        final sq = scope?.squeezeFactors.value[this];
        if (sq != null && sq < 0.999) {
          applyAround(center, isV ? sq : 1, isV ? 1 : sq);
        }

        // Сдвиг в стабильном состоянии: закрытие промежутков между
        // соседями (спасение сжатых элементов) и центрация содержимого.
        final sh = scope?.contentShifts.value[this];
        if (sh != null && (sh.dx != 0 || sh.dy != 0)) {
          active = true;
          final t = Matrix4.translationValues(sh.dx, sh.dy, 0);
          t.multiply(m);
          m = t;
        }

        // Убирание обрезанного элемента в стабильном состоянии: сжатие
        // к центру и гашение; возврат — обратный ход прогресса.
        if (removedT > 0.001) {
          applyAround(center, 1 - removedT, 1 - removedT);
        }

        Rect? clip;
        if (exiting) {
          // Видимая часть вьюпорта в локальных координатах ребёнка: за
          // границей контейнера рисоваться ничего не должно.
          clip = Rect.fromLTWH(
            vpRect.left - itemRect.left,
            vpRect.top - itemRect.top,
            math.min(vpRect.right, itemRect.right) -
                math.max(vpRect.left, itemRect.left),
            math.min(vpRect.bottom, itemRect.bottom) -
                math.max(vpRect.top, itemRect.top),
          );
        }

        Widget content = child!;
        if (regions != null && textFront > 0.001) {
          content = EdgeTextDissolve(
            regions: regions,
            front: textFront,
            clip: clip!,
            scaleRegions: regionsScaled,
            atStart: atStart,
            isV: isV,
            child: child,
          );
        }
        if (removedT > 0.001) {
          // Удаление возвращает layout-место: бокс элемента сжимается к
          // нулю (соседи пододвигаются на его место), а глиф тем же
          // прогрессом гаснет и сжимается — пустого слота у края не
          // остаётся (раньше удалялся только paint, слот держался).
          content = Opacity(opacity: 1 - removedT, child: content);
          content = ConstrainedBox(
            constraints: isV
                ? BoxConstraints.tightFor(height: size.height * (1 - removedT))
                : BoxConstraints.tightFor(width: size.width * (1 - removedT)),
            child: content,
          );
        }
        Widget result = content;
        if (active) {
          result = Transform(
            alignment: Alignment.topLeft,
            transform: m,
            child: result,
          );
        }
        // Клип по вьюпорту: контейнер с Clip.none, и анимация
        // сворачивания (в т.ч. высоких юнитов) не должна уходить за
        // границы контейнера — рисуем только видимую часть.
        // Клип適用ется только когда элемент вылез за край больше чем на
        // половину (exitFrac > 0.5). При <= половины элемент упирается в
        // границу без вылета (сдвиг inward через contentShifts), без clip'а —
        // иначе кнопка просто у края вьюпорта обрезалась бы правым/нижним
        // краем. Клип適用ется только по оси скролла (isV), чтобы не обрезать
        // слайдеры/поля по поперечной оси. У текстовых и больших элементов
        // углы клипа скругляются, чтобы обрезка выглядела естественно.
        if (exitFrac > 0.5 && clip != null) {
          result = EdgeTextDissolve(
            regions: const [],
            front: 0,
            clip: clip,
            clipOnly: true,
            borderRadius: widget.radius,
            isV: widget.axis == Axis.vertical,
            child: result,
          );
        }
        // Координация со скроллом контейнера (EdgeInteractionScope) происходит
        // на уровне GlassEdgeScroll: физика скролла блокируется через
        // EdgeInteractionHandle.scrollBlocked, а во время скролла нажатия на
        // элементы подавляются через EdgePressGuard, который применяется
        // к конкретным интерактивным элементам (кнопки, слайдеры, пикеры)
        // на стороне приложения.
        return result;
      },
    );
  }
}

double _smooth(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// Масштаб вокруг точки [p] в локальных координатах (для Transform с
/// alignment topLeft): T(p)·S·T(-p).
Matrix4 _scaleAround(Offset p, double sx, double sy) =>
    Matrix4.translationValues(p.dx, p.dy, 0)
      ..multiply(Matrix4.diagonal3Values(sx, sy, 1))
      ..multiply(Matrix4.translationValues(-p.dx, -p.dy, 0));

/// Поэлементное гаснение текста: области-регионы (строки/слова) от
/// самого внешнего гаснут первыми со сдвигом по прогрессу [front];
/// остальное рисуется одним слоем. Клип [clip] — видимая часть вьюпорта
/// в локальных координатах ребёнка.
///
/// Реализация — повторная отрисовка ребёнка в saveLayer с клипом по
/// региону и альфой слоя: регионы не пересекаются, поэтому каждая
/// часть текста рисуется ровно один раз со своей прозрачностью.
class EdgeTextDissolve extends SingleChildRenderObjectWidget {
  const EdgeTextDissolve({
    super.key,
    required this.regions,
    required this.front,
    required this.clip,
    this.clipOnly = false,
    this.scaleRegions = false,
    this.atStart = false,
    this.isV = false,
    this.borderRadius = 0.0,
    super.child,
  });

  final List<Rect> regions;
  final double front;
  final Rect clip;

  /// Только клип по [clip] (для больших элементов: размер не меняется,
  /// за границей контейнера не рисуем).
  final bool clipOnly;

  /// Радиус скругления углов клипа, чтобы обрезанный элемент выглядел
  /// естественно (не резко обрезанным).
  final double borderRadius;

  /// Регионы additionally scale (fold) around their far-side edge as
  /// they fade — for nested blocks ("children of children").
  final bool scaleRegions;

  /// Exit side and axis — for selecting the region's scale anchor.
  final bool atStart;
  final bool isV;

  @override
  RenderEdgeTextDissolve createRenderObject(BuildContext context) =>
      RenderEdgeTextDissolve(
        regions,
        front,
        clip,
        clipOnly,
        scaleRegions,
        atStart,
        isV,
        borderRadius,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderEdgeTextDissolve renderObject,
  ) {
    renderObject.regions = regions;
    renderObject.front = front;
    renderObject.clip = clip;
    renderObject.clipOnly = clipOnly;
    renderObject.borderRadius = borderRadius;
    renderObject.scaleRegions = scaleRegions;
    renderObject.atStart = atStart;
    renderObject.isV = isV;
    renderObject.markNeedsPaint();
  }
}

class RenderEdgeTextDissolve extends RenderProxyBox {
  RenderEdgeTextDissolve(
    this.regions,
    this.front,
    this.clip, [
    this.clipOnly = false,
    this.scaleRegions = false,
    this.atStart = false,
    this.isV = false,
    this.borderRadius = 0.0,
    RenderBox? child,
  ]) : super(child);

  List<Rect> regions;
  double front;
  Rect clip;
  bool clipOnly;
  double borderRadius;
  bool scaleRegions;
  bool atStart;
  bool isV;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (front >= 0.999) return; // элемент полностью убран
    if (clipOnly) {
      // Только клип по вьюпорту: размер элемента не меняется.
      // Клип適用ется только по оси скролла (isV), чтобы не обрезать
      // слайдеры/поля по поперечной оси (вертикальный скролл не должен
      // обрезать слайдер по горизонтали и наоборот).
      final canvas = context.canvas;
      canvas.save();
      final shifted = clip.shift(offset);
      Rect clipRect;
      if (isV) {
        // Вертикальный скролл: клипим только по Y, ширина полная.
        clipRect = Rect.fromLTWH(0, shifted.top, size.width, shifted.height);
      } else {
        // Горизонтальный скролл: клипим только по X, высота полная.
        clipRect = Rect.fromLTWH(shifted.left, 0, shifted.width, size.height);
      }
      if (borderRadius > 0) {
        canvas.clipRRect(
          ui.RRect.fromRectAndRadius(
            clipRect,
            Radius.circular(borderRadius),
          ),
        );
      } else {
        canvas.clipRect(clipRect);
      }
      child.paint(context, offset);
      canvas.restore();
      return;
    }
    if (front <= 0.001 || regions.isEmpty) {
      context.paintChild(child, offset);
      return;
    }
    final canvas = context.canvas;
    final n = regions.length;
    final k = math.min(n, math.max(1, (front * (n + 1)).ceil()));
    // Регионы со сдвигом: внешние гаснут первыми. Каждая итерация, которая
    // доходит до saveLayer, делает ровно 2 save и 2 restore — try/finally
    // гарантирует баланс даже при исключении внутри дочерней отрисовки, а
    // continue стоит только ДО любого save, чтобы лишних restore не было.
    for (var i = 0; i < k; i++) {
      final p = (front * (n + 1) - i).clamp(0.0, 1.0);
      final alpha = 1.0 - p;
      if (alpha >= 0.999) continue; // ещё видим — нарисует общий слой
      final r = regions[i].intersect(clip);
      if (r.isEmpty) continue;
      canvas.saveLayer(
        offset & child.size,
        Paint()
          ..color = Color.fromARGB((alpha * 255).round(), 255, 255, 255),
      );
      try {
        canvas.save();
        try {
          canvas.clipRect(r.shift(offset));
          if (scaleRegions) {
            // Свёртывание региона вокруг его дальнего края: блок у границы
            // сжимается и гаснет поштучно, не трогая соседей.
            final anchor = isV
                ? Offset(r.center.dx, atStart ? r.bottom : r.top)
                : Offset(atStart ? r.right : r.left, r.center.dy);
            final s = 1 - 0.5 * p;
            final mtx = Matrix4.translationValues(anchor.dx, anchor.dy, 0)
              ..multiply(Matrix4.diagonal3Values(s, s, 1))
              ..multiply(Matrix4.translationValues(-anchor.dx, -anchor.dy, 0));
            canvas.transform(mtx.storage);
          }
          child.paint(context, offset);
        } finally {
          canvas.restore();
        }
      } finally {
        canvas.restore();
      }
    }
    // Остаток (внутренние регионы и пробелы) — одним слоем alpha 1,
    // клип по вьюпорту минус ступенчатые регионы.
    Path comp = Path()..addRect(clip);
    for (var i = 0; i < k; i++) {
      final alpha = 1.0 - (front * (n + 1) - i).clamp(0.0, 1.0);
      if (alpha >= 0.999) continue;
      final r = regions[i].intersect(clip);
      if (r.isEmpty) continue;
      comp = Path.combine(PathOperation.difference, comp, Path()..addRect(r));
    }
    canvas.save();
    canvas.clipPath(comp.shift(offset));
    child.paint(context, offset);
    canvas.restore();
  }
}

/// Видимая геометрия объекта у края вьюпорта: пока объект целиком
/// внутри вьюпорта (даже вплотную к краю), он обычного размера;
/// как только начинает выходить за край, сжатие плавно нарастает
/// от полного размера и сходит на нет при полном выходе. Переход
/// «полный размер → сжатый» непрерывен с обеих сторон, включая
/// момент старта прокрутки от упора (иначе иконка скачком схлопывалась
/// вполовину).
///
/// [anchor] — точка, вокруг которой видимая часть сжимается (закреплённый
/// край объекта): трансформ пропорционально уменьшает весь объект, поэтому
/// символ остаётся в центре видимой формы и уменьшается вместе с ней.
/// Координаты — глобальные, как вход.
({Rect rect, double radius, Alignment anchor}) computeEdgeMerge({
  required Rect itemRect,
  required Rect viewportRect,
  required Axis axis,
  required double baseRadius,
}) {
  final visible = itemRect.intersect(viewportRect);
  if (visible.isEmpty) {
    return (rect: Rect.zero, radius: baseRadius, anchor: Alignment.center);
  }

  final isV = axis == Axis.vertical;
  final itemMain = isV ? itemRect.height : itemRect.width;
  final vpStart = isV ? viewportRect.top : viewportRect.left;
  final vpEnd = isV ? viewportRect.bottom : viewportRect.right;
  final itStart = isV ? itemRect.top : itemRect.left;
  final itEnd = isV ? itemRect.bottom : itemRect.right;

  final outStart = vpStart - itStart; // >0: объект выходит за начало
  final outEnd = itEnd - vpEnd; // >0: объект выходит за конец

  // Якорь сжатия: закреплённый край объекта (по главной оси), по
  // поперечной — центр (поперечное сжатие симметрично).
  Alignment anchor(bool atStart) {
    if (isV) return atStart ? const Alignment(0, -1) : const Alignment(0, 1);
    return atStart ? const Alignment(1, 0) : const Alignment(-1, 0);
  }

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
      // (при выходе) и возвращается к ней (при входе).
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

  // Выход за край: прогресс 0..1 по доле выхода; s — плавная кривая.
  // При e=0 сжатие нулевое (объект обычного размера) — переход от
  // полного размера непрерывен; при e=1 объект сошёл на нет.
  ({Rect rect, double radius, Alignment anchor}) exit(bool atStart) {
    final frac =
        ((outStart > 0 && outStart >= outEnd ? outStart : outEnd) / itemMain)
            .clamp(0.0, 1.0);
    final t = _smooth(frac);
    final s = shape(atStart, 0.92 * t, t, crossShrink: 0.75 * t);
    return (rect: s.rect, radius: s.radius, anchor: anchor(atStart));
  }

  if (outStart > 0 && outStart >= outEnd) return exit(true);
  if (outEnd > 0) return exit(false);

  // Целиком внутри (вплотную к краю или с запасом) — обычный размер.
  return (rect: visible, radius: baseRadius, anchor: Alignment.center);
}

/// Оборачивает каждый элемент [children] в EdgeMergeClip — единая
/// обёртка для панелей/дока (вместо копий в приложениях): блоки у границ
/// прокрутки плавно сворачиваются, оставшиеся подгоняются под
/// освободившееся место.
List<Widget> wrapEdgeBlocks(List<Widget> children,
    {double radius = 14, bool enabled = true}) => [
  for (final w in children)
    EdgeMergeClip(radius: radius, enabled: enabled, child: w),
];
