import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'edge_melt.dart' show MeltHost;
import 'glass_light.dart';
import 'glass_tuning.dart';
import 'liquid_glass.dart';

/// Из чего сделано стекло: от этого зависят прозрачность заливки, ширина
/// края линзы и размытие. Числа — в [GlassTuning].
enum GlassMaterial {
  /// Кнопка, поле, плитка.
  button,

  /// Цветная кнопка: главная или выбранная.
  tinted,

  /// Красная кнопка разрушительного действия.
  danger,

  /// Панель.
  card,

  /// Диалог или меню: размытие и заливка сильнее, текст важнее вида.
  dialog,

  /// Панель настроек поверх изображения: почти прозрачная.
  clear,

  /// Заливка ровно та, что передана.
  raw;

  bool get isLarge => this == card || this == dialog || this == clear;

  double? alpha({required bool dark}) => switch (this) {
    button =>
      dark ? GlassParam.fillButtonDark.value : GlassParam.fillButtonLight.value,
    tinted => GlassParam.fillColor.value,
    danger => GlassParam.fillDanger.value,
    card =>
      dark ? GlassParam.fillCardDark.value : GlassParam.fillCardLight.value,
    dialog => GlassParam.fillDialog.value,
    clear => GlassParam.fillClear.value,
    raw => null,
  };

  /// [color] с прозрачностью этого материала.
  Color fill(Color color, {required bool dark}) {
    final a = alpha(dark: dark);
    return a == null ? color : tone(color).withValues(alpha: a);
  }

  /// [color] с насыщенностью и яркостью, настроенными для цветных и красных
  /// кнопок; у остальных материалов — он сам.
  Color tone(Color color) {
    final (saturation, brightness) = switch (this) {
      tinted => (GlassParam.colorSaturation, GlassParam.colorBrightness),
      danger => (GlassParam.dangerSaturation, GlassParam.dangerBrightness),
      _ => (null, null),
    };
    final s = saturation?.value ?? 1, b = brightness?.value ?? 1;
    if (s == 1 && b == 1) return color;
    final luma = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
    final c = [
      for (final v in [color.r, color.g, color.b])
        (luma + (v - luma) * s).clamp(0.0, 1.0),
    ];
    // ярче — сначала в том же тоне, а когда канал полон, светлее
    final top = c.reduce(math.max);
    final gain = top <= 0 ? 1.0 : math.min(b, math.max(1.0, 1 / top));
    final white = gain <= 0 ? 0.0 : ((b / gain - 1) * 0.5).clamp(0.0, 1.0);
    final [r, g, l] = [
      for (final v in c) ui.lerpDouble(v * gain, 1, white)!.clamp(0.0, 1.0),
    ];
    return Color.from(alpha: color.a, red: r, green: g, blue: l);
  }

  /// Размытие под элементом; [large] — насколько он крупный ([sizeOf]).
  double blurFor(double large) => switch (this) {
    // размер ни при чём: в меню из одной строки текст тоже должен читаться
    dialog => GlassParam.blurDialog.value,
    card => _between(GlassParam.blurButton, GlassParam.blurCard, large),
    clear => _between(GlassParam.blurButton, GlassParam.blurClear, large),
    _ => GlassParam.blurButton.value,
  };

  static double _between(GlassParam small, GlassParam big, double t) =>
      ui.lerpDouble(small.value, big.value, t)!;

  /// Крупное стекло толще мелкого: шире линза, сильнее размытие, глубже
  /// тень. 0 — размер кнопки, 1 — панели, между ними плавно; решает короткая
  /// сторона, а не то, какой это виджет.
  static double sizeOf(Size size) {
    final a = GlassParam.sizeSmall.value;
    final b = math.max(a + 1, GlassParam.sizeLarge.value);
    return ((size.shortestSide - a) / (b - a)).clamp(0.0, 1.0);
  }
}

/// Общий снимок фона для соседних элементов: линзы берут его один раз за
/// кадр, а не каждая свой. Каждый новый снимок — копия всего экрана, на
/// телефоне это самая дорогая часть кадра. Элементы группы не видят друг
/// друга; панель ([GlassCard]) сама заводит группу для того, что на ней лежит.
class LensGroup extends StatefulWidget {
  const LensGroup({
    super.key,
    this.onlyIfNone = false,
    this.floor = false,
    required this.child,
  });

  /// Не заводить новую, если группа уже есть.
  final bool onlyIfNone;

  /// Группа всего экрана: её снимок берут и панели, так что стекло всего
  /// интерфейса обходится одним снимком. Он делается там, где стоит
  /// [LensFloor]. То, что ложится поверх другого стекла (выезжающая панель,
  /// чат), оборачивается в обычную [LensGroup].
  final bool floor;
  final Widget child;

  @override
  State<LensGroup> createState() => _LensGroupState();
}

