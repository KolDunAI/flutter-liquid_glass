/// glass_ui — подключаемая библиотека «жидкого стекла» для приложений
/// на стеке material_ui. Один визуальный язык в разных программах:
/// палитра (`GlassPalette.light/dark` + `buildTheme`), блоки и меню
/// (`GlassCard`, `GlassButton`, `GlassSegmented`, `GlassDialog`,
/// `showGlassMenu`), aurora-фон, liquid-glass шейдер бэкдропа
/// (рефракция + хроматика, Impeller; на Skia — блюр-фолбэк), глобальная
/// магнитная морфа контура к курсору/пальцу/стилусу со слиянием
/// с границей экрана, стеклянный слайдер.
///
/// Подключение в приложение:
///
/// ```dart
/// MaterialApp(
///   theme: buildTheme(GlassPalette.light),
///   darkTheme: buildTheme(GlassPalette.dark),
///   builder: (context, child) => GlassScope(
///     palette: Theme.of(context).extension<GlassPalette>()!,
///     child: MagneticPointerHost(child: child ?? SizedBox.shrink()),
///   ),
///   home: MyScreen(), // внутри — GlassBackground + GlassCard/GlassButton/…
/// )
/// ```
library;

export 'src/adaptive_ink.dart';
export 'src/app_theme.dart';
export 'src/editable_name.dart';
export 'src/edge_interaction.dart';
export 'src/edge_melt.dart';
export 'src/edge_merge.dart';
export 'src/edge_stable.dart';
export 'src/glass.dart';
export 'src/glass_controls.dart';
export 'src/glass_dialog.dart';
export 'src/glass_light.dart';
export 'src/glass_rim.dart';
export 'src/glass_slider.dart';
export 'src/glass_tuning.dart';
export 'src/glass_tuning_panel.dart';
export 'src/liquid_glass.dart';
export 'src/liquid_surface.dart';
export 'src/magnetic_dock.dart';
export 'src/magnetic_morph.dart';
export 'src/palette.dart';
export 'src/scrub.dart';
export 'src/shape_icons.dart';
export 'src/slide_select.dart';
export 'src/stretch_dock.dart';
