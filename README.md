# glass_ui

Подключаемая библиотека интерфейса «жидкого стекла» для Flutter-приложений
на стеке [material_ui](https://pub.dev/packages/material_ui) (тот же стек,
что у Multiedy и BlueSketchy). Цель — один и тот же визуальный язык
(блоки, меню, контейнеры, анимации) в разных приложениях.

## Подключение

```yaml
dependencies:
  glass_ui:
    path: ../glass_ui   # или из pub.dev/git — по мере публикации
```

```dart
import 'package:glass_ui/glass_ui.dart';

MaterialApp(
  theme: buildTheme(GlassPalette.light),
  darkTheme: buildTheme(GlassPalette.dark),
  themeMode: ThemeMode.system, // светлая/тёмная/системная — роли палитры те же
  builder: (context, child) => GlassScope(
    palette: Theme.of(context).extension<GlassPalette>()!,
    // Один глобальный слушатель указателя на приложение —
    // магнитная морфа контура и прилипание ползунков работают сами.
    child: MagneticPointerHost(child: child ?? const SizedBox.shrink()),
  ),
  home: const MyScreen(),
)
```

## Свой акцентный цвет

Активные состояния (кнопки, сегменты, выбранный слой), их свечение
и тонировка родительских блоков берутся из роли `activeFill` палитры.
Каждое приложение задаёт свой цвет одной строкой:

```dart
final myPalette = GlassPalette.dark.copyWith(
  activeFill: const Color(0xFFFF4D8D),
  accent: const Color(0xFFFF8FAB),
);
MaterialApp(theme: buildTheme(myPalette), ...)
```

## Что внутри

| Файл | Что |
|---|---|
| `src/palette.dart` | `GlassPalette` (роли light/dark + overlay), `Dims`, `Motion`, `WidthClass`, `SemanticColors`, моноширинные шрифты |
| `src/app_theme.dart` | `buildTheme(palette)`, зерно матового стекла |
| `src/glass.dart` | `GlassScope`, `GlassCard`, `GlassButton`, `GlassSegmented`, `GlassBackground` (aurora), `GlassBackdrop`, `StaggerIn`, `PanelLabel` |
| `src/glass_dialog.dart` | `GlassDialog`, `showGlassMenu` |
| `src/liquid_glass.dart` + `shaders/liquid_glass.frag` | `LiquidGlassBackdrop`: рефракция кромки + хроматическая кайма + спекулярный ободок шейдером, движковый блюр поверх; только Impeller, на Skia — обычный blur |
| `src/magnetic_morph.dart` | `MagneticPointer` (один тикер на приложение) + `MagneticPointerHost` + `MagneticMorph`: кнопка притягивается к курсору/пальцу/стилусу сдвигом и лёгким масштабом (форма не деформируется) |
| `src/glass_slider.dart` | `GlassSlider`: стеклянный трек и шарик-ползунок, прилипает к указателю |
| `src/shape_icons.dart`, `src/editable_name.dart`, `src/scrub.dart` | нарисованные иконки, редактируемое имя, «скраб» чисел |

## Для нескольких приложений и агентов

Path-зависимость — живая ссылка на исходники: правка в пакете подхватывается
приложением при хот-релоаде (`r`)/перезапуске, а после правок `pubspec.yaml`
пакета нужен `flutter pub get` в приложении. Как дать доступ другому
агенту/приложению (path, git, pub.dev), как подключать и чеклист пересборки —
в [`AGENTS.md`](AGENTS.md).

## Заметки

- Цвета виджеты не держат — только роли `GlassPalette` (`GlassScope.paletteOf`).
  Свою тему можно собрать из тех же ролей (`GlassPalette(...)` конструктор публичный).
- Liquid-glass рефракция работает на Impeller (Android/iOS/macOS и новые
  десктопы); на Skia-подложках автоматически включается прежний frosted blur —
  интерфейс не ломается ни на одной платформе.
- В покое анимаций нет: тикер указателя остановлен, виджеты без курсора рядом
  возвращают исходный child без клипов и трансформов.