// свои номера, вдали от тех, что раздаёт BackdropKey
int _nextId = 1 << 24;

class _LensGroupState extends State<LensGroup> {
  final int _id = _nextId++;

  @override
  Widget build(BuildContext context) =>
      widget.onlyIfNone && _LensScope.of(context) != null
      ? widget.child
      : _LensScope(id: _id, floor: widget.floor, child: widget.child);
}

/// [LensGroup] для части интерфейса, внутри которой элементы не перекрывают
/// друг друга: если выше есть группа экрана, берётся она.
class LensPart extends StatelessWidget {
  const LensPart({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _LensScope.of(context)?.floor ?? false ? child : LensGroup(child: child);
}

/// Здесь делается снимок для [LensGroup.floor]: сразу над холстом, под всем
/// стеклом. Без этого его сделал бы первый элемент, а он может быть внутри
/// слоя с прозрачностью, где холста не видно.
class LensFloor extends StatelessWidget {
  const LensFloor({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GlassTuning.instance,
    builder: (context, _) {
      final scope = _LensScope.of(context);
      return scope == null ||
              !scope.floor ||
              GlassParam.shareBackdrop.value < 0.5 ||
              !LiquidGlassShader.isSupported
          ? const SizedBox.shrink()
          : SizedBox.square(dimension: 1, child: _FloorBox(scope.id));
    },
  );
}

class _FloorBox extends LeafRenderObjectWidget {
  const _FloorBox(this.id);
  final int id;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFloor(id);

  @override
  void updateRenderObject(BuildContext context, _RenderFloor r) {
    if (r.id == id) return;
    r
      ..id = id
      ..markNeedsPaint();
  }
}

class _RenderFloor extends RenderBox {
  _RenderFloor(this.id);
  int id;
  final _clip = LayerHandle<ClipRectLayer>();
  final _blur = LayerHandle<_BlurLayer>();

  @override
  bool get sizedByParent => true;
  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.smallest;
  @override
  bool get isRepaintBoundary => true;
  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final blur = (_blur.layer ??= _BlurLayer())
      ..sigma = 0.1
      ..backdropId = id;
    _clip.layer = context.pushClipRect(
      true,
      offset,
      Offset.zero & size,
      (ctx, o) => ctx.pushLayer(blur, (_, _) {}, o),
      oldLayer: _clip.layer,
    );
  }

  @override
  void dispose() {
    _clip.layer = null;
    _blur.layer = null;
    super.dispose();
  }
}

/// Снимок фона, сделанный в этом кадре.
class _Shot {
  _Shot(this.engineId, this.at, {this.blur = 0, this.full = false});

  /// Номер снимка для движка.
  final int engineId;

  /// Сколько снимков уже было, когда его сделали.
  final int at;

  /// Размытие панели, которого в снимке нет.
  final double blur;

  /// Снимок сделан позже панели: её заливка в нём уже есть.
  final bool full;
}

/// Учёт снимков кадра, в порядке рисования. Impeller рисует на двух
/// поверхностях по очереди, и следующий же снимок может затереть общий
/// прежний, поэтому после него группе нужен новый.
abstract final class _Shots {
  static final _byId = <int, _Shot>{};
  static final _times = <int, int>{};
  static int _count = 0;
  static bool _queued = false;

  /// Сколько снимков было в последнем кадре.
  static int last = 0;

  static void _touch() {
    if (_queued) return;
    _queued = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      last = _count;
      _queued = false;
      _count = 0;
      _byId.clear();
      _times.clear();
    });
  }

  /// Снимок, которым никто больше не воспользуется.
  static void single() {
    _touch();
    _count++;
  }

  static _Shot take(int id) {
    _touch();
    final old = _byId[id];
    if (old != null && old.at == _count) return old;
    final n = _times[id] = (_times[id] ?? -1) + 1;
    return _byId[id] = _Shot(id + (n << 32), ++_count, full: old != null);
  }

  /// Тому, что лежит на панели [id], достаётся снимок [shot].
  static void lend(int id, _Shot shot, double blur) =>
      _byId[id] = _Shot(shot.engineId, shot.at, blur: blur);
}

class _LensScope extends InheritedWidget {
  const _LensScope({
    required this.id,
    this.floor = false,
    this.under = const Color(0x00000000),
    this.underDark = true,
    required super.child,
  });
  final int id;
  final bool floor;

  /// Заливка панели, на которой лежит группа. Снимок сделан до неё, поэтому
  /// линза элемента добавляет её сама.
  final Color under;
  final bool underDark;

  static _LensScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LensScope>();

  @override
  bool updateShouldNotify(_LensScope old) =>
      old.id != id ||
      old.floor != floor ||
      old.under != under ||
      old.underDark != underDark;
}

