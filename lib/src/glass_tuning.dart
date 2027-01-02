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
    11.162,
    'px',
  ),
  lensBevelLarge(
    GlassParamGroup.lens,
    'Edge width, large panels',
    'Ширина края, большие панели',
    4,
    80,
    24.569,
    'px',
  ),
  sizeSmall(
    GlassParamGroup.lens,
    'Counts as a button up to',
    'Размер, до которого стекло тонкое',
    20,
    100,
    39.025,
    'px',
  ),
  sizeLarge(
    GlassParamGroup.lens,
    'Counts as a panel from',
    'Размер, с которого стекло толстое',
    40,
    240,
    94.896,
    'px',
  ),
  lensStrength(
    GlassParamGroup.lens,
    'Distortion',
    'Сила искажения',
    0,
    3,
    1.334,
    '×',
  ),
  lensDispersion(
    GlassParamGroup.lens,
    'Colour fringe',
    'Радужная кайма',
    0,
    0.6,
    0.07,
  ),
  lensSaturation(
    GlassParamGroup.lens,
    'Saturation',
    'Насыщенность',
    0.5,
    2.5,
    1.653,
    '×',
  ),
  blurButton(
    GlassParamGroup.lens,
    'Blur, buttons',
    'Размытие, кнопки',
    0,
    20,
    0.99,
    'px',
  ),
  blurCard(
    GlassParamGroup.lens,
    'Blur, panels',
    'Размытие, панели',
    0,
    30,
    3.292,
    'px',
  ),
  blurClear(
    GlassParamGroup.lens,
    'Blur, clear panels',
    'Размытие, прозрачные панели',
    0,
    30,
    1.009,
    'px',
  ),
  blurDialog(
    GlassParamGroup.lens,
    'Blur, dialogs and menus',
    'Размытие, диалоги и меню',
    0,
    30,
    0.993,
    'px',
  ),
  toneDark(
    GlassParamGroup.lens,
    'Dim under dark glass',
    'Затемнение под тёмным стеклом',
    0,
    0.9,
    0.276,
  ),
  toneLight(
    GlassParamGroup.lens,
    'Lift under light glass',
    'Осветление под светлым стеклом',
    0,
    0.9,
    0.575,
  ),
  shareBackdrop(
    GlassParamGroup.lens,
    'Shared backdrop (faster)',
    'Общий снимок фона (быстрее)',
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
    60.893,
    '%',
  ),
  fillButtonDark(
    GlassParamGroup.material,
    'Button fill, dark',
    'Заливка кнопок, тёмная',
    0,
    1,
    0.154,
  ),
  fillButtonLight(
    GlassParamGroup.material,
    'Button fill, light',
    'Заливка кнопок, светлая',
    0,
    1,
    0.1,
  ),
  fillCardDark(
    GlassParamGroup.material,
    'Panel fill, dark',
    'Заливка панелей, тёмная',
    0,
    1,
    0.092,
  ),
  fillCardLight(
    GlassParamGroup.material,
    'Panel fill, light',
    'Заливка панелей, светлая',
    0,
    1,
    0.095,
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
    0.357,
  ),
  fillColor(
    GlassParamGroup.material,
    'Coloured button fill',
    'Заливка цветных кнопок',
    0,
    1,
    0.468,
  ),
  fillDanger(
    GlassParamGroup.material,
    'Red button fill',
    'Заливка красных кнопок',
    0,
    1,
    0.795,
  ),
  colorSaturation(
    GlassParamGroup.material,
    'Coloured buttons: saturation',
    'Цветные кнопки: насыщенность',
    0,
    2,
    1,
    '×',
  ),
  colorBrightness(
    GlassParamGroup.material,
    'Coloured buttons: brightness',
    'Цветные кнопки: яркость',
    0,
    2,
    1,
    '×',
  ),
  dangerSaturation(
    GlassParamGroup.material,
    'Red buttons: saturation',
    'Красные кнопки: насыщенность',
    0,
    2,
    1,
    '×',
  ),
  dangerBrightness(
    GlassParamGroup.material,
    'Red buttons: brightness',
    'Красные кнопки: яркость',
    0,
    2,
    1,
    '×',
  ),
  volume(
    GlassParamGroup.material,
    'Volume at the edge',
    'Объём у края',
    0,
    1,
    0.554,
  ),
  shadow(GlassParamGroup.material, 'Shadow', 'Тень', 0, 2, 1.043, '×'),
  halo(
    GlassParamGroup.material,
    'Halo of active buttons',
    'Ореол активных кнопок',
    0,
    1,
    0.446,
  ),

  glintDark(
    GlassParamGroup.glint,
    'Opacity, dark glass',
    'Непрозрачность, тёмное стекло',
    0,
    1,
    0.54,
  ),
  glintLight(
    GlassParamGroup.glint,
    'Opacity, light glass',
    'Непрозрачность, светлое стекло',
    0,
    1,
    0.703,
  ),
  glintWidth(GlassParamGroup.glint, 'Thickness', 'Толщина', 0.3, 4, 1.1, 'px'),
  glintFocus(GlassParamGroup.glint, 'Sharpness', 'Собранность', 0.5, 8, 0.5),
  glintOpposite(
    GlassParamGroup.glint,
    'Opposite side',
    'Противоположная сторона',
    0,
    1,
    0.985,
    '×',
  ),
  glintAngle(
    GlassParamGroup.glint,
    'Light direction',
    'Направление света',
    -180,
    180,
    -149.958,
    '°',
  ),
  glintTilt(
    GlassParamGroup.glint,
    'Response to tilt',
    'Отклик на наклон',
    0,
    3,
    1.186,
    '×',
  ),
  glintLag(
    GlassParamGroup.glint,
    'Smoothness of tilt',
    'Плавность наклона',
    0,
    2,
    0.389,
    's',
  ),

  glowStrength(GlassParamGroup.glow, 'Brightness', 'Яркость', 0, 1, 0.341),
  glowNeighbours(
    GlassParamGroup.glow,
    'Neighbouring glass',
    'Соседнее стекло',
    0,
    1,
    0.414,
    '×',
  ),
  glowStart(
    GlassParamGroup.glow,
    'Starting radius',
    'Начальный радиус',
    4,
    120,
    4,
    'px',
  ),
  glowEnd(
    GlassParamGroup.glow,
    'Final radius',
    'Конечный радиус',
    10,
    300,
    59.916,
    'px',
  ),
  glowAttack(
    GlassParamGroup.glow,
    'Lights up in',
    'Загорается за',
    0.01,
    1,
    0.15,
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
    0.057,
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

  inkFade(
    GlassParamGroup.motion,
    'Dark glass turns light in',
    'Переход из тёмного в светлое за',
    0.1,
    3,
    0.25,
    's',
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
  meltStraighten(
    GlassParamGroup.melt,
    'Edge straightens into the wall',
    'Распрямление края',
    0,
    1.5,
    1,
    '×',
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

  /// Выключатель: 0 или 1.
  bool get isSwitch => this == shareBackdrop;

  /// [v] в допустимых пределах. Раньше выключатель был слайдером, и его
  /// случайно сдвигали: дробное значение — включено.
  double fit(double v) =>
      isSwitch ? (v > 0 ? 1 : 0) : v.clamp(min, max).toDouble();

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
    final next = p.fit(v);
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
      _v[p.index] = p.fit(v.toDouble());
    }
    if (found) notifyListeners();
    return found;
  }
}
