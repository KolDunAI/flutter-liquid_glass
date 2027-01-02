import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Палитра «спокойного стекла» (гайд 2.2) с оттенками BlueSketch (план UI,
/// «Визуальный язык»). Виджеты не держат своих цветов — только роли отсюда.
@immutable
class GlassPalette extends ThemeExtension<GlassPalette> {
  const GlassPalette({
    required this.brightness,
    required this.backgroundTop,
    required this.backgroundBottom,
    required this.blobs,
    required this.glassFill,
    required this.glassBorder,
    required this.glassHighlight,
    required this.shadow,
    required this.text,
    required this.textMuted,
    required this.accent,
    required this.highlightFill,
    required this.highlightBorder,
    required this.glow,
    required this.solidFill,
    required this.tooltipFill,
    this.activeFill = const Color(0xFFC9A1E5),
    this.isOverlay = false,
  });

  final Brightness brightness;
  final Color backgroundTop;
  final Color backgroundBottom;
  final List<Color> blobs;
  final Color glassFill;
  final Color glassBorder;
  final Color glassHighlight;
  final Color shadow;
  final Color text;
  final Color textMuted;
  final Color accent;
  final Color highlightFill;
  final Color highlightBorder;
  final Color glow;

  /// «Solid»-стекло для диалогов и шторок операций (≈ 90 %).
  final Color solidFill;
  final Color tooltipFill;

  /// Сплошная насыщенная заливка активного/выбранного состояния
  /// (инструмент, сегмент, выбранный слой) + её свечение. Настраивается
  /// под приложение: `GlassPalette.dark.copyWith(activeFill: ...)` —
  /// акцентная тема каждого приложения своя, библиотека одна.
  final Color activeFill;

  /// true — палитра «без фона» для панелей поверх холста (гайд 3.3).
  final bool isOverlay;

  bool get isDark => brightness == Brightness.dark;

  // Бренд-цвета aurora-палитры (пятна фона): акцентный розовый,
  // фиолетовый, розовый.
  static const _blue = Color(0xFFC9A1E5);
  static const _sky = Color(0xFF8B5CF6);
  static const _teal = Color(0xFFFF4D8D);
  static const _navy = Color(0xFF1B1233);

  static const light = GlassPalette(
    brightness: Brightness.light,
    backgroundTop: Color(0xFFEEF3FA),
    backgroundBottom: Color(0xFFDCE6F4),
    // Насыщенные пятна aurora-градиента (Liquid Glass с референса):
    // синий → фиолетовый → розовый, альфа 45–55 %.
    blobs: [Color(0x8C5B8CFF), Color(0x80B07CFF), Color(0x73FF7EB6)],
    glassFill: Color(0x8CF4F8FD),
    glassBorder: Color(0xA6FBFDFF),
    glassHighlight: Color(0x59FBFDFF),
    shadow: Color(0x1A0F1E33),
    text: Color(0xFF0E1B2E),
    textMuted: Color(0xFF4A5A72),
    // Акцент — #C9A1E5 (синий, затем розовый, заменены по требованию).
    accent: Color(0xCCC9A1E5),
    activeFill: Color(0xFFC9A1E5),
    highlightFill: Color(0xE6FBFDFF),
    highlightBorder: Color(0xFFFFFFFF),
    glow: Color(0x33C9A1E5),
    solidFill: Color(0xE6EEF3FA),
    tooltipFill: Color(0xF0101A2A),
  );

  static const dark = GlassPalette(
    brightness: Brightness.dark,
    backgroundTop: Color(0xFF0D1530),
    backgroundBottom: Color(0xFF1B1233),
    // Глубокие, но насыщенные пятна: в зазорах между карточками aurora
    // яркая, под стеклом приглушена заливкой (glassFill 14%) и блюром —
    // мелкий текст не тонет в цвете.
    blobs: [Color(0x732E6BFF), Color(0x61A855F7), Color(0x59FF4D8D)],
    glassFill: Color(0x24FFFFFF),
    glassBorder: Color(0x2EFFFFFF),
    glassHighlight: Color(0x0FFFFFFF),
    shadow: Color(0x4D000000),
    text: Color(0xFFF2F6FC),
    textMuted: Color(0xFF9AA8BD),
    // Акцент в тёмной теме — тот же #C9A1E5.
    accent: Color(0xD9C9A1E5),
    activeFill: Color(0xFFC9A1E5),
    highlightFill: Color(0x30FFFFFF),
    highlightBorder: Color(0xA6FFFFFF),
    glow: Color(0x33C9A1E5),
    solidFill: Color(0xE6132238),
    tooltipFill: Color(0xF0101A2A),
  );

  /// Палитра «без фона» над 3D/градиентом (гайд 3.3).
  GlassPalette overlay() => isDark
      ? GlassPalette(
          brightness: brightness,
          backgroundTop: backgroundTop,
          backgroundBottom: backgroundBottom,
          blobs: blobs,
          glassFill: const Color(0x47000000),
          glassBorder: const Color(0x2EFFFFFF),
          glassHighlight: glassHighlight,
          shadow: shadow,
          text: Colors.white,
          textMuted: const Color(0xFFD6DCE5),
          accent: accent,
          activeFill: activeFill,
          highlightFill: const Color(0x59000000),
          highlightBorder: highlightBorder,
          glow: glow,
          solidFill: solidFill,
          tooltipFill: tooltipFill,
          isOverlay: true,
        )
      : GlassPalette(
          brightness: brightness,
          backgroundTop: backgroundTop,
          backgroundBottom: backgroundBottom,
          blobs: blobs,
          glassFill: const Color(0x73FFFFFF),
          glassBorder: const Color(0xA6FFFFFF),
          glassHighlight: glassHighlight,
          shadow: shadow,
          text: const Color(0xFF050B14),
          textMuted: const Color(0xFF22324A),
          accent: accent,
          activeFill: activeFill,
          highlightFill: const Color(0xA6FFFFFF),
          highlightBorder: highlightBorder,
          glow: glow,
          solidFill: solidFill,
          tooltipFill: tooltipFill,
          isOverlay: true,
        );

  /// Сплошная насыщенная заливка активного состояния (Liquid Glass):
  /// выбранный инструмент/сегмент, как синие тогглы на референсе.
  /// @Deprecated: используйте инстанс-поле [activeFill] своей палитры.
  @Deprecated('Use GlassPalette.activeFill (per-palette accent)')
  static const activeBlue = Color(0xFFC9A1E5);

  static const brandBlue = _blue;
  static const brandSky = _sky;
  static const brandTeal = _teal;
  static const brandNavy = _navy;

  static GlassPalette of(BuildContext context) =>
      Theme.of(context).extension<GlassPalette>()!;

  /// Копия с заменой ролей — так приложение задаёт СВОЙ акцент
  /// (и любые роли), не трогая базовую палитру:
  /// `final p = GlassPalette.dark.copyWith(activeFill: Color(0xFFFF4D8D));`
  @override
  GlassPalette copyWith({
    Brightness? brightness,
    Color? backgroundTop,
    Color? backgroundBottom,
    List<Color>? blobs,
    Color? glassFill,
    Color? glassBorder,
    Color? glassHighlight,
    Color? shadow,
    Color? text,
    Color? textMuted,
    Color? accent,
    Color? activeFill,
    Color? highlightFill,
    Color? highlightBorder,
    Color? glow,
    Color? solidFill,
    Color? tooltipFill,
    bool? isOverlay,
  }) => GlassPalette(
    brightness: brightness ?? this.brightness,
    backgroundTop: backgroundTop ?? this.backgroundTop,
    backgroundBottom: backgroundBottom ?? this.backgroundBottom,
    blobs: blobs ?? this.blobs,
    glassFill: glassFill ?? this.glassFill,
    glassBorder: glassBorder ?? this.glassBorder,
    glassHighlight: glassHighlight ?? this.glassHighlight,
    shadow: shadow ?? this.shadow,
    text: text ?? this.text,
    textMuted: textMuted ?? this.textMuted,
    accent: accent ?? this.accent,
    activeFill: activeFill ?? this.activeFill,
    highlightFill: highlightFill ?? this.highlightFill,
    highlightBorder: highlightBorder ?? this.highlightBorder,
    glow: glow ?? this.glow,
    solidFill: solidFill ?? this.solidFill,
    tooltipFill: tooltipFill ?? this.tooltipFill,
    isOverlay: isOverlay ?? this.isOverlay,
  );

  @override
  GlassPalette lerp(GlassPalette? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return GlassPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      backgroundTop: c(backgroundTop, other.backgroundTop),
      backgroundBottom: c(backgroundBottom, other.backgroundBottom),
      blobs: [
        for (var i = 0; i < blobs.length && i < other.blobs.length; i++)
          c(blobs[i], other.blobs[i]),
      ],
      glassFill: c(glassFill, other.glassFill),
      glassBorder: c(glassBorder, other.glassBorder),
      glassHighlight: c(glassHighlight, other.glassHighlight),
      shadow: c(shadow, other.shadow),
      text: c(text, other.text),
      textMuted: c(textMuted, other.textMuted),
      accent: c(accent, other.accent),
      activeFill: c(activeFill, other.activeFill),
      highlightFill: c(highlightFill, other.highlightFill),
      highlightBorder: c(highlightBorder, other.highlightBorder),
      glow: c(glow, other.glow),
      solidFill: c(solidFill, other.solidFill),
      tooltipFill: c(tooltipFill, other.tooltipFill),
      isOverlay: t < 0.5 ? isOverlay : other.isOverlay,
    );
  }
}