/// Скруглённый прямоугольник из двух цветов, в координатах стекла над ним:
/// слева от [split] — [left], справа — [right].
typedef GlassUnderlay = ({
  Rect rect,
  double radius,
  double split,
  Color left,
  Color right,
});

/// Вид поверхности; при смене плавно переходит от одного к другому.
@immutable
class _Look {
  const _Look(this.fill, this.rim, this.glint, this.halo, this.shadow);
  final Color fill, rim, glint, halo, shadow;

  _Look faded(double k) {
    if (k == 1) return this;
    Color f(Color c) => c.withValues(alpha: c.a * k);
    return _Look(f(fill), f(rim), f(glint), f(halo), f(shadow));
  }

  static _Look lerp(_Look a, _Look b, double t) => _Look(
    Color.lerp(a.fill, b.fill, t)!,
    Color.lerp(a.rim, b.rim, t)!,
    Color.lerp(a.glint, b.glint, t)!,
    Color.lerp(a.halo, b.halo, t)!,
    Color.lerp(a.shadow, b.shadow, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is _Look &&
      other.fill == fill &&
      other.rim == rim &&
      other.glint == glint &&
      other.halo == halo &&
      other.shadow == shadow;

  @override
  int get hashCode => Object.hash(fill, rim, glint, halo, shadow);
}

class _LookTween extends Tween<_Look> {
  _LookTween(_Look end) : super(end: end);

  @override
  _Look lerp(double t) =>
      t == 0 ? begin! : (t == 1 ? end! : _Look.lerp(begin!, end!, t));
}

/// Поверхность жидкого стекла — то, из чего сделаны все элементы
/// библиотеки: линза у краёв, полупрозрачная заливка, блики по контуру,
/// свечение от касания, тень и ореол. Всё это строится по одной форме:
/// внутри [EdgeMelt] она становится каплей, сливающейся со стенкой, и
/// вместе с ней деформируются и линза, и блики.
///
/// Линза работает на Impeller; на остальных рендерерах остаётся размытие.
class LiquidSurface extends StatefulWidget {
  const LiquidSurface({
    super.key,
    required this.child,
    required this.radius,
    required this.color,
    required this.dark,
    this.material = GlassMaterial.button,
    this.rim,
    this.rimWidth,
    this.halo,
    this.haloBlur = 16,
    this.shadow,
    this.shadowBlur,
    this.shadowOffset,
    this.opacity = 1,
    this.presence = 1,
    this.glint = 1,
    this.lens = true,
    this.underlay,
    this.blur,
    this.floating,
    this.plain = false,
    this.melts = true,
    this.duration = const Duration(milliseconds: 180),
  });

  final Widget child;
  final double radius;

  /// Цвет стекла; прозрачность задаёт [material].
  final Color color;
  final bool dark;
  final GlassMaterial material;

  /// Контур там, где нет блика; по умолчанию едва заметный.
  final Color? rim;

  /// Толщина кромки; по умолчанию [GlassParam.glintWidth].
  final double? rimWidth;

  /// Цветной ореол вокруг (выбранная кнопка).
  final Color? halo;
  final double haloBlur;
  final Color? shadow;

  /// По умолчанию — от размера элемента.
  final double? shadowBlur, shadowOffset;

  /// Ослабляет заливку и блики: невыбранная плоская кнопка, выключенная.
  final double opacity;

  /// Сколько стекла уже есть: при 0 от него не видно ничего, даже искажения,
  /// содержимое остаётся. Для стекла, которое появляется вместе с движением.
  final double presence;

  /// Множитель непрозрачности бликов.
  final double glint;
  final bool lens;

  /// Нарисованное под этим стеклом после общего снимка фона: без подсказки
  /// линза его не увидит (дорожка под кругом слайдера).
  final GlassUnderlay? underlay;

  /// Размытие под стеклом; по умолчанию — от [material] и размера.
  final double? blur;

  /// Размывать ли фон там, где линзы нет (не Impeller). По умолчанию только
  /// у панелей: под кнопкой на панели фон уже размыт.
  final bool? floating;

  /// Лёгкий режим: ровная заливка и рамка, без шейдеров.
  final bool plain;

  /// Сливаться с краем прокрутки ([EdgeMelt], [MeltEdges]). false — для
  /// кромки, наложенной на чужое содержимое.
  final bool melts;
  final Duration duration;

  @override
  State<LiquidSurface> createState() => _LiquidSurfaceState();
}

class _LiquidSurfaceState extends State<LiquidSurface> {
  final int _ownId = _nextId++;
  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  static Future<void> _load() async {
    for (final key in const [
      'packages/glass_ui/shaders/glass_material.frag',
      'shaders/glass_material.frag',
    ]) {
      try {
        _program = await ui.FragmentProgram.fromAsset(key);
        return;
      } catch (_) {
        continue; // другой ключ; не нашли ни одного — ровная рамка
      }
    }
  }

  @override
  void initState() {
    super.initState();
    GlassTuning.instance.addListener(_changed);
    if (_program == null) (_loading ??= _load()).then((_) => _changed());
    if (!LiquidGlassShader.isReady) {
      LiquidGlassShader.initialize().then((_) => _changed());
    }
  }

  @override
  void dispose() {
    GlassTuning.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final presence = w.presence.clamp(0.0, 1.0);
    final lens = w.lens && !w.plain && presence > 0 && LiquidGlassShader.canRun;
    var fill = w.material.fill(w.color, dark: w.dark);
    if (!lens && w.material == GlassMaterial.dialog && !w.plain) {
      // без линзы фон под текстом не выравнивается по яркости
      fill = fill.withValues(alpha: math.max(fill.a, 0.82));
    }
    fill = fill.withValues(alpha: fill.a * w.opacity);
    final rim =
        w.rim ?? (w.dark ? const Color(0x1FFFFFFF) : const Color(0x2E0E1B2E));
    final glint = w.plain
        ? 0.0
        : (w.dark ? GlassParam.glintDark : GlassParam.glintLight).value *
              w.glint *
              w.opacity;
    final shadow = w.shadow ?? const Color(0x00000000);
    final look = _Look(
      fill,
      rim.withValues(alpha: rim.a * w.opacity),
      Color.from(alpha: glint.clamp(0.0, 1.0), red: 1, green: 1, blue: 1),
      w.halo == null
          ? const Color(0x00000000)
          : w.material
                .tone(w.halo!)
                .withValues(alpha: w.halo!.a * GlassParam.halo.value),
      shadow.withValues(
        alpha: (shadow.a * GlassParam.shadow.value).clamp(0.0, 1.0),
      ),
    );
    final share = GlassParam.shareBackdrop.value >= 0.5;
    final large = w.material.isLarge;
    final outer = _LensScope.of(context);
    // панель берёт снимок экрана или панели под ней, иначе делает свой
    final scope =
        large && !(outer?.floor ?? false) && (outer?.under.a ?? 0) == 0
        ? null
        : outer;
    // на панели фон уже размыт
    final onPanel = scope != null && scope.under.a > 0;
    final content = large && lens && share
        ? _LensScope(
            id: onPanel ? scope.id : _ownId,
            under: onPanel ? Color.alphaBlend(fill, scope.under) : fill,
            underDark: w.dark,
            child: w.child,
          )
        : w.child;
    return TweenAnimationBuilder<_Look>(
      duration: still ? Duration.zero : w.duration,
      curve: Curves.easeOut,
      tween: _LookTween(look),
      child: content,
      builder: (context, look, child) => _SurfaceBox(
        spec: _Spec(
          // без плавности: она уже есть в том движении, с которым стекло растёт
          look: look.faded(presence),
          radius: w.radius,
          rimWidth: w.rimWidth ?? GlassParam.glintWidth.value,
          material: w.material,
          dark: w.dark,
          haloBlur: w.haloBlur,
          shadowBlur: w.shadowBlur,
          shadowOffset: w.shadowOffset,
          blur: w.blur,
          onPanel: onPanel && share,
          // цветному стеклу и панелям — тон; мелкое само меняет светлоту
          tone: (w.material.isLarge ? 1 : 0.5) * presence,
          presence: presence,
          lens: lens,
          blurOnly:
              w.lens &&
              !w.plain &&
              presence > 0 &&
              !LiquidGlassShader.canRun &&
              w.blur != 0 &&
              (w.floating ?? w.material.isLarge),
          plain: w.plain,
          melts: w.melts,
          still: still,
          pixel: 1 / (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1),
          backdropId: share ? scope?.id : null,
          ownId: share && large && !onPanel ? _ownId : null,
          underlay: w.underlay,
          under: share && scope != null ? scope.under : const Color(0x00000000),
          underDark: scope?.underDark ?? true,
          tuning: GlassTuning.instance.revision,
        ),
        program: w.plain ? null : _program,
        route: ModalRoute.of(context),
        child: child,
      ),
    );
  }
}

@immutable
class _Spec {
  const _Spec({
    required this.look,
    required this.radius,
    required this.rimWidth,
    required this.material,
    required this.dark,
    required this.haloBlur,
    required this.shadowBlur,
    required this.shadowOffset,
    required this.blur,
    required this.onPanel,
    required this.tone,
    required this.presence,
    required this.lens,
    required this.blurOnly,
    required this.plain,
    required this.melts,
    required this.still,
    required this.pixel,
    required this.backdropId,
    required this.ownId,
    required this.under,
    required this.underDark,
    required this.underlay,
    required this.tuning,
  });

  final _Look look;
  final GlassMaterial material;
  final double radius, rimWidth, haloBlur, tone, presence, pixel;

  /// null — от размера элемента.
  final double? shadowBlur, shadowOffset, blur;
  final bool dark, lens, blurOnly, plain, melts, still;

  /// Лежит на панели и берёт её снимок.
  final bool onPanel;
  final int? backdropId, ownId;
  final Color under;
  final bool underDark;
  final GlassUnderlay? underlay;
  final int tuning;

  /// Размытие шире этого — отдельным фильтром, а не в шейдере линзы.
  static const double softLimit = 3;

  List<Object?> get _all => [
    look,
    radius,
    rimWidth,
    material,
    dark,
    haloBlur,
    shadowBlur,
    shadowOffset, //
    blur,
    onPanel,
    tone,
    presence,
    lens,
    blurOnly,
    plain,
    melts,
    still,
    pixel,
    backdropId,
    ownId,
    under,
    underDark,
    underlay,
    tuning,
  ];

  @override
  bool operator ==(Object other) =>
      other is _Spec && listEquals(other._all, _all);

  @override
  int get hashCode => Object.hashAll(_all);
}

class _SurfaceBox extends SingleChildRenderObjectWidget {
  const _SurfaceBox({
    required this.spec,
    required this.program,
    required this.route,
    super.child,
  });

  final _Spec spec;
  final ui.FragmentProgram? program;
  final Object? route;

  @override
  RenderLiquidSurface createRenderObject(BuildContext context) =>
      RenderLiquidSurface._(spec, program, route);

  @override
  void updateRenderObject(BuildContext context, RenderLiquidSurface r) {
    r
      .._spec = spec
      .._program = program
      ..route = route;
  }
}

/// Форма поверхности сейчас, в её собственных координатах.
typedef GlassShape = ({
  Rect rect,
  double radius,

  /// Конец контейнера, с которым сливается капля: −1 слева, 1 справа,
  /// 0 — целый элемент.
  double side,

  /// Контейнер и его скругление, ширина перехода к стенке.
  Rect wall,
  double wallRadius,
  double blend,

  /// Слияние: 0 — целый элемент, 1 — ушёл в стенку.
  double melt,

  /// Сливается с верхним или нижним краем, а не с левым или правым.
  bool vertical,
});

class RenderLiquidSurface extends RenderProxyBox {
  /// Снимков фона в последнем кадре.
  @visibleForTesting
  static int get debugSnapshots => _Shots.last;

  RenderLiquidSurface._(this._look, ui.FragmentProgram? program, this.route) {
    _program = program;
  }

  _Spec _look;
  set _spec(_Spec v) {
    if (v == _look) return;
    final was = _look.lens || _look.blurOnly;
    _look = v;
    if (was != (v.lens || v.blurOnly)) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  ui.FragmentProgram? _source;
  ui.FragmentShader? _shader;
  set _program(ui.FragmentProgram? v) {
    if (v == _source) return;
    _source = v;
    _shader?.dispose();
    _shader = v?.fragmentShader();
    if (attached) markNeedsPaint();
  }

  Object? route;
  MeltHost? _melt;
  double _glowNow = 0;
  final _lens = LayerHandle<_LensLayer>();
  final _clip = LayerHandle<ClipRectLayer>();
  final _clipR = LayerHandle<ClipRRectLayer>();
  final _blur = LayerHandle<_BlurLayer>();
  final _fade = LayerHandle<OpacityLayer>();

  double get radius => _look.radius;

  double get _large => GlassMaterial.sizeOf(size);
  double get _bevel => ui.lerpDouble(
    GlassParam.lensBevel.value,
    GlassParam.lensBevelLarge.value,
    _large,
  )!;
  double get _blurNow =>
      (_look.blur ?? _look.material.blurFor(_large)) * _look.presence;
  double get _shadowBlur => _look.shadowBlur ?? 10 + 14 * _large;
  double get _shadowOffset => _look.shadowOffset ?? 2 + 4 * _large;

  /// Отдельный фильтр — это ещё один снимок, поэтому на панели, где фон уже
  /// размыт, его нет.
  bool _isWide(double blur) => blur > _Spec.softLimit && !_look.onPanel;

  /// Ширина линзы, размытие и тень сейчас.
  @visibleForTesting
  ({double bevel, double blur, double shadow}) get debugDepth =>
      (bevel: _bevel, blur: _blurNow, shadow: _shadowBlur);

  /// Ореол сейчас (0 — нет).
  @visibleForTesting
  double get debugHalo => _look.look.halo.a;

  /// Заливка сейчас.
  @visibleForTesting
  Color get debugFill => _look.look.fill;

  @visibleForTesting
  GlassShape get debugShape => _shape;

  /// Свой слой: блики и свечение не перерисовывают соседей.
  @override
  bool get isRepaintBoundary => true;

  @override
  bool get alwaysNeedsCompositing =>
      child != null && (_look.lens || _look.blurOnly);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_look.melts) {
      for (RenderObject? n = parent; n != null; n = n.parent) {
        // на другом стекле: сливается оно, вместе со всем, что на нём
        if (n is RenderLiquidSurface && n._look.melts) break;
        if (n case final MeltHost host) {
          _melt = host..surfaceAttached(this);
          break;
        }
      }
    }
    GlassLight.instance.tilt.addListener(_onTilt);
    GlassLight.instance.glow.addListener(_onGlow);
  }

  @override
  void detach() {
    _melt?.surfaceDetached(this);
    _melt = null;
    GlassLight.instance.tilt.removeListener(_onTilt);
    GlassLight.instance.glow.removeListener(_onGlow);
    super.detach();
  }

  @override
  void dispose() {
    _lens.layer = null;
    _clip.layer = null;
    _clipR.layer = null;
    _blur.layer = null;
    _fade.layer = null;
    _shader?.dispose();
    super.dispose();
  }

  void _onTilt() {
    if (!_look.still && !_look.plain) markNeedsPaint();
  }

  /// Насколько касание сейчас светит на это стекло.
  double _glowFor() {
    final g = GlassLight.instance.glow;
    if (!g.isLit || _look.still || _look.plain || g.route != route) return 0;
    if (!hasSize) return 0;
    final mine = identical(g.owner, this);
    if (!mine) {
      final at = globalToLocal(g.point);
      if (!(Offset.zero & size).inflate(g.sigma * 3).contains(at)) return 0;
    }
    return GlassParam.glowStrength.value *
        g.strength *
        (mine ? 1 : GlassParam.glowNeighbours.value);
  }

  void _onGlow() {
    final now = _glowFor();
    if (now == 0 && _glowNow == 0) return;
    markNeedsPaint();
  }

  GlassShape get _shape {
    final m = _melt?.dropFor(this);
    if (m != null) return m;
    return (
      rect: Offset.zero & size,
      radius: _look.radius,
      side: 0,
      wall: Rect.zero,
      wallRadius: 0,
      blend: 0,
      melt: 0,
      vertical: false,
    );
  }

  /// Сколько своего материала осталось у капли: дальше она — часть стенки.
  static double _keep(GlassShape s) {
    final x = ((s.melt - 0.3) / 0.7).clamp(0.0, 1.0);
    return 1 - x * x * (3 - 2 * x);
  }

  @override
  bool hitTestSelf(Offset position) => RRect.fromRectAndRadius(
    Offset.zero & size,
    Radius.circular(math.min(_look.radius, size.shortestSide / 2)),
  ).contains(position);

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent && !_look.plain && !_look.still) {
      GlassLight.instance.glow.press(event, this, route);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final s = _shape;
    _glowNow = _glowFor();
    if (size.isEmpty || s.melt >= 1) {
      _dropLens();
      _fade.layer = null;
      return;
    }
    _paintBackdrop(context, offset, s);
    _paintMaterial(context.canvas, offset, s);
    if (s.melt == 0) {
      _fade.layer = null;
      super.paint(context, offset);
      return;
    }
    // содержимое капли сжимается к её видимой середине и гаснет
    final alpha =
        ((1 - s.melt * GlassParam.meltFade.value).clamp(0.0, 1.0) * 255)
            .round();
    if (alpha == 0) {
      _fade.layer = null;
      return;
    }
    final a = s.vertical ? s.wall.top : s.wall.left;
    final b = s.vertical ? s.wall.bottom : s.wall.right;
    final near = s.vertical ? s.rect.top : s.rect.left;
    final far = s.vertical ? s.rect.bottom : s.rect.right;
    final middle = s.side < 0 ? (a + far) / 2 : (near + b) / 2;
    final scale = 1 - s.melt;
    final c = size.center(Offset.zero);
    final at = ui.lerpDouble(
      s.vertical ? c.dy : c.dx,
      middle,
      math.min(1, s.melt * 3),
    )!;
    final to = s.vertical ? Offset(c.dx, at) : Offset(at, c.dy);
    _fade.layer = context.pushOpacity(
      offset,
      alpha,
      (ctx, o) => ctx.pushTransform(
        needsCompositing,
        o,
        Matrix4.translationValues(to.dx, to.dy, 0)
          ..multiply(Matrix4.diagonal3Values(scale, scale, 1))
          ..multiply(Matrix4.translationValues(-c.dx, -c.dy, 0)),
        (ctx, o) => ctx.paintChild(child!, o),
      ),
      oldLayer: _fade.layer,
    );
  }

