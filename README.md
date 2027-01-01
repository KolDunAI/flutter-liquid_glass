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

## Свои значки

Приложение со своим набором иконок передаёт рисунок вместо `IconData`:
`iconBuilder: (size, color) => ...` у `GlassButton`, `GlassSegmented` и
`GlassMenuItem` (там же `checkIcon`). Размер и цвет выбирает стекло.

## Что внутри

| Файл | Что |
|---|---|
| `src/palette.dart` | `GlassPalette` (роли light/dark + overlay), `Dims`, `Motion`, `WidthClass`, `SemanticColors`, моноширинные шрифты |
| `src/app_theme.dart` | `buildTheme(palette)`, зерно матового стекла |
| `src/glass_rim.dart` | `GlassRim` (кромка кнопок и карточек с переливом, шейдер `glass_rim.frag`; `panel: true` для больших поверхностей), `GlassLight` (общий свет; `GlassLight.instance.enableTilt()` в `main` — блики от наклона телефона) |
| `src/glass.dart` | `GlassScope`, `GlassCard`, `GlassButton`, `GlassSegmented`, `GlassBackground` (aurora), `GlassBackdrop`, `StaggerIn`, `PanelLabel` |
| `src/glass_dialog.dart` | `GlassDialog`, `showGlassMenu` |
| `src/liquid_glass.dart` + `shaders/liquid_glass.frag` | `LiquidGlassBackdrop`: рефракция кромки + хроматическая кайма + спекулярный ободок шейдером, движковый блюр поверх; только Impeller, на Skia — обычный blur |
| `src/edge_melt.dart` | `EdgeMelt`: блок горизонтального `ListView` не обрезается краем — сужается до кружка со значком (`GlassButton` с `labelOverflow: TextOverflow.fade`), затем каплей перетекает в стенку вслед за прокруткой |
| `src/adaptive_ink.dart` | `AdaptiveBackdrop` (обернуть фон/холст под стеклом), `AdaptiveInk`: как в iOS, `GlassButton` над светлым фоном целиком светлая с тёмным текстом, над тёмным — наоборот (у `GlassSegmented` меняется текст), переход плавный; карточки и меню остаются в цвете темы; без `AdaptiveBackdrop` — цвета палитры |
| `src/magnetic_morph.dart` | `MagneticPointer` (один тикер на приложение) + `MagneticPointerHost` + `MagneticMorph`: кнопка притягивается к курсору/пальцу/стилусу сдвигом и лёгким масштабом (форма не деформируется) |
| `src/glass_slider.dart` | `GlassSlider`: стеклянный трек и шарик-ползунок, прилипает к указателю |
| `src/magnetic_dock.dart` | `DockItem`, `HitOnly`, `MagneticDock` (вертикальный стеклянный док: кнопки растягиваются к указателю, подписи появляются при ширине, groups, footer, прохождение касаний через пустую область к холсту), `RadialVariants` (подтипы инструмента дугой на ховер 450 мс / долгий тап, закрытие тапом снаружи) |
| `src/edge_interaction.dart` | `EdgeStableScope`: отслеживание стабильного состояния прокрутки (палец отпущен + скролл осел, таймер 140 мс) |
| `src/edge_stable.dart` | `GlassEdgeScroll` + `EdgeMergeClip`: прокручиваемый контейнер с=edge-merge — обрезанные у границ элементы сжимаются/гаснут, оставшиеся растут на освободившееся место, snap к чистому положению после отпускания, поэтом/union-регионы вложенных блоков |
| `src/stretch_dock.dart` | `StretchDock`: док с выезжающей «надстройкой» (`overhang`) — панель управления накладывается поверх колонки миниатюр при открытом элементе |
| `src/shape_icons.dart`, `src/editable_name.dart`, `src/scrub.dart` | нарисованные иконки, редактируемое имя, «скраб» чисел |

## Для нескольких приложений и агентов

Path-зависимость — живая ссылка на исходники: правка в пакете подхватывается
приложением при хот-релоаде (`r`)/перезапуске, а после правок `pubspec.yaml`
пакета нужен `flutter pub get` в приложении. Как дать доступ другому
агенту/приложению (path, git, pub.dev), как подключать и чеклист пересборки —
в [`AGENTS.md`](AGENTS.md).

## Док и прокрутка (новое)

**`MagneticDock`** — вертикальный стеклянный док. Кнопки растягиваются в
сторону указателя (нормальное затухание σ≈34, порог притягивания 0.35),
подпись появляется при ширине ≥120 px, между группами — увеличенный зазор,
пустая область докa пропускает касания к холсту (`HitOnly`). Внизу — footer-кнопка.
Поддерживает `variants` у элемента: при наведении 450 мс или долгом тапе
открывается `RadialVariants` — подтипы инструмента (например, три вида лассо)
в дуге вокруг кнопки с затемнённой подложкой и закрытием тапом снаружи.

**`GlassEdgeScroll`** — прокручиваемый контейнер с=edge-merge («как вода»):
элемент у границы вьюпорта сжимается пропорционально вокруг якоря, а при
полном выходе за край плавно гаснет; в стабильном состоянии обрезанные
элементы убираются, освободившееся место заполняется ростом оставшихся
(равномерный коэффициент, потолок 1.2x). После отпускания скролл делает
доводку к ближайшему «чистому» положению. Поддерживает `leading`/`trailing` —
непрокручиваемые элементы по краям.

**`StretchDock`** — док с выезжающей «надстройкой» (`overhang`): при открытом
элементе панель управления накладывается поверх колонки миниатюр, как стеклянная
всплывающая панель под выбранным слоем.

## Заметки

- Цвета виджеты не держат — только роли `GlassPalette` (`GlassScope.paletteOf`).
  Свою тему можно собрать из тех же ролей (`GlassPalette(...)` конструктор публичный).
- Liquid-glass рефракция работает на Impeller (Android/iOS/macOS и новые
  десктопы); на Skia-подложках автоматически включается прежний frosted blur —
  интерфейс не ломается ни на одной платформе.
- В покое анимаций нет: тикер указателя остановлен, виджеты без курсора рядом
  возвращают исходный child без клипов и трансформов.
