import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart' show GlassScope;
import 'glass_tuning.dart';
import 'liquid_glass.dart';
import 'palette.dart';

/// Адаптивный цвет надписей на стекле: над светлым местом фона текст и
/// значки тёмные, над тёмным — светлые (как Liquid Glass в iOS).
///
/// Как это работает: [AdaptiveBackdrop] оборачивает то, что лежит под
/// стеклом (фон и холст), и после перерисовки снимает его крошечную копию;
/// [AdaptiveInk] смотрит яркость под собой и плавно меняет цвет надписи.
/// Без [AdaptiveBackdrop] всё остаётся в цветах палитры.

/// Карта яркости фона под стеклом. Одна на приложение: меню и диалоги живут
/// в другом Overlay и не видят [AdaptiveBackdrop] через контекст.
class BackdropLuminance extends ChangeNotifier {
  BackdropLuminance._();
  static final BackdropLuminance instance = BackdropLuminance._();

  /// Логических пикселей на одну ячейку карты.
  static const double cell = 12;

  Object? _owner;
  Float32List? _log;
  int _w = 0, _h = 0;
  Rect _area = Rect.zero;

  /// sRGB 0..255 → линейная яркость канала.
  static final Float32List _linear = Float32List.fromList([
    for (var i = 0; i < 256; i++) _toLinear(i / 255),
  ]);

  static double _toLinear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  void _set(Object owner, Uint8List rgba, int w, int h, Rect area) {
    final log = Float32List(w * h);
    for (var i = 0, o = 0; i < log.length; i++, o += 4) {
      final l =
          0.2126 * _linear[rgba[o]] +
          0.7152 * _linear[rgba[o + 1]] +
          0.0722 * _linear[rgba[o + 2]];
      log[i] = math.log(l + 0.05);
    }
    _owner = owner;
    _log = log;
    _w = w;
    _h = h;
    _area = area;
    notifyListeners();
  }

  void _clear(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _log = null;
    notifyListeners();
  }

  /// Подставить карту вручную (в тестах снимок экрана не приходит).
  @visibleForTesting
  void debugSet(Uint8List rgba, int w, int h, Rect area) =>
      _set(this, rgba, w, h, area);

  @visibleForTesting
  void debugClear() => _clear(this);

  /// Средняя относительная яркость (0..1) под [rect] в координатах окна;
  /// null, если она неизвестна. Усредняется логарифм: контраст — это
  /// отношение яркостей, и половина светлого с половиной тёмного должна
  /// давать середину именно по контрасту.
  double? under(Rect rect) {
    final log = _log;
    if (log == null || _area.isEmpty) return null;
    final r = rect.intersect(_area);
    if (r.width <= 0 || r.height <= 0) return null;
    final sx = _w / _area.width, sy = _h / _area.height;
    final x0 = ((r.left - _area.left) * sx).floor().clamp(0, _w - 1);
    final x1 = ((r.right - _area.left) * sx).ceil().clamp(x0 + 1, _w);
    final y0 = ((r.top - _area.top) * sy).floor().clamp(0, _h - 1);
    final y1 = ((r.bottom - _area.top) * sy).ceil().clamp(y0 + 1, _h);
    var sum = 0.0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        sum += log[y * _w + x];
      }
    }
    return math.exp(sum / ((x1 - x0) * (y1 - y0))) - 0.05;
  }
}

/// Оборачивает всё, что видно сквозь стекло (фон, холст), но не само стекло.
///
/// Снимок делается после перерисовки [child], не чаще [interval] и не больше
/// одного одновременно. Содержимое [child] под собственным RepaintBoundary
/// снимок не запускает (но в него попадает).
class AdaptiveBackdrop extends StatefulWidget {
  const AdaptiveBackdrop({
    super.key,
    required this.child,
    this.interval = const Duration(milliseconds: 100),
  });

  final Widget child;
  final Duration interval;

  @override
  State<AdaptiveBackdrop> createState() => _AdaptiveBackdropState();
}

class _AdaptiveBackdropState extends State<AdaptiveBackdrop> {
  final _key = GlobalKey();
  Timer? _pause;
  bool _queued = false, _busy = false, _dirty = false;

  void _onPaint() {
    if (_busy || _pause != null) {
      _dirty = true;
    } else {
      _queue();
    }
  }

