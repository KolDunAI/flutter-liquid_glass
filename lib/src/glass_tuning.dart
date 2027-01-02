import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Раздел панели настройки ([GlassTuningPanel]).
enum GlassParamGroup {
  lens('Lens', 'Линза'),
  material('Transparency', 'Прозрачность'),
  glint('Glints', 'Блики'),
  glow('Touch glow', 'Свечение от касания'),
  motion('Motion', 'Движение'),
  melt('Melting into the edge', 'Слияние с краем');

  const GlassParamGroup(this.en, this.ru);
  final String en, ru;
}

/// Все числа, от которых зависит вид и движение стекла: в одном месте, чтобы
/// их можно было менять на ходу и передавать текстом ([GlassTuning]).
/// Третье число — значение по умолчанию.
enum GlassParam {
  lensBevel(
    GlassParamGroup.lens,
    'Edge width, buttons',
    'Ширина края, кнопки',
    2,
    40,
    13,
    'px',
  ),
  lensBevelLarge(
    GlassParamGroup.lens,
    'Edge width, large panels',
    'Ширина края, большие панели',
    4,
    80,
    26,
    'px',
  ),
  sizeSmall(
    GlassParamGroup.lens,
    'Counts as a button up to',
    'Размер, до которого стекло тонкое',
    20,
    100,
    40,
    'px',
  ),
  sizeLarge(
    GlassParamGroup.lens,
    'Counts as a panel from',
    'Размер, с которого стекло толстое',
    40,
    240,
    88,
    'px',
  ),
  lensStrength(
    GlassParamGroup.lens,
    'Distortion',
    'Сила искажения',
    0,
    3,
    1.1,
    '×',
  ),
  lensDispersion(
    GlassParamGroup.lens,
    'Colour fringe',
    'Радужная кайма',
    0,
    0.6,
    0.08,
  ),
  lensSaturation(
    GlassParamGroup.lens,
    'Saturation',
    'Насыщенность',
    0.5,
    2.5,
    1.35,
    '×',
  ),
  blurButton(
    GlassParamGroup.lens,
    'Blur, buttons',
    'Размытие, кнопки',
    0,
    20,
    2,
    'px',
  ),
  blurCard(
    GlassParamGroup.lens,
    'Blur, panels',
    'Размытие, панели',
    0,
    30,
    7,
    'px',
  ),
  blurClear(
    GlassParamGroup.lens,
    'Blur, clear panels',
    'Размытие, прозрачные панели',
    0,
    30,
    2,
    'px',
  ),
  blurDialog(
    GlassParamGroup.lens,
    'Blur, dialogs and menus',
    'Размытие, диалоги и меню',
    0,
    30,
    12,
    'px',
  ),
  toneDark(
    GlassParamGroup.lens,
    'Dim under dark glass',
    'Затемнение под тёмным стеклом',
    0,
    0.9,
    0.6,
  ),
  toneLight(
    GlassParamGroup.lens,
    'Lift under light glass',
    'Осветление под светлым стеклом',
    0,
    0.9,
    0.4,
  ),
  shareBackdrop(
    GlassParamGroup.lens,
    'Shared backdrop (faster), 0 or 1',
    'Общий снимок фона (быстрее), 0 или 1',
    0,
    1,
    1,
  ),