  void _dropLens() {
    _lens.layer = null;
    _clip.layer = null;
    _clipR.layer = null;
    _blur.layer = null;
  }

  /// Место, где рисуется форма: прямоугольник и растёкшееся по стенке.
  Rect _bounds(GlassShape s) {
    var r = s.rect;
    if (s.side != 0) {
      r = r.inflate(s.blend).intersect(s.wall);
    }
    return r;
  }

  void _paintBackdrop(PaintingContext context, Offset offset, GlassShape s) {
    final sigma = _blurNow;
    final wide = _isWide(sigma);
    if (_look.blurOnly || (_look.lens && wide)) {
      final r = math.min(s.radius, s.rect.shortestSide / 2);
      final blur = (_blur.layer ??= _BlurLayer())
        ..sigma = sigma
        ..backdropId = _look.backdropId;
      _clipR.layer = context.pushClipRRect(
        true,
        offset,
        s.rect,
        RRect.fromRectAndRadius(s.rect, Radius.circular(r)),
        (ctx, o) => ctx.pushLayer(blur, (_, _) {}, o),
        oldLayer: _clipR.layer,
      );
    } else {
      _clipR.layer = null;
      _blur.layer = null;
    }
    if (_look.lens) {
      final layer = (_lens.layer ??= _LensLayer())
        ..spec = _look
        ..bevel = _bevel
        ..blur = wide ? 0 : sigma
        ..wide = wide
        ..keep = _keep(s)
        ..shape = s
        ..offset = offset;
      _clip.layer = context.pushClipRect(
        true,
        offset,
        _bounds(s).inflate(1),
        (ctx, o) => ctx.pushLayer(layer, (_, _) {}, o),
        oldLayer: _clip.layer,
      );
    } else {
      _clip.layer = null;
      _lens.layer = null;
    }
  }