  void _queue() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _queued = false;
        if (mounted) _sample();
      })
      ..ensureVisualUpdate();
  }

  Future<void> _sample() async {
    final box = _key.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) {
      return;
    }
    _busy = true;
    _dirty = false;
    final area = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    ui.Image? image;
    try {
      image = await box.toImage(pixelRatio: 1 / BackdropLuminance.cell);
      final data = await image.toByteData();
      if (mounted && data != null) {
        BackdropLuminance.instance._set(
          this,
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          image.width,
          image.height,
          area,
        );
      }
    } catch (_) {
      // снимок не удался (окно свёрнуто, контекст потерян): остаются
      // прежние цвета, следующая перерисовка попробует снова
    } finally {
      image?.dispose();
      _busy = false;
    }
    if (!mounted) return;
    _pause = Timer(widget.interval, () {
      _pause = null;
      if (_dirty) _queue();
    });
  }

  @override
  void dispose() {
    _pause?.cancel();
    // дерево сейчас заблокировано: слушатели перестроятся после кадра
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => BackdropLuminance.instance._clear(this),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _PaintBoundary(key: _key, onPaint: _onPaint, child: widget.child);
}

class _PaintBoundary extends SingleChildRenderObjectWidget {
  const _PaintBoundary({super.key, required this.onPaint, super.child});
  final VoidCallback onPaint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaintBoundary(onPaint);

  @override
  void updateRenderObject(BuildContext context, _RenderPaintBoundary r) =>
      r.onPaint = onPaint;
}

class _RenderPaintBoundary extends RenderRepaintBoundary {
  _RenderPaintBoundary(this.onPaint);
  VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPaint();
  }
}

/// Стекло, на котором лежат надписи: его заливка тоже влияет на контраст.
/// Ставит [GlassCard].
class GlassSurface extends InheritedWidget {
  const GlassSurface({
    super.key,
    required this.fill,
    this.dark,
    required super.child,
  });
  final Color fill;

  /// Линза под этим стеклом приглушает светлое (true) или осветляет тёмное
  /// (false); null — линзы нет.
  final bool? dark;

  static Color? fillOf(BuildContext context) => of(context)?.fill;

  static GlassSurface? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassSurface>();

  @override
  bool updateShouldNotify(GlassSurface old) =>
      old.fill != fill || old.dark != dark;
}

/// Даёт [builder] палитру, которая читается на том, что сейчас под этим
/// виджетом: над светлым фоном — светлую (светлое стекло, тёмный текст),
/// над тёмным — тёмную. Переключается всё вместе, как мелкие элементы
/// Liquid Glass в iOS; крупным (карточкам, меню, диалогам) это не нужно:
/// на большой площади переключение отвлекает. Цвет меняется плавно; запас у порога
/// (гистерезис) не даёт надписи мигать, пока холст двигается.
class AdaptiveInk extends StatefulWidget {
  const AdaptiveInk({super.key, this.fill, required this.builder});

  /// Собственная полупрозрачная заливка элемента поверх карточки — в цветах
  /// темы, не переключённая: иначе решение зависело бы само от себя.
  final Color? fill;
  final Widget Function(BuildContext context, GlassPalette palette) builder;

  /// Чернила для фона с яркостью [luminance]: true — тёмные. [current] —
  /// какие сейчас: у самого порога они остаются.
  ///
  /// Порог — [GlassParam.inkThreshold], видимая яркость в процентах.
  /// Начальный подобран по рендеру и сдвинут к светлому тексту: расчётная
  /// яркость выше видимой примерно на треть (тень внизу кнопки и карточки не
  /// учтена), а на средних тонах белый читается легче, чем обещает формула
  /// WCAG.
  static bool darkInkFor(double luminance, {required bool current}) {
    final at = GlassParam.inkThreshold.value / 100;
    // на краях слайдера вид один и тот же всегда
    if (at <= 0) return true;
    if (at >= 1) return false;
    final gain =
        math.log(luminance + 0.05) - math.log(math.pow(at, 2.2) + 0.05);
    return gain > (current ? -_margin : _margin);
  }

  static const _margin = 0.15;

  @override
  State<AdaptiveInk> createState() => _AdaptiveInkState();
}

