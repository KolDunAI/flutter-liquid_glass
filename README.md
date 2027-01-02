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

## Настройка стекла на ходу

`GlassTuningHost` в `MaterialApp.builder` (внутри `MagneticPointerHost`)
показывает поверх приложения панель с ползунками: линза, прозрачность, блики,
свечение от касания, тени, движение, слияние с краем. Открыть:
`GlassTuningHost.open.value = true`. «Скопировать всё» кладёт в буфер текст со
всеми значениями, «Вставить» читает его обратно. Сохранять между запусками —
дело приложения: `GlassTuning.instance` сообщает об изменениях,
`toText(changedOnly: true)` и `load(text)`.

Понравившиеся значения перенести в `initial` у `GlassParam`
(`src/glass_tuning.dart`): тогда они станут обычными для всех приложений.

## Что внутри

| Файл | Что |
|---|---|
| `src/palette.dart` | `GlassPalette` (роли light/dark + overlay), `Dims`, `Motion`, `WidthClass`, `SemanticColors`, моноширинные шрифты |
| `src/app_theme.dart` | `buildTheme(palette)`, зерно матового стекла |
| `src/liquid_surface.dart` + `shaders/liquid_glass.frag` (линза) и `shaders/glass_material.frag` (материал) | `LiquidSurface`: одно стекло, из которого сделано всё остальное. Линза искажает фон у кромки, материал рисует заливку, объём, два блика, свечение от касания, тень и ореол. `GlassMaterial` задаёт вид (кнопка, цветное, карточка, диалог, прозрачное). `LensGroup` — общий снимок фона для соседних кнопок |
| `src/glass_rim.dart` | `GlassRim`: только кромка с бликами поверх непрозрачного содержимого (миниатюра, образец цвета) |
| `src/glass_light.dart` | `GlassLight`: общий свет. Блики стоят на месте и чуть поворачиваются от наклона телефона (`GlassLight.instance.enableTilt()` в `main`), палец их не двигает: касание зажигает стекло изнутри (`GlassGlow`) |
| `src/glass.dart` | `GlassScope`, `GlassCard`, `GlassButton`, `GlassSegmented`, `GlassBackground` (aurora), `GlassBackdrop`, `StaggerIn`, `PanelLabel` |
| `src/glass_dialog.dart` | `GlassDialog` (окно, перетаскивается за заголовок; `draggable: false` — стоит на месте), `showGlassMenu` |
| `src/liquid_glass.dart` | `LiquidGlassBackdrop`: линза отдельно от материала, загрузка шейдера; на Skia вместо линзы обычное размытие |
| `src/edge_melt.dart` | `GlassScrollRow` (готовый ряд с горизонтальной прокруткой) и `EdgeMelt` (один блок в своём списке): блок упирается видимым краем в стенку с зазором, потом сжимается подпись, а когда остался кружок со значком, меняется форма и стекло каплей перетекает в стенку, а его край распрямляется. `MeltEdges` — то же для вертикальной прокрутки: обернуть сам список, стекло внутри (не выше 80 px) находит края само |
| `src/adaptive_ink.dart` | `AdaptiveBackdrop` (обернуть фон/холст под стеклом), `AdaptiveInk`: как в iOS, `GlassButton` над светлым фоном целиком светлая с тёмным текстом, над тёмным — наоборот (у `GlassSegmented` меняется текст), переход плавный; карточки и меню остаются в цвете темы; без `AdaptiveBackdrop` — цвета палитры |
| `src/magnetic_morph.dart` | `MagneticPointer` (один тикер на приложение) + `MagneticPointerHost` + `MagneticMorph`: кнопка притягивается к курсору/пальцу/стилусу сдвигом и лёгким масштабом (форма не деформируется) |
| `src/glass_slider.dart` | `GlassSlider`: стеклянная дорожка и стеклянный круг, сквозь который видны дорожка и фон; прилипает к указателю |
| `src/glass_controls.dart` | `GlassTile` (стекло, на которое нажимают), `GlassTextButton`, `GlassSwitch`, `GlassCheckbox`, `GlassChip`, `GlassTextField`, `GlassField`, `GlassDropdown`, `GlassSwatch`, `GlassProgress`, `glassSnackBar` |
| `src/glass_tuning.dart`, `src/glass_tuning_panel.dart` | `GlassTuning`: все числа вида и движения стекла; `GlassTuningHost`/`GlassTuningPanel`: панель с ползунками |
| `src/magnetic_dock.dart` | `DockItem`, `HitOnly`, `MagneticDock` (вертикальный стеклянный док: кнопки растягиваются к указателю, подписи появляются при ширине, groups, footer, прохождение касаний через пустую область к холсту), `RadialVariants` (подтипы инструмента дугой на ховер 450 мс / долгий тап, закрытие тапом снаружи) |
| `src/edge_interaction.dart` | `EdgeStableScope`: отслеживание стабильного состояния прокрутки (палец отпущен + скролл осел, таймер 140 мс) |
| `src/edge_stable.dart` | `GlassEdgeScroll` + `EdgeMergeClip`: прокручиваемый контейнер с=edge-merge — обрезанные у границ элементы сжимаются/гаснут, оставшиеся растут на освободившееся место, snap к чистому положению после отпускания, поэтом/union-регионы вложенных блоков |
| `src/stretch_dock.dart` | `StretchDock`: док с выезжающей «надстройкой» (`overhang`) — панель управления накладывается поверх колонки миниатюр при открытом элементе |
| `src/slide_select.dart` | `SlideSelect`: нажать, отвести к кнопке, отпустить — она сработает (в `StretchDock` уже есть); `SlideTarget`, `SlideSelection`, `SlideGestureRecognizer` — для своих кнопок и жестов; `HideWhenEmpty` |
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

**Недоступное не показывается**: `GlassButton` и `GlassTextButton` без действия,
`StretchDockItem(enabled: false)` и неактивные пункты меню места не занимают, а
`GlassCard`, в которой скрыто всё, исчезает целиком. Оставить приглушённой —
`showDisabled: true` (например, на время загрузки).

**`StretchDock`** — док с выезжающей «надстройкой» (`overhang`): при открытом
элементе панель управления накладывается поверх колонки миниатюр, как стеклянная
всплывающая панель под выбранным слоем.

## Заметки

- Цвета виджеты не держат — только роли `GlassPalette` (`GlassScope.paletteOf`).
  Свою тему можно собрать из тех же ролей (`GlassPalette(...)` конструктор публичный).
- Фон под `LiquidSurface` снимается один раз на группу соседей. Нарисованное
  между снимком и стеклом линза не видит; дорожку под кругом слайдера передаёт
  `underlay`. После двух новых снимков Impeller затирает общий, поэтому панель
  внутри `LensGroup` должна идти последней.
- Ширина линзы, размытие и тень зависят от короткой стороны элемента
  (`sizeSmall`…`sizeLarge`), а не от вида виджета; у диалогов и меню
  размытие постоянное.
- Не склеивать линзу и размытие в `ImageFilter.compose`: Impeller обрабатывает
  тогда всё окно для каждого элемента, кадр дольше раз в десять.
- Liquid-glass рефракция работает на Impeller (Android/iOS/macOS и новые
  десктопы); на Skia-подложках автоматически включается прежний frosted blur —
  интерфейс не ломается ни на одной платформе.
- В покое анимаций нет: тикер указателя остановлен, виджеты без курсора рядом
  возвращают исходный child без клипов и трансформов.