  void _paintMaterial(Canvas canvas, Offset offset, GlassShape s) {
    final l = s.melt == 0 ? _look.look : _look.look.faded(_keep(s));
    final shader = _shader;
    if (shader == null) {
      // шейдера ещё нет или лёгкий режим
      final r = math.min(s.radius, s.rect.shortestSide / 2);
      final rr = RRect.fromRectAndRadius(
        s.rect.shift(offset),
        Radius.circular(r),
      );
      canvas.drawRRect(rr, Paint()..color = l.fill);
      if (l.rim.a > 0) {
        canvas.drawRRect(
          rr.deflate(_look.rimWidth / 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = _look.rimWidth
            ..color = l.rim,
        );
      }
      return;
    }
    final g = GlassLight.instance;
    final angle = _look.still ? GlassLight.restAngle : g.angle;
    final rect = s.rect.shift(offset);
    var i = 0;
    void f(double v) => shader.setFloat(i++, v);
    void color(Color c) {
      f(c.r);
      f(c.g);
      f(c.b);
      f(c.a);
    }

    f(rect.left);
    f(rect.top);
    f(rect.width);
    f(rect.height);
    f(s.radius);
    f(_look.pixel);
    f(math.min(_bevel, rect.shortestSide / 2));
    f(_look.rimWidth);
    final wall = s.wall.shift(offset);
    f(wall.left);
    f(wall.top);
    f(wall.width);
    f(wall.height);
    f(s.wallRadius);
    f(s.vertical ? -s.blend : s.blend);
    f(math.cos(angle));
    f(math.sin(angle));
    f(GlassParam.glintOpposite.value);
    f(GlassParam.glintFocus.value);
    color(l.fill);
    color(l.rim);
    color(l.glint);
    final volume =
        GlassParam.volume.value *
        (l.glint.a > 0 ? 1 : 0) *
        (_look.dark ? 0.6 : 1);
    f(volume);
    f(volume * (_look.dark ? 0.8 : 0.3));
    color(l.shadow);
    f(_shadowBlur);
    f(_shadowOffset);
    color(l.halo);
    f(_look.haloBlur);
    final at = _glowNow > 0
        ? globalToLocal(g.glow.point) + offset
        : Offset.zero;
    f(at.dx);
    f(at.dy);
    f(g.glow.sigma);
    f(_glowNow);
    var area = _bounds(s).shift(offset).inflate(1);
    if (l.halo.a > 0) {
      area = area.expandToInclude(rect.inflate(_look.haloBlur));
    }
    if (l.shadow.a > 0) {
      area = area.expandToInclude(
        rect.inflate(_shadowBlur).shift(Offset(0, _shadowOffset)),
      );
    }
    canvas.drawRect(area, Paint()..shader = shader);
  }
}

/// Линза: фильтр подложки, которому шейдеру нужно знать место элемента в
/// окне. Место известно только при сборке сцены, поэтому слой собирается
/// заново каждый кадр, а сам фильтр — лишь когда что-то изменилось.
class _LensLayer extends ContainerLayer {
  late _Spec spec;
  late GlassShape shape;
  double keep = 1;
  double bevel = 0, blur = 0;
  bool wide = false;
  Offset offset = Offset.zero;