  inkThreshold(
    GlassParamGroup.material,
    'Dark below this backdrop brightness',
    'Порог затемнения: яркость фона',
    0,
    100,
    60,
    '%',
  ),
  fillButtonDark(
    GlassParamGroup.material,
    'Button fill, dark',
    'Заливка кнопок, тёмная',
    0,
    1,
    0.09,
  ),
  fillButtonLight(
    GlassParamGroup.material,
    'Button fill, light',
    'Заливка кнопок, светлая',
    0,
    1,
    0.24,
  ),
  fillCardDark(
    GlassParamGroup.material,
    'Panel fill, dark',
    'Заливка панелей, тёмная',
    0,
    1,
    0.09,
  ),
  fillCardLight(
    GlassParamGroup.material,
    'Panel fill, light',
    'Заливка панелей, светлая',
    0,
    1,
    0.3,
  ),
  fillClear(
    GlassParamGroup.material,
    'Clear panel fill',
    'Заливка прозрачных панелей',
    0,
    1,
    0.29,
  ),
  fillDialog(
    GlassParamGroup.material,
    'Dialog and menu fill',
    'Заливка диалогов и меню',
    0,
    1,
    0.58,
  ),
  fillColor(
    GlassParamGroup.material,
    'Coloured button fill',
    'Заливка цветных кнопок',
    0,
    1,
    0.48,
  ),
  fillDanger(
    GlassParamGroup.material,
    'Red button fill',
    'Заливка красных кнопок',
    0,
    1,
    0.55,
  ),
  volume(
    GlassParamGroup.material,
    'Volume at the edge',
    'Объём у края',
    0,
    1,
    0.22,
  ),
  shadow(GlassParamGroup.material, 'Shadow', 'Тень', 0, 2, 0.8, '×'),
  halo(
    GlassParamGroup.material,
    'Halo of active buttons',
    'Ореол активных кнопок',
    0,
    1,
    0.3,
  ),

  glintDark(
    GlassParamGroup.glint,
    'Opacity, dark glass',
    'Непрозрачность, тёмное стекло',
    0,
    1,
    0.42,
  ),
  glintLight(
    GlassParamGroup.glint,
    'Opacity, light glass',
    'Непрозрачность, светлое стекло',
    0,
    1,
    0.65,
  ),
  glintWidth(GlassParamGroup.glint, 'Thickness', 'Толщина', 0.3, 4, 1.1, 'px'),
  glintFocus(GlassParamGroup.glint, 'Sharpness', 'Собранность', 0.5, 8, 2.2),
  glintOpposite(
    GlassParamGroup.glint,
    'Opposite side',
    'Противоположная сторона',
    0,
    1,
    0.7,
    '×',
  ),
  glintAngle(
    GlassParamGroup.glint,
    'Light direction',
    'Направление света',
    -180,
    180,
    -130,
    '°',
  ),
  glintTilt(
    GlassParamGroup.glint,
    'Response to tilt',
    'Отклик на наклон',
    0,
    3,
    0.8,
    '×',
  ),
  glintLag(
    GlassParamGroup.glint,
    'Smoothness of tilt',
    'Плавность наклона',
    0,
    2,
    0.5,
    's',
  ),

  glowStrength(GlassParamGroup.glow, 'Brightness', 'Яркость', 0, 1, 0.22),
  glowNeighbours(
    GlassParamGroup.glow,
    'Neighbouring glass',
    'Соседнее стекло',
    0,
    1,
    0.4,
    '×',
  ),
  glowStart(
    GlassParamGroup.glow,
    'Starting radius',
    'Начальный радиус',
    4,
    120,
    18,
    'px',
  ),
  glowEnd(
    GlassParamGroup.glow,
    'Final radius',
    'Конечный радиус',
    10,
    300,
    70,
    'px',
  ),
  glowAttack(
    GlassParamGroup.glow,
    'Lights up in',
    'Загорается за',
    0.01,
    1,
    0.12,
    's',
  ),
  glowRelease(
    GlassParamGroup.glow,
    'Fades in',
    'Гаснет за',
    0.05,
    2,
    0.35,
    's',
  ),
  glowLag(
    GlassParamGroup.glow,
    'Lag behind the finger',
    'Отставание от пальца',
    0,
    0.6,
    0.09,
    's',
  ),

  pressScale(
    GlassParamGroup.motion,
    'Size of a pressed button',
    'Размер нажатой кнопки',
    1,
    1.4,
    1.1,
    '×',
  ),
  magnet(
    GlassParamGroup.motion,
    'Pull towards the finger',
    'Притяжение к пальцу',
    0,
    3,
    1,
    '×',
  ),
  magnetSpeed(
    GlassParamGroup.motion,
    'Speed of the pull',
    'Скорость притяжения',
    0.2,
    3,
    1,
    '×',
  ),