class _AdaptiveInkState extends State<AdaptiveInk>
    with SingleTickerProviderStateMixin {
  /// 0 — цвета палитры, 1 — противоположные.
  late final AnimationController _flip = AnimationController(
    vsync: this,
    duration: Motion.standard,
  );
  bool? _dark;
  bool _queued = false;
  Color? _surface;
  bool? _surfaceDark;
  GlassPalette? _palette;
  ScrollPosition? _scroll;

  @override
  void initState() {
    super.initState();
    BackdropLuminance.instance.addListener(_check);
    GlassTuning.instance.addListener(_check);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = GlassSurface.of(context);
    _surface = on?.fill;
    _surfaceDark = on?.dark;
    final p = GlassScope.paletteOf(context);
    if (_palette?.isDark != p.isDark) {
      // сменилась тема: «свои» чернила другие, решаем заново
      _dark = null;
      _flip.value = 0;
    }
    _palette = p;
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_queue);
      _scroll = scroll?..addListener(_queue);
    }
  }

  @override
  void dispose() {
    BackdropLuminance.instance.removeListener(_check);
    GlassTuning.instance.removeListener(_check);
    _scroll?.removeListener(_queue);
    _flip.dispose();
    super.dispose();
  }

  void _queue() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      _check();
    });
  }

  void _check() {
    if (!mounted) return;
    final p = _palette;
    final box = context.findRenderObject();
    if (p == null || box is! RenderBox || !box.attached || !box.hasSize) {
      return;
    }
    final surface = _surface;
    var rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    // под карточкой фон размыт: соседние пиксели тоже светят сквозь неё
    if (surface != null) rect = rect.inflate(10);
    final under = BackdropLuminance.instance.under(rect);
    final own = !p.isDark;
    if (under == null) {
      if (_dark != null) _turn(own, own, first: false);
      _dark = null;
      return;
    }
    var v = math.pow(under.clamp(0.0, 1.0), 1 / 2.2).toDouble();
    if (_surfaceDark != null && LiquidGlassShader.canRun) {
      // то же, что делает с фоном линза панели
      v = _surfaceDark!
          ? v * (1 - GlassParam.toneDark.value * v)
          : v + (1 - v) * (1 - v) * GlassParam.toneLight.value;
    }
    for (final fill in [surface, widget.fill]) {
      if (fill == null) continue;
      final f = math.pow(fill.computeLuminance(), 1 / 2.2).toDouble();
      v += (f - v) * fill.a;
    }
    final dark = AdaptiveInk.darkInkFor(
      math.pow(v, 2.2).toDouble(),
      current: _dark ?? own,
    );
    if (dark == _dark) return;
    _turn(dark, own, first: _dark == null);
    _dark = dark;
  }

  void _turn(bool dark, bool own, {required bool first}) {
    final to = dark == own ? 0.0 : 1.0;
    if (first || MediaQuery.disableAnimationsOf(context)) {
      _flip.value = to;
    } else {
      _flip.animateTo(
        to,
        duration: Duration(
          milliseconds: (GlassParam.inkFade.value * 1000).round(),
        ),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) => _PaintProbe(
    onPaint: _queue,
    child: AnimatedBuilder(
      animation: _flip,
      builder: (context, _) {
        final p = GlassScope.paletteOf(context);
        final t = _flip.value;
        if (t == 0) return widget.builder(context, p);
        final base = p.isDark ? GlassPalette.light : GlassPalette.dark;
        final other = p.isOverlay ? base.overlay() : base;
        // акцент и свечение — цвета приложения, они не переключаются
        return widget.builder(
          context,
          p
              .lerp(other, t)
              .copyWith(
                accent: p.accent,
                activeFill: p.activeFill,
                glow: p.glow,
              ),
        );
      },
    ),
  );
}

/// Элемент перерисован — возможно, на новом месте (док раскрылся).
class _PaintProbe extends SingleChildRenderObjectWidget {
  const _PaintProbe({required this.onPaint, super.child});
  final VoidCallback onPaint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaintProbe(onPaint);

  @override
  void updateRenderObject(BuildContext context, _RenderPaintProbe r) =>
      r.onPaint = onPaint;
}

class _RenderPaintProbe extends RenderProxyBox {
  _RenderPaintProbe(this.onPaint);
  VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPaint();
  }
}