  ui.FragmentShader? _shader;
  ui.ImageFilter? _filter;
  List<double>? _key;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  Matrix4 _toWindow() {
    final chain = <ContainerLayer>[];
    for (ContainerLayer? l = this; l != null; l = l.parent) {
      chain.add(l);
    }
    final m = Matrix4.identity();
    for (var i = chain.length - 1; i > 0; i--) {
      chain[i].applyTransform(chain[i - 1], m);
    }
    return m;
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    final m = _toWindow();
    final r = MatrixUtils.transformRect(m, shape.rect.shift(offset));
    final scale = shape.rect.width <= 0 ? 1.0 : r.width / shape.rect.width;
    // ширина края и сила искажения — не больше, чем помещается в элемент
    final bevel = math.min(
      this.bevel,
      math.max(1.0, shape.rect.shortestSide * 0.36),
    );
    final wall = shape.side == 0
        ? Rect.zero
        : MatrixUtils.transformRect(m, shape.wall.shift(offset));
    final dark = spec.dark;
    // Чей снимок: общий, свой с номером для тех, кто лежит на этой панели,
    // или ничей. После своего размытия — всегда новый.
    final own = spec.ownId, from = wide ? null : spec.backdropId;
    _Shot? shot;
    if (from != null) {
      shot = _Shots.take(from);
    } else if (own != null) {
      shot = _Shots.take(own);
    } else {
      _Shots.single();
    }
    if (own != null) _Shots.lend(own, shot!, blur);
    // в снимке под панелью нет её размытия и заливки: добавляет линза
    final bare = spec.onPanel && !shot!.full;
    final below = bare ? shot.blur : 0.0;
    final soft = math.min(
      math.sqrt(blur * blur + below * below),
      math.max(blur, _Spec.softLimit),
    );
    final under = bare ? spec.under : const Color(0x00000000);
    double q(double v) => (v * 8).roundToDouble() / 8;
    final key = <double>[
      q(r.left),
      q(r.top),
      q(r.width),
      q(r.height),
      q(shape.radius * scale),
      q(bevel * scale),
      q(bevel * GlassParam.lensStrength.value * scale * spec.presence),
      GlassParam.lensDispersion.value,
      q(wall.left),
      q(wall.top),
      q(wall.width),
      q(wall.height),
      q(shape.wallRadius * scale),
      q(shape.blend * scale) * (shape.vertical ? -1 : 1),
      1 + (GlassParam.lensSaturation.value - 1) * spec.presence,
      dark ? GlassParam.toneDark.value * spec.tone : 0,
      dark ? 0 : GlassParam.toneLight.value * spec.tone,
      q(soft * scale),
      under.r,
      under.g,
      under.b,
      under.a,
      GlassParam.lensSaturation.value,
      spec.underDark ? GlassParam.toneDark.value : 0,
      spec.underDark ? 0 : GlassParam.toneLight.value,
      if (spec.underlay case final u?) ...[
        for (final r in [
          MatrixUtils.transformRect(m, u.rect.shift(offset)),
        ]) ...[q(r.left), q(r.top), q(r.width), q(r.height)],
        q(u.radius * scale),
        q(MatrixUtils.transformPoint(m, Offset(u.split + offset.dx, 0)).dx),
        for (final c in [u.left, u.right]) ...[c.r, c.g, c.b, c.a],
      ] else
        for (var i = 0; i < 14; i++) 0,
      keep,
    ];
    if (_filter == null || !listEquals(key, _key)) {
      _key = key;
      final shader = LiquidGlassShader.create()!;
      for (var i = 0; i < key.length; i++) {
        shader.setFloat(i + 2, key[i]);
      }
      _filter = ui.ImageFilter.shader(shader);
      _shader?.dispose();
      _shader = shader;
    }
    engineLayer = builder.pushBackdropFilter(
      _filter!,
      oldLayer: engineLayer as ui.BackdropFilterEngineLayer?,
      backdropId: shot?.engineId,
    );
    addChildrenToScene(builder);
    builder.pop();
  }
}

/// Размытие под стеклом. Отдельно от линзы: фильтр «размытие + шейдер» в
/// Impeller считает всё окно для каждого элемента, а размытие само по себе —
/// только свой участок.
class _BlurLayer extends ContainerLayer {
  double _sigma = 0;
  ui.ImageFilter? _filter;
  set sigma(double v) {
    if (v == _sigma && _filter != null) return;
    _sigma = v;
    _filter = ui.ImageFilter.blur(sigmaX: v, sigmaY: v);
  }

  int? backdropId;

  /// Порядок снимков считается заново в каждом кадре ([_Shots]).
  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    final id = backdropId;
    if (id == null) _Shots.single();
    engineLayer = builder.pushBackdropFilter(
      _filter!,
      oldLayer: engineLayer as ui.BackdropFilterEngineLayer?,
      backdropId: id == null ? null : _Shots.take(id).engineId,
    );
    addChildrenToScene(builder);
    builder.pop();
  }
}