  meltStart(
    GlassParamGroup.melt,
    'Width where the shape changes, in heights',
    'Ширина, с которой меняется форма, в высотах',
    0.6,
    3,
    1,
    '×',
  ),
  meltGap(
    GlassParamGroup.melt,
    'Gap to the edge before melting',
    'Зазор до края перед слиянием',
    0,
    12,
    3,
    'px',
  ),
  meltBlend(
    GlassParamGroup.melt,
    'Spread over the wall',
    'Растекание по стенке',
    0,
    80,
    30,
    'px',
  ),
  meltFlatten(
    GlassParamGroup.melt,
    'Flattening of the drop',
    'Сплющивание капли',
    0,
    1,
    0.35,
  ),
  meltFade(
    GlassParamGroup.melt,
    'Icon fades',
    'Исчезание значка',
    0.5,
    4,
    1.5,
    '×',
  );

  const GlassParam(
    this.group,
    this.en,
    this.ru,
    this.min,
    this.max,
    this.initial, [
    this.unit = '',
  ]);

  final GlassParamGroup group;
  final String en, ru;
  final double min, max, initial;
  final String unit;

  /// Текущее значение.
  double get value => GlassTuning.instance[this];
}

/// Текущие значения [GlassParam]. Изменение сразу перерисовывает всё стекло.
///
/// Хранить их между запусками — дело приложения: [toText] при изменении,
/// [load] при старте. Панель для настройки — `GlassTuningPanel`.
class GlassTuning extends ChangeNotifier {
  GlassTuning._();
  static final GlassTuning instance = GlassTuning._();

  final List<double> _v = [for (final p in GlassParam.values) p.initial];

  /// Растёт при каждом изменении.
  int get revision => _revision;
  int _revision = 0;

  @override
  void notifyListeners() {
    _revision++;
    super.notifyListeners();
  }

  double operator [](GlassParam p) => _v[p.index];

  void operator []=(GlassParam p, double v) {
    if (!v.isFinite) return;
    final next = v.clamp(p.min, p.max).toDouble();
    if (next == _v[p.index]) return;
    _v[p.index] = next;
    notifyListeners();
  }

  bool isChanged(GlassParam p) => _v[p.index] != p.initial;
  bool get anyChanged => GlassParam.values.any(isChanged);

  void reset([GlassParam? only]) {
    for (final p in only == null ? GlassParam.values : [only]) {
      _v[p.index] = p.initial;
    }
    notifyListeners();
  }

  /// Все значения, по одному в строке (JSON): этот текст можно переслать и
  /// прочитать обратно через [load].
  ///
  /// [changedOnly] — только отличия от начальных.
  String toText({bool changedOnly = false}) {
    String n(double v) {
      final s = v.toStringAsFixed(3);
      return s.replaceFirst(RegExp(r'\.?0+$'), '');
    }

    final params = changedOnly
        ? GlassParam.values.where(isChanged)
        : GlassParam.values;
    return '{\n${params.map((p) => '  "${p.name}": ${n(this[p])}').join(',\n')}\n}';
  }

  /// Принимает текст [toText], в том числе с лишними словами вокруг.
  /// Незнакомые ключи пропускаются. false — в тексте нет ни одного значения.
  bool load(String text) {
    final a = text.indexOf('{'), b = text.lastIndexOf('}');
    if (a < 0 || b <= a) return false;
    final Object? data;
    try {
      data = jsonDecode(text.substring(a, b + 1));
    } on FormatException {
      return false;
    }
    if (data is! Map) return false;
    var found = false;
    for (final p in GlassParam.values) {
      final v = data[p.name];
      if (v is! num || !v.isFinite) continue;
      found = true;
      _v[p.index] = v.toDouble().clamp(p.min, p.max).toDouble();
    }
    if (found) notifyListeners();
    return found;
  }
}
