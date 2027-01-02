# glass_ui — инструкция для агентов и разработчиков

Подключаемая библиотека интерфейса «жидкого стекла» для Flutter-приложений
на стеке **material_ui** (тот же стек, что у Multiedy и BlueSketchy).
Цель: одинаковый интерфейс (блоки, меню, контейнеры, анимации) в разных
приложениях без копирования кода — приложение подключает пакет, а не
файлы виджетов.

## Как дать агенту доступ к библиотеке

Агент должен иметь доступ к **исходникам пакета** и подключить его как
зависимость. Три варианта по возрастанию совместного использования:

### 1. Тот же компьютер / тот же репозиторий (path-зависимость, рекомендуется сейчас)

В `pubspec.yaml` приложения:

```yaml
dependencies:
  glass_ui:
    path: ../../glass_ui        # относительный путь от pubspec приложения
```

Примеры относительных путей (Flutter на Windows, проекты лежат рядом):

| Приложение | Путь в pubspec |
|---|---|
| Multiedy (`D:\Dev\Flutter\Multiedy`) | `packages/glass_ui` |
| BlueSketchy (`D:\Dev\Flutter\BlueSketchy\app`) | `../../../Multiedy/packages/glass_ui` |
| Приложение-«сосед» пакета в одной папке | `../glass_ui` |

Абсолютный путь (`D:/Dev/Flutter/Multiedy/packages/glass_ui`) тоже работает,
но ломается при переносе папок — относительный предпочтительнее: `pubspec.lock`
хранит его как есть, и при совместном перемещении проектов ничего чинить не надо.

После добавления зависимости: `flutter pub get` в приложении.

### 2. Отдельный git-репозиторий пакета

Если агент/приложение на другой машине:

```bash
cd packages/glass_ui && git init && git add -A && git commit -m "glass_ui 0.1.0"
```

Подключение в приложении:

```yaml
dependencies:
  glass_ui:
    git:
      url: <url-репозитория>
      ref: main        # или тег версии
      path: .          # если пакет в корне репозитория
```

### 3. Публикация в pub.dev (позже)

Убрать `publish_to: none` из `pubspec.yaml` пакета, поднять версию,
`dart pub publish`. Подключение станет обычным `glass_ui: ^0.1.0`.

## Пересборка приложения при изменении библиотеки

Path-зависимость — это **живая ссылка на папку исходников**, а не копия:
`pubspec.lock`/`.dart_tool/package_config.json` приложения указывают прямо
в `packages/glass_ui`. Поэтому:

- **Правка `.dart` в пакете** → приложение подхватит её при ближайшем
  хот-релоаде. Запущенное приложение: клавиша `r` (hot reload) или `R`
  (hot restart) в терминале `flutter run`. Автоматического рестарта без
  нажатия нет — агент после правок библиотеки **обязан сам перезапустить
  или пересобрать приложение-хост** и проверить результат.
- **Правка `pubspec.yaml` пакета, новый шейдер/ассет** → в приложении нужен
  `flutter pub get` (зависимости/шейдеры приложения пересобираются при
  полной сборке), затем `flutter build <platform>` или перезапуск `flutter run`.
- **Проверка агентом после любых правок** (минимум):

```bash
# в пакете:
flutter analyze
# в приложении:
flutter pub get
flutter analyze
flutter test
flutter build windows --debug   # или целевая платформа приложения
```

Агент НЕ должен копировать файлы библиотеки в приложение «на всякий случай»:
если в приложении появились свои копии виджетов — это ошибка подключения.

## Подключение в приложении (обязательный минимум)

```dart
import 'package:glass_ui/glass_ui.dart';

MaterialApp(
  theme: buildTheme(GlassPalette.light),
  darkTheme: buildTheme(GlassPalette.dark),
  themeMode: ThemeMode.system,
  builder: (context, child) => GlassScope(
    palette: GlassPalette.of(context),
    // Один глобальный хост указателя на приложение:
    // без него MagneticMorph и прилипание ползунков не работают.
    child: MagneticPointerHost(child: child ?? const SizedBox.shrink()),
  ),
  home: MyScreen(), // внутри: GlassBackground + GlassCard/GlassButton/GlassSlider…
)
```

Правила использования:

- Корню экрана нужен предок `Material` (в виджетах есть InkWell).
- Цвета — только роли `GlassScope.paletteOf(context)` / `GlassPalette.of(context)`,
  своих цветов в виджетах приложения не заводить.
- `buildTheme(...)` обязателен: виджеты читают `GlassPalette` из темы
  (без неё `GlassPalette.of` упадёт).
- Тёмная/светлая темы и акцент берутся из палитры пакета — для похожего
  интерфейса между приложениями не изобретать свои палитры.

## Карта пакета