/// Смысловые цвета интерфейса (таймлайн, статусы).
class SemanticColors {
  static const error = Color(0xFF8E2B2B); // тёмный приглушённый красный
  static const warning = Color(0xFFE0A030); // янтарный
  static const ok = Color(0xFF3BA7B5);
}

/// Токены движения (гайд 4.1).
class Motion {
  static const micro = Duration(milliseconds: 150);
  static const quick = Duration(milliseconds: 180);
  static const standard = Duration(milliseconds: 250);
  static const panel = Duration(milliseconds: 280);
  static const swap = Duration(milliseconds: 320);
  static const camera = Duration(milliseconds: 400);
  static const smoothScroll = Duration(milliseconds: 350);

  static const panelIn = Curves.easeOutCubic;
  static const panelOut = Curves.easeInCubic;

  /// Гайд 4.7 и лёгкий режим: вместо сдвигов — fade ≤ 150 мс.
  static Duration of(BuildContext context, Duration d, {bool light = false}) {
    if (light || MediaQuery.disableAnimationsOf(context)) {
      return d > micro ? micro : d;
    }
    return d;
  }
}

/// Размеры (гайд 2.3).
class Dims {
  static const cardRadius = 28.0;
  static const headerRadius = 32.0;
  static const sideRadius = 32.0;
  static const roundButton = 40.0;
  static const roundButtonSmall = 34.0;
  static const minTouch = 48.0;
  static const fieldRadius = 16.0;
  static const tooltipRadius = 14.0;

  // Сигмы размытия подложки (frosted glass, гайд 3.1/3.3/3.4).
  static const blurCard = 22.0;
  static const blurSolid = 18.0;
  static const blurClear = 5.0;
  static const clearFill = 0.45;
  static const blurOverlay = 16.0;
  static const blurChip = 12.0;
  static const blurButton = 6.0;

  static double lerp(double a, double b, double t) => lerpDouble(a, b, t)!;
}

/// Ширинные классы раскладки — по реально доступному месту (план UI,
/// «Как зоны ведут себя по месту»). Не по типу устройства.
enum WidthClass {
  narrow, // < 600
  medium, // 600–1000
  wide; // ≥ 1000

  static WidthClass of(double width) => width >= 1000
      ? WidthClass.wide
      : width >= 600
      ? WidthClass.medium
      : WidthClass.narrow;
}

const kMonoFont = 'monospace';
const kMonoFallback = [
  'JetBrains Mono',
  'Roboto Mono',
  'Consolas',
  'Courier New',
];