| Файл | Что |
|---|---|
| `lib/glass_ui.dart` | barrel-экспорт всего публичного API |
| `lib/src/palette.dart` | `GlassPalette` (light/dark + overlay), `Dims`, `Motion`, `WidthClass`, `SemanticColors` |
| `lib/src/app_theme.dart` | `buildTheme(palette)`, `GrainTexture` |
| `lib/src/glass.dart` | `GlassScope`, `GlassBackdrop`, `GlassCard`, `GlassButton`, `GlassSegmented`, `GlassBackground` (aurora), `StaggerIn`, `PanelLabel` |
| `lib/src/glass_dialog.dart` | `GlassDialog` (перетаскивается за заголовок, `draggable`), `showGlassMenu`, `GlassMenuItem` |
| `lib/src/liquid_surface.dart` + `shaders/liquid_glass.frag` (линза) и `shaders/glass_material.frag` (материал) | `LiquidSurface`: одно стекло, из которого сделано всё остальное. Линза искажает фон у кромки, материал рисует заливку, объём, два блика, свечение от касания, тень и ореол. `GlassMaterial` задаёт вид (кнопка, цветное, карточка, диалог, прозрачное). `LensGroup` — общий снимок фона для соседних кнопок |
| `lib/src/liquid_glass.dart` | `LiquidGlassBackdrop`: линза отдельно от материала, загрузка шейдера; на Skia вместо линзы обычное размытие |
| `lib/src/glass_rim.dart` | `GlassRim`: только кромка с бликами поверх непрозрачного содержимого (миниатюра, образец цвета) |
| `lib/src/glass_light.dart` | `GlassLight`: общий свет. Блики стоят на месте и чуть поворачиваются от наклона телефона (`GlassLight.instance.enableTilt()` в `main`), палец их не двигает: касание зажигает стекло изнутри (`GlassGlow`) |
| `lib/src/adaptive_ink.dart` | `AdaptiveBackdrop` (обернуть фон/холст под стеклом), `AdaptiveInk`: как в iOS, `GlassButton` над светлым фоном целиком светлая с тёмным текстом, над тёмным — наоборот (у `GlassSegmented` меняется текст), переход плавный; карточки и меню остаются в цвете темы; без `AdaptiveBackdrop` — цвета палитры |
| `lib/src/magnetic_morph.dart` | `MagneticPointer` (один тикер на приложение), `MagneticPointerHost`, `MagneticMorph` (кнопка сдвигается к указателю и чуть растёт; контур не деформировать — клипы ломали hit-test) |
| `lib/src/glass_slider.dart` | `GlassSlider`: стеклянная дорожка и стеклянный круг, сквозь который видны дорожка и фон; прилипает к указателю |
| `lib/src/glass_controls.dart` | `GlassTile` (стекло, на которое нажимают), `GlassTextButton`, `GlassSwitch`, `GlassCheckbox`, `GlassChip`, `GlassTextField`, `GlassField`, `GlassDropdown`, `GlassSwatch`, `GlassProgress`, `glassSnackBar` |
| `lib/src/glass_tuning.dart`, `lib/src/glass_tuning_panel.dart` | `GlassTuning`: все числа вида и движения стекла; `GlassTuningHost`/`GlassTuningPanel`: панель с ползунками |
| `lib/src/edge_melt.dart` | `GlassScrollRow` (готовый ряд с горизонтальной прокруткой) и `EdgeMelt` (один блок в своём списке): блок упирается видимым краем в стенку с зазором, потом сжимается подпись, а когда остался кружок со значком, меняется форма и стекло каплей перетекает в стенку |
| `lib/src/shape_icons.dart`, `editable_name.dart`, `scrub.dart` | иконки-фигуры, редактируемое имя, «скраб» чисел |

## Правила изменения библиотеки (важно для агентов)

1. Правки — только в `packages/glass_ui/lib/src/` (+ шейдер). Затем пересобрать
   приложение-хост по чеклисту выше.
2. Новый публичный файл — экспортировать из `lib/glass_ui.dart`.
   Новый ассет/шейдер — зарегистрировать в `flutter:`-секции `pubspec.yaml` пакета.
3. Шейдеры: индексы `setFloat` идут по порядку юниформов БЕЗ сэмплера; у
   `liquid_glass.frag` первый — `vec2 u_size`, его выставляет движок. Числа
   кладёт `liquid_surface.dart`, порядок менять в обоих местах сразу. Функции
   формы (`round_rect`, `shape`) в двух шейдерах должны совпадать. Координаты
   в шейдере линзы — физические пиксели окна, а не элемента.
   Новое число вида или движения — в `GlassParam`, оно само появится в панели.
   Новый элемент управления собирать из `LiquidSurface`/`GlassTile`, а не из
   `BoxDecoration`.
4. Производительность: в покое ничего не анимируется (глобальный тикер
   остановлен, `MagneticMorph` возвращает чистый child). Не добавлять
   покадровых `setState` в виджетах; анимации — через `MagneticPointer.revision`.
5. Зависимость от `material_ui` осознанная: приложения семейства
   (Multiedy/BlueSketchy) на этом форке Material. Не заменять импорт на
   `flutter/material.dart` — темы/типы разойдутся с хостом.

## Частые проблемы

- **Морфа не работает** → не подключён `MagneticPointerHost` или экран не под ним.
- **`GlassPalette.of` threw** → приложение без `buildTheme(...)` в теме.
- **Шейдер не применился (плоский блюр)** → платформа без Impeller (Skia):
  это ожидаемый фолбэк, не баг.
- **Правки пакета не видны в приложении** → забыт hot reload (`r`) /
  перезапуск, либо приложение подключено не path-зависимостью, а копией.
