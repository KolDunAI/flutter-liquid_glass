import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive_ink.dart';
import 'glass_rim.dart';
import 'palette.dart';
import 'liquid_glass.dart';
import 'magnetic_morph.dart';
import 'shape_icons.dart';

/// Скоуп стекла: палитра «без фона» (гайд 3.3) и лёгкий режим (без размытия,
/// зерна и теней — план UI, «Слабые устройства»).
class GlassScope extends InheritedWidget {
  const GlassScope({
    super.key,
    required this.palette,
    this.light = false,
    required super.child,
  });

  final GlassPalette palette;
  final bool light;

  static GlassScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>();

  static GlassPalette paletteOf(BuildContext context) =>
      maybeOf(context)?.palette ?? GlassPalette.of(context);

  static bool lightOf(BuildContext context) => maybeOf(context)?.light ?? false;

  /// Вложить скоуп с другой палитрой, сохранив лёгкий режим.
  static Widget overlay(BuildContext context, GlassPalette p, Widget child) =>
      GlassScope(palette: p, light: lightOf(context), child: child);

  @override
  bool updateShouldNotify(GlassScope old) =>
      old.palette != palette || old.light != light;
}

/// Размытие подложки под прозрачным контейнером — эффект мутного стекла:
/// всё, что уже нарисовано *под* [child] (фон, холст, соседние панели),
/// размывается на [sigma] и обрезается по [borderRadius], а сам [child]
/// (полупрозрачная заливка) рисуется поверх размытого.
//
// В лёгком режиме (GlassScope.light) размытия нет вообще.
// На не-Android при наличии [BackdropGroup] над деревом (ставит app.dart)
// используется grouped-фильтр: снимок фона общий на кадр (гайд 3.4).
// На Android группировка даёт артефакт свечения — там обычный фильтр.
//
// ВАЖНО: вешать стоит на *внешний* прозрачный контейнер. Вложенный элемент
// внутри уже размытой карточки повторно не размывается: его подложка —
// сама карточка (её размытый фон уже под ним), а собственный
// BackdropFilter там размыл бы соседний контент карточки.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.sigma = Dims.blurCard,
    this.enabled = true,
    this.liquid = false,
  });

  final Widget child;
  final BorderRadiusGeometry borderRadius;
  final double sigma;
  final bool enabled;

  /// Рефракция краёв шейдером liquid glass вместо чистого блюра.
  /// Работает только на Impeller; на Skia — автоподмена блюром.
  /// Ставить только на крупных поверхностях (карточки): на мелких
  /// кнопках внутри карточек повторный бэкдроп-фильтр не нужен (см. выше).
  final bool liquid;

  @override
  Widget build(BuildContext context) {
    if (!enabled || sigma <= 0 || GlassScope.lightOf(context)) return child;
    if (liquid && borderRadius is BorderRadius) {
      final br = borderRadius as BorderRadius;
      final tl = br.topLeft;
      final uniform =
          tl.x == tl.y &&
          br.topRight == tl &&
          br.bottomLeft == tl &&
          br.bottomRight == tl;
      if (uniform) {
        return LiquidGlassBackdrop(radius: tl.x, blur: sigma, child: child);
      }
    }
    final filter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    final grouped =
        defaultTargetPlatform != TargetPlatform.android &&
        BackdropGroup.of(context) != null;
    return ClipRRect(
      borderRadius: borderRadius,
      child: grouped
          ? BackdropFilter.grouped(filter: filter, child: child)
          : BackdropFilter(filter: filter, child: child),
    );
  }
}

/// Свой рисунок значка вместо [IconData]: приложение с собственным набором
/// иконок рисует их в размере и цвете, которые выбрало стекло.
typedef GlassIconBuilder = Widget Function(double size, Color color);

/// Стеклянная карточка по рецепту гайда 3.1.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.radius = Dims.cardRadius,
    this.padding = const EdgeInsets.all(16),
    this.solid = false,
    this.glow = false,
    this.tint,
    this.blur = true,
    this.fit = StackFit.loose,
    this.rim = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// «Solid»-стекло 90 % для диалогов и шторок операций.
  final bool solid;
  final bool glow;
  final Color? tint;
  final bool blur;

  /// Как размеры карточки передаются содержимому. `passthrough` — как у
  /// обычного контейнера: заданная снаружи ширина растягивает содержимое.
  final StackFit fit;

  /// Кромка с бликом, как у кнопок ([GlassRim]), вместо ровной рамки.
  /// Рисуется своим слоем: блик не перерисовывает ни содержимое карточки,
  /// ни то, что под ней.
  final bool rim;

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final light = GlassScope.lightOf(context);
    final br = BorderRadius.circular(radius);
    final fill = tint != null
        ? Color.alphaBlend(
            tint!.withValues(alpha: 0.10),
            solid ? p.solidFill : p.glassFill,
          )
        : solid
        ? p.solidFill
        : p.glassFill;

    if (light) {
      final backed = Color.alphaBlend(
        fill,
        p.backgroundBottom.withValues(alpha: 0.85),
      );
      // Лёгкий режим: сплошная тонированная подложка ≈ 85 %, без размытия,
      // зерна и теней.
      return Container(
        decoration: BoxDecoration(
          color: backed,
          borderRadius: br,
          border: Border.all(
            color: tint?.withValues(alpha: 0.55) ?? p.glassBorder,
          ),
        ),
        padding: padding,
        child: GlassSurface(fill: backed, child: child),
      );
    }

    // Заливка и содержимое — РАЗДЕЛЬНО: клип по скруглённому контуру
    // карточки применяется только к заливке с блюром подложки, а
    // содержимое поверх НЕ клипится. Иначе увеличенная притяжением
    // кнопка у края карточки обрезалась бы по границе контейнера;
    // теперь она может ненадолго выйти за край и парить над ним.
    final fillLayer = Container(
      decoration: BoxDecoration(
        borderRadius: br,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.alphaBlend(p.glassHighlight, fill), fill, fill],
        ),
        border: rim
            ? null
            : Border.all(
                color: tint?.withValues(alpha: 0.55) ?? p.glassBorder,
                width: tint != null ? 1.4 : 1,
              ),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: br,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.06, 0.9, 1],
          colors: [
            Colors.white.withValues(alpha: p.isDark ? 0.07 : 0.45),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: p.isDark ? 0.14 : 0.05),
          ],
        ),
      ),
    );

    // Мутное стекло: подложка под карточкой размывается (σ22 обычная,
    // σ18 solid, σ16 у overlay-панелей поверх холста). Зерно сюда больше
    // не кладём — раньше оно давало «шершавую текстуру» поверх холста.
    // Содержимое НЕ клипится рамкой карточки (Clip.none): увеличенная
    // притяжением кнопка у края выходит поверх контейнера и не срезается
    // его границами. Клипится только слой заливки (внутри GlassBackdrop).
    Widget body = Stack(
      clipBehavior: Clip.none,
      fit: fit,
      children: [
        Positioned.fill(
          child: GlassBackdrop(
            borderRadius: br,
            sigma: solid
                ? Dims.blurSolid
                : p.isOverlay
                ? Dims.blurOverlay
                : Dims.blurCard,
            enabled: blur,
            liquid: !solid,
            child: fillLayer,
          ),
        ),
        if (rim)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: GlassRim(
                  radius: radius,
                  width: tint != null ? 1.4 : 1,
                  color: tint?.withValues(alpha: 0.55) ?? p.glassBorder,
                  // цветная рамка что-то значит (ошибка, выбор): не гаснет
                  unlit: tint != null
                      ? tint!.withValues(alpha: 0.55)
                      : p.isDark
                      ? null
                      : p.text.withValues(alpha: 0.16),
                  glint: p.isDark ? 0.75 : 1,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        Padding(
          padding: padding,
          child: RepaintBoundary(
            child: GlassSurface(fill: fill, child: child),
          ),
        ),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(
            color: p.shadow,
            blurRadius: 24,
            offset: const Offset(0, 6),
          ),
          if (glow)
            BoxShadow(
              color: p.glow.withValues(alpha: p.isDark ? 0.35 : 0.22),
              blurRadius: 28,
            ),
        ],
      ),
      child: body,
    );
  }
}

/// Стеклянная кнопка: круглая (только иконка) или капсула (иконка + подпись).
/// Фокус, hover, глянец, подсказка, семантика (гайд 3.2, 6.1, 6.2).
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    this.icon,
    this.iconBuilder,
    required this.tooltip,
    this.label,
    this.onPressed,
    this.onLongPress,
    this.active = false,
    this.primary = false,
    this.tint,
    this.small = false,
    this.focusNode,
    this.autofocus = false,
    this.expand = false,
    this.trailing,
    this.shape,
    this.onHover,
    this.width,
    this.glyph,
    this.danger = false,
    this.glow = false,
    this.bare = false,
    this.flat = false,
    this.pinnable = false,
    this.labelOverflow = TextOverflow.ellipsis,
    this.blur,
    this.activeScale = kGlassPressedScale,
  }) : assert(
         icon != null || iconBuilder != null || shape != null || glyph != null,
         'Кнопке нужен значок',
       );

  /// Размер выбранной кнопки. Широкой капсуле в тесном ряду ставят 1:
  /// прибавка в 10 % ширины накрыла бы соседей.
  final double activeScale;

  /// Размывать ли фон под кнопкой. null — по обычному правилу: [bare] или
  /// палитра поверх холста. Кнопке на уже размытой карточке передают false.
  final bool? blur;

  /// Свой рисунок значка вместо [icon].
  final GlassIconBuilder? iconBuilder;

  /// Что делать с подписью, которой не хватает места. `fade` не меняет
  /// ширину рывками по буквам — для кнопок, которые плавно сужаются.
  final TextOverflow labelOverflow;

  /// Кнопка-переключатель, которая может «закрепиться» (инструмент,
  /// режим): только такие увеличиваются при нажатии и тянутся к
  /// указателю. Обычные действия не меняют размер при нажатии.
  final bool pinnable;

  /// Текст (число) вместо значка — например, число сторон многоугольника.
  final String? glyph;

  /// Разрушительное действие (удалить): тёмно-красная подложка.
  final bool danger;

  /// Главное действие режима (принять чертёж): светящаяся синяя кнопка,
  /// при наведении свечение сильнее.
  final bool glow;

  /// Кнопка плавает поверх контента вне карточки (напр. зум над холстом):
  /// ей нужен собственный backdrop-blur. Внутри карточек блюр не делается —
  /// карточка уже размыла фон, вложенный проход только грузит GPU.
  final bool bare;

  /// Иконка без круглой подложки: голая иконка на контейнере, выделение —
  /// скруглённая плитка под иконкой. Действует только в icon-only режиме
  /// (без label); с подписью кнопка остаётся капсулой.
  final bool flat;

  /// Фиксированная ширина (капсула): «док» правой панели растягивает
  /// кнопки при приближении указателя.
  final double? width;

  /// Нарисованный значок вместо [icon] (дуга, слот).
  final ShapeIcon? shape;

  /// Наведение мыши или пера (для круговых вариантов инструмента).
  final ValueChanged<bool>? onHover;

  final IconData? icon;
  final String tooltip;
  final String? label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final bool active;

  /// Главная кнопка экрана: подсвеченное стекло + glow.
  final bool primary;
  final Color? tint;
  final bool small;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Растянуть капсулу на ширину родителя.
  final bool expand;
  final Widget? trailing;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

/// Единый масштаб нажатия/активации: активированный элемент (активный
/// или нажатый) увеличивается до «нажимного» размера — один масштаб для
/// кнопок инструментов и сегментов-вкладок.
const double kGlassPressedScale = 1.10;

/// Проксимити-нажатие (активация, когда палец рядом с элементом, но не на
/// нём). Выключено: кнопка нажимается только касанием её видимой формы.
bool kGlassProximityPress = false;

/// Общая логика проксимити-нажатия: палец/курсор зажат рядом с элементом
/// (≤16px от его границ) — элемент визуально нажат и активируется в момент,
/// когда выросшая морфой визуальная граница доходит до пальца; проксимити
/// срабатывает только у ближайшего к указателю элемента. Одна реализация
/// для кнопок инструментов и сегментов-вкладок (ранее было две копии).
/// Выключенный элемент (ppEnabled = false) не реагирует и не анимируется —
/// то же правило, что у кнопок инструментов.
mixin ProximityPress<T extends StatefulWidget> on State<T> {
  bool _nearPressed = false;
  bool _nearOutside = false;
  bool _proxFired = false;
  Rect? _pressRect;
  bool _ppDown = false;

  /// Взаимодействие включено: выключенный элемент не реагирует на
  /// проксимити-нажатие и не анимируется.
  bool get ppEnabled;

  /// Радиус притяжения: sigma гейта = ppInfluence/2.5.
  double get ppInfluence;

  /// Буст масштаба морфы для расчёта досягаемости активации.
  double get ppScaleBoost;

  /// Активация элемента.
  void ppActivate();

  /// Визуальная реакция на нажатие (отдельный флаг + перестроение).
  void ppSetPressed(bool down) {
    if (_ppDown == down) return;
    _ppDown = down;
    setState(() {});
  }

  bool get ppPressed => _ppDown;

  @override
  void initState() {
    super.initState();
    MagneticPointer.instance.revision.addListener(ppOnGlobalPointer);
  }

  @override
  void dispose() {
    MagneticPointer.instance.revision.removeListener(ppOnGlobalPointer);
    super.dispose();
  }

  void ppOnGlobalPointer() {
    if (!mounted) return;
    final mp = MagneticPointer.instance;
    if (!kGlassProximityPress || !ppEnabled || !mp.hasPoint) {
      if (_nearPressed) {
        _nearPressed = false;
        _nearOutside = false;
        _proxFired = false;
        _pressRect = null;
        ppSetPressed(false);
      }
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final dx = mp.point.dx < rect.left
        ? rect.left - mp.point.dx
        : (mp.point.dx > rect.right ? mp.point.dx - rect.right : 0.0);
    final dy = mp.point.dy < rect.top
        ? rect.top - mp.point.dy
        : (mp.point.dy > rect.bottom ? mp.point.dy - rect.bottom : 0.0);
    final dist = math.sqrt(dx * dx + dy * dy);
    final near = dist <= 16;
    final isNearest = dist <= mp.nearestDistance + 0.5;
    if (mp.isDown && near && isNearest) {
      if (!_nearPressed) {
        _nearPressed = true;
        _nearOutside = dist > 0.5;
        _proxFired = false;
        _pressRect = rect;
        ppSetPressed(true);
      } else if (!ppPressed) {
        ppSetPressed(true);
      }
      // Активация — в момент, когда выросшая от морфы визуальная граница
      // доходит до точки пальца; sigma — как у морфы: influence/2.5.
      if (_nearOutside && !_proxFired) {
        final base = _pressRect ?? rect;
        final sigma = ppInfluence / 2.5;
        final gate = math.exp(-(dist * dist) / (2 * sigma * sigma));
        final amount = (mp.amount * gate).clamp(0.0, 1.15);
        final center = base.center;
        final v = mp.point - center;
        final len = v.distance;
        final reach = len < 0.5 ? 0.0 : math.min(1.0, len / 36);
        final shiftMag = amount * 3 * 2.2 * reach;
        final shift = len < 0.5 ? Offset.zero : v * (shiftMag / len);
        final scale = math.min(
          1 + ppScaleBoost * 2.4 * amount,
          1 + 18 / math.max(base.width, base.height),
        );
        final visual = Rect.fromCenter(
          center: center + shift,
          width: base.width * scale,
          height: base.height * scale,
        );
        if (visual.inflate(2).contains(mp.point)) {
          _proxFired = true;
          ppActivate();
        }
      }
    } else if (!mp.isDown && _nearPressed) {
      // Быстрый тап: расширение не успело дойти до пальца — срабатываем
      // на отпускании рядом.
      final fire = _nearOutside && !_proxFired && near && isNearest;
      _nearPressed = false;
      _nearOutside = false;
      _proxFired = false;
      _pressRect = null;
      ppSetPressed(false);
      if (fire) ppActivate();
    } else if (_nearPressed && mp.isDown && !near && ppPressed) {
      ppSetPressed(false);
    }
  }
}

class _GlassButtonState extends State<GlassButton>
    with ProximityPress<GlassButton> {
  bool _hover = false;
  bool _focus = false;

  @override
  bool get ppEnabled => _enabled;

  @override
  double get ppInfluence => 36;

  @override
  double get ppScaleBoost => 0.10;

  @override
  void ppActivate() => _activate();

  bool get _enabled => widget.onPressed != null;

  void _activate() => widget.onPressed?.call();

  Widget _icon(double size, Color fg) => widget.glyph != null
      ? SizedBox(
          width: size + 6,
          height: size,
          child: FittedBox(
            child: Text(
              widget.glyph!,
              style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w700,
                color: fg,
                height: 1,
              ),
            ),
          ),
        )
      : widget.iconBuilder != null
      ? widget.iconBuilder!(size, fg)
      : widget.shape == null
      ? Icon(widget.icon, size: size, color: fg)
      : CustomPaint(
          size: Size.square(size),
          painter: ShapeIconPainter(widget.shape!, fg),
        );

  static const dangerFill = Color(0xFFB3261E);
  static const dangerBorder = Color(0xFFE5534B);

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    // сплошная цветная кнопка от фона не зависит и не переключается
    if (widget.active ||
        widget.primary ||
        (_enabled && (widget.danger || widget.glow))) {
      return AdaptiveInk(builder: (context, _) => _buildButton(context, p));
    }
    // голая иконка лежит прямо на карточке, у остальных своя заливка; в
    // лёгком режиме она почти непрозрачная
    final bareIcon = widget.flat && widget.label == null;
    return AdaptiveInk(
      fill: bareIcon
          ? null
          : GlassScope.lightOf(context)
          ? Color.alphaBlend(p.glassFill, _lightBacking(p))
          : p.glassFill,
      builder: _buildButton,
    );
  }

  /// Подложка кнопки в лёгком режиме (без размытия).
  static Color _lightBacking(GlassPalette p) => p.isOverlay
      ? const Color(0xD9123563)
      : p.backgroundBottom.withValues(alpha: 0.85);

  Widget _buildButton(BuildContext context, GlassPalette p) {
    final light = GlassScope.lightOf(context);
    final on = widget.active || widget.primary;
    final tint = widget.tint;
    final size = widget.small ? Dims.roundButtonSmall : Dims.roundButton;
    final iconSize = widget.small ? 18.0 : 20.0;
    final flatIcon = widget.flat && widget.label == null;

    Color fill;
    Color border;
    if (tint != null) {
      fill = tint.withValues(alpha: on ? 0.20 : 0.07);
      border = tint.withValues(alpha: on ? 0.8 : 0.32);
      if (p.isOverlay) fill = Color.alphaBlend(fill, p.glassFill);
    } else if (on) {
      // Активное состояние — сплошной насыщенный синий (Liquid Glass),
      // глянец сверху уже даёт объём; анимируется AnimatedContainer.
      fill = p.activeFill;
      border = p.activeFill;
    } else {
      fill = p.isDark || p.isOverlay
          ? p.glassFill
          : p.glassFill.withValues(alpha: 0.8);
      border = p.glassBorder;
    }
    if (light && !(on && tint == null)) {
      // Сплошной activeBlue в лёгком режиме не размываем подложкой:
      // иначе белый глиф окажется на бледном фоне.
      fill = Color.alphaBlend(fill, _lightBacking(p));
    }
    final hot = (_hover || _focus) && _enabled;
    if (widget.danger && _enabled) {
      fill = hot ? Color.lerp(dangerFill, Colors.white, 0.08)! : dangerFill;
      border = dangerBorder;
    } else if (widget.glow && _enabled) {
      fill = hot ? Color.lerp(p.activeFill, Colors.white, 0.12)! : p.activeFill;
      border = Color.lerp(p.activeFill, Colors.white, hot ? 0.6 : 0.35)!;
    }
    if (flatIcon && !widget.danger && !widget.glow) {
      // Без круглой подложки: прозрачно в покое, плитка при hover/active.
      fill = on
          ? p.activeFill
          : (hot ? p.glassFill.withValues(alpha: 0.65) : Colors.transparent);
      border = Colors.transparent;
    }

    final lightInk = p.text.computeLuminance() > 0.5;
    Color fg;
    if (!_enabled) {
      fg = p.textMuted.withValues(alpha: 0.5);
    } else if (tint != null) {
      fg = Color.lerp(
        tint,
        lightInk ? Colors.white : Colors.black,
        lightInk ? 0.5 : 0.3,
      )!;
    } else if (widget.danger || widget.glow || on) {
      fg = Colors.white;
    } else {
      fg = p.text;
    }

    // глянец: только от активного состояния. Hover/_down множители
    // давали двойной импульс при отпускании (down→up→active), из-за
    // чего снятие выделения мигало дважды; обратная связь нажатия —
    // морф-масштаб и заливка, а не глянец.
    var gloss = p.isDark ? 0.10 : 0.45;
    if (on) gloss *= p.isDark ? 2.4 : 1.5;
    gloss = gloss.clamp(0, 0.9);
    final glossColor = tint != null && on
        ? Color.lerp(Colors.white, tint, 0.25)!
        : Colors.white;

    final hasLabel = widget.label != null;
    final radius = hasLabel ? 40.0 : (flatIcon ? 14.0 : size / 2);
    final br = BorderRadius.circular(radius);

    Widget content = hasLabel
        ? Row(
            mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
            children: [
              _icon(18, fg),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.label!,
                  maxLines: 1,
                  softWrap: widget.labelOverflow != TextOverflow.fade,
                  overflow: widget.labelOverflow,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: 6),
                IconTheme(
                  data: IconThemeData(color: fg, size: 16),
                  child: widget.trailing!,
                ),
              ],
            ],
          )
        : _icon(iconSize, fg);
    final squeezes =
        hasLabel && !widget.expand && widget.labelOverflow == TextOverflow.fade;
    if (squeezes) {
      // Кнопка может стать уже своих полей: вплоть до кружка со значком.
      final full = content;
      content = LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 60
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: full,
              )
            : SizedBox(
                width: box.maxWidth,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: ((box.maxWidth - 18) / 2).clamp(0.0, 16.0),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _icon(18, fg),
                  ),
                ),
              ),
      );
    }

    final Duration d = Motion.of(context, Motion.micro, light: light);
    // Тень — отдельным слоем снаружи: GlassBackdrop обрежет всё внутри
    // себя по радиусу кнопки, а тень обязана выходить за контур.
    //
    // Список теней ВСЕГДА одной длины, а гаснет только АЛЬФА цвета:
    // при lerp списка `BoxShadow.scale` сохраняет альфу, и тень
    // схлопывалась в один кадр (видимое «мигание» свечения при снятии
    // активного состояния). С постоянной длиной альфа ler-ится плавно.
    Color s0Color;
    double s0Alpha;
    double s0Blur;
    double s0Spread;
    Offset s0Offset = Offset.zero;
    double s1Alpha = 0;
    if (widget.glow && _enabled) {
      s0Color = p.activeFill;
      s0Alpha = hot ? 0.85 : 0.55;
      s0Blur = hot ? 26 : 14;
      s0Spread = hot ? 3 : 0.5;
      s1Alpha = hot ? 0.4 : 0;
    } else if (widget.danger && _enabled) {
      s0Color = dangerBorder;
      s0Alpha = hot ? 0.45 : 0;
      s0Blur = 12;
      s0Spread = 0;
    } else {
      s0Color = tint ?? p.activeFill;
      s0Alpha = on && !light ? (tint != null ? 0.3 : 0.55) : 0;
      s0Blur = 16;
      s0Spread = 1;
      s0Offset = on && !light && !p.isDark ? const Offset(0, 3) : Offset.zero;
    }
    final shadows = <BoxShadow>[
      BoxShadow(
        color: s0Color.withValues(alpha: s0Alpha),
        blurRadius: s0Blur,
        spreadRadius: s0Spread,
        offset: s0Offset,
      ),
      BoxShadow(
        color: p.activeFill.withValues(alpha: s1Alpha),
        blurRadius: 44,
        spreadRadius: 6,
      ),
    ];
    final rimWidth = tint != null && on ? 1.3 : 1.0;
    // размер — без анимации (твин между «по содержимому» и фиксированной
    // шириной даёт бесконечность); анимируются только цвета и свежение
    Widget face = AnimatedContainer(
      duration: d,
      curve: Curves.easeOut,
      padding: hasLabel && !squeezes
          ? const EdgeInsets.symmetric(horizontal: 16)
          : EdgeInsets.zero,
      alignment: hasLabel && !widget.expand ? null : Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: br,
        // Саму кромку рисует GlassRim ниже; здесь только её место в раскладке.
        border: Border.all(color: Colors.transparent, width: rimWidth),
      ),
      foregroundDecoration: (light || flatIcon)
          ? null
          : BoxDecoration(
              borderRadius: br,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.42, 0.55, 1],
                colors: [
                  glossColor.withValues(alpha: gloss),
                  glossColor.withValues(alpha: gloss * 0.35),
                  Colors.transparent,
                  Colors.black.withValues(alpha: p.isDark ? 0.28 : 0.10),
                ],
              ),
            ),
      child: hasLabel && !widget.expand
          ? Center(widthFactor: 1, child: content)
          : content,
    );
    // Кромка с переливом; цвет анимируется, как заливка.
    face = TweenAnimationBuilder<Color?>(
      duration: d,
      curve: Curves.easeOut,
      tween: ColorTween(end: border),
      child: face,
      builder: (context, color, child) => GlassRim(
        radius: radius,
        width: rimWidth,
        color: color ?? border,
        unlit: border == p.glassBorder && !p.isDark
            ? p.text.withValues(alpha: 0.16)
            : null,
        glint: _enabled ? (p.isDark ? 0.75 : 1) : 0.4,
        shimmer: !light,
        child: child!,
      ),
    );

    // Мутное стекло под кнопкой — только когда кнопка плавает поверх
    // контента (bare / overlay, σ16). Внутри карточки фон уже размыт
    // самой карточкой: вложенный BackdropFilter на каждой кнопке —
    // лишний GPU-проход на кадр (оптимизация для слабых устройств).
    // Сплошные danger/glow/active размывать нечего — заливка непрозрачная.
    final solidOn = on && tint == null;
    face = GlassBackdrop(
      borderRadius: br,
      sigma: p.isOverlay ? Dims.blurOverlay : Dims.blurButton,
      enabled:
          !widget.danger &&
          !widget.glow &&
          !solidOn &&
          !flatIcon &&
          (widget.blur ?? (p.isOverlay || widget.bare)),
      child: face,
    );
    face = AnimatedContainer(
      duration: d,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: br,
        boxShadow: shadows,
      ),
      child: face,
    );

    face = SizedBox(
      height: size,
      width: widget.width ?? (hasLabel ? null : size),
      child: face,
    );

    // Кольцо фокуса: только в режиме клавиатуры (гайд 6.2).
    final showRing =
        _focus &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    face = AnimatedContainer(
      duration: Motion.micro,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius + 2),
        border: Border.all(
          color: showRing ? p.accent : Colors.transparent,
          width: 2,
          strokeAlign: BorderSide.strokeAlignOutside,
        ),
      ),
      child: face,
    );

    // Магнитное притяжение — СНАРУЖИ кнопки (см. возврат ниже): форма
    // не деформируется, трансформ стабилен и не перемонтирует дерево
    // на середине нажатия. Проксимити-активация — _onGlobalPointer.
    final Widget button = Semantics(
      button: true,
      enabled: _enabled,
      selected: widget.active,
      label: widget.label ?? widget.tooltip,
      child: Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: FocusableActionDetector(
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          enabled: _enabled,
          mouseCursor: _enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onShowHoverHighlight: (v) {
            setState(() => _hover = v);
            widget.onHover?.call(v);
          },
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _activate();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => ppSetPressed(true) : null,
            onTapCancel: () => ppSetPressed(false),
            onTapUp: (_) => ppSetPressed(false),
            onTap: _enabled ? _activate : null,
            onLongPress: widget.onLongPress,
            onSecondaryTap: widget.onLongPress,
            child: face,
          ),
        ),
      ),
    );
    // Активированный (активный или нажатый) элемент увеличивается до
    // «нажимного» размера — единый масштаб нажатия/активации.
    // Раскладка — не меньше 48 dp (гайд 2.3), но касания, наведение и
    // подсказка ловятся только на видимой форме кнопки: нажатие рядом
    // с кнопкой её не нажимает.
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: Dims.minTouch,
        minHeight: Dims.minTouch,
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: AnimatedScale(
          scale: widget.active
              ? widget.activeScale
              : widget.pinnable && ppPressed
              ? kGlassPressedScale
              : 1.0,
          duration: Motion.quick,
          curve: Curves.easeOut,
          child: MagneticMorph(
            maxShift: 3, // сдвиг слабый, рост — сильный (по требованию)
            scaleBoost: 0.10,
            // Радиус притяжения от границ кнопки уменьшен (по требованию):
            // элемент тянется только когда курсор/палец действительно рядом.
            influence: 36,
            enabled: !light && _enabled && widget.pinnable,
            child: button,
          ),
        ),
      ),
    );
  }
}

/// Стеклянный фон с пятнами (гайд 2.5, уровень 1). Статичен.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    final light = GlassScope.lightOf(context);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _BackgroundPainter(p, light),
        size: Size.infinite,
      ),
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  _BackgroundPainter(this.p, this.light);
  final GlassPalette p;
  final bool light;

  // Точки пятен aurora (гайд 2.5): синий, фиолетовый, розовый.
  static const _blobSpots = [
    Offset(0.15, 0.12),
    Offset(0.85, 0.30),
    Offset(0.40, 0.90),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // Диагональный градиент + радиальные пятна. Пятна — радиальными
    // градиентами, а не blur-фильтром: один дешёвый fill на пятно,
    // перерисовка редкая (фон статичен и под RepaintBoundary).
    final mid = Color.lerp(p.backgroundTop, p.backgroundBottom, 0.5)!;
    final top = Color.lerp(mid, Colors.white, p.isDark ? 0.05 : 0.10)!;
    final bottom = Color.lerp(mid, Colors.black, p.isDark ? 0.10 : 0.04)!;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          [top, bottom],
        ),
    );
    final blobRadius = 0.55 * math.min(size.width, size.height);
    for (var i = 0; i < p.blobs.length && i < _blobSpots.length; i++) {
      final spot = _blobSpots[i];
      final center = Offset(size.width * spot.dx, size.height * spot.dy);
      final blob = p.blobs[i];
      canvas.drawCircle(
        center,
        blobRadius,
        Paint()
          ..shader = ui.Gradient.radial(center, blobRadius, [
            blob,
            blob.withValues(alpha: 0),
          ]),
      );
    }
  }

  @override
  bool shouldRepaint(_BackgroundPainter old) =>
      old.p != p || old.light != light;
}

/// Сегментированный переключатель (гайд 2.3).
class GlassSegmented<T> extends StatelessWidget {
  const GlassSegmented({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.iconBuilder,
  });

  final T value;
  final List<({T value, IconData icon, String label, bool showLabel})> items;
  final ValueChanged<T> onChanged;

  /// Свой рисунок значка сегмента; тогда `icon` в [items] не используется.
  final Widget Function(T value, double size, Color color)? iconBuilder;

  /// Включён ли переключатель: выключенные сегменты не реагируют и не
  /// анимируются (правило кнопок инструментов).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    // Фон трека убран (по требованию пользователя): остаётся только
    // раскладка сегментов — выбранный рисует собственную заливку и
    // свечение, без общего стеклянного трека и бэкдропа.
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final it in items)
            Flexible(
              child: _SegmentedSegment(
                icon: it.icon,
                iconBuilder: iconBuilder == null
                    ? null
                    : (size, color) => iconBuilder!(it.value, size, color),
                label: it.label,
                showLabel: it.showLabel,
                selected: it.value == value,
                enabled: enabled,
                onSelect: () => onChanged(it.value),
              ),
            ),
        ],
      ),
    );
  }
}

/// Один сегмент переключателя: как кнопка — тянется к указателю
/// (сдвиг+рост, без деформации) и активируется при близости пальца:
/// когда выросшая граница сегмента доходит до точки нажатия.
/// Попадания точно по сегменту — обычный InkWell onTap.
class _SegmentedSegment extends StatefulWidget {
  const _SegmentedSegment({
    required this.icon,
    this.iconBuilder,
    required this.label,
    required this.showLabel,
    required this.selected,
    this.enabled = true,
    required this.onSelect,
  });

  final IconData icon;
  final GlassIconBuilder? iconBuilder;
  final String label;
  final bool showLabel;
  final bool selected;
  final VoidCallback onSelect;

  /// Включён ли сегмент: выключенный не реагирует на проксимити-нажатие
  /// и не анимируется — правило, взятое с кнопок инструментов.
  final bool enabled;

  @override
  State<_SegmentedSegment> createState() => _SegmentedSegmentState();
}

class _SegmentedSegmentState extends State<_SegmentedSegment>
    with ProximityPress<_SegmentedSegment> {
  @override
  bool get ppEnabled => widget.enabled;

  @override
  double get ppInfluence => 24;

  @override
  double get ppScaleBoost => 0.16;

  @override
  void ppActivate() => widget.onSelect();

  @override
  Widget build(BuildContext context) => AdaptiveInk(builder: _buildSegment);

  Widget _buildSegment(BuildContext context, GlassPalette p) {
    final selected = widget.selected;
    // Выключенный сегмент: приглушённый глиф и подпись, без свечения и
    // морфы — то же правило disabled, что у кнопок инструментов.
    final enabled = widget.enabled;
    // Единый источник анимации выбора/нажатия: цвет глифа и подписи,
    // размер и подложка интерполируются одной кривой, поэтому ничего не
    // переключается мгновенно (вкладки не мигают при деактивации
    // предыдущего элемента).
    return TweenAnimationBuilder<double>(
      duration: Motion.quick,
      curve: Curves.easeOut,
      // begin == end на монтировании: выбранный сегмент сразу в своём
      // виде (без вступительной анимации); при смене цели твин
      // интерполирует от текущего значения — без мгновенных скачков.
      tween: Tween<double>(
        begin: ppPressed ? 1 : (widget.selected ? 1 : 0),
        end: (selected || ppPressed) ? 1 : 0,
      ),
      builder: (context, v, _) {
        final fg = !enabled
            ? p.textMuted.withValues(alpha: 0.5)
            : Color.lerp(p.text, Colors.white, v)!;
        final fill = Color.lerp(Colors.transparent, p.activeFill, v)!;
        return Semantics(
          button: true,
          selected: selected,
          enabled: enabled,
          label: widget.label,
          child: Tooltip(
            message: widget.label,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: enabled ? widget.onSelect : null,
              // Выбранный (активированный) или нажатый сегмент увеличивается
              // до «нажимного» размера — тот же масштаб, что у кнопок;
              // рост идёт из общего твина v (без второго источника).
              child: Transform.scale(
                scale: 1 + (kGlassPressedScale - 1) * v,
                child: MagneticMorph(
                  enabled: enabled,
                  maxShift: 3,
                  scaleBoost: 0.16,
                  // радиус притяжения вкладок меньше, чем у кнопок
                  influence: 24,
                  child: AnimatedContainer(
                    duration: Motion.quick,
                    curve: Curves.easeOut,
                    constraints: const BoxConstraints(
                      minHeight: 40,
                      minWidth: 40,
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.showLabel ? 14 : 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      // Выбранный включённый сегмент — сплошной синий, как
                      // тогглы на референсе; целевые значения задаёт твин v
                      // (без мгновенных переключений), AnimatedContainer
                      // сглаживает переход.
                      color: fill,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: fill),
                      boxShadow: v > 0.01
                          ? [
                              BoxShadow(
                                color: p.activeFill.withValues(alpha: 0.5 * v),
                                blurRadius: 16,
                                spreadRadius: 1,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        widget.iconBuilder?.call(18, fg) ??
                            Icon(widget.icon, size: 18, color: fg),
                        if (widget.showLabel) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: fg,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Появление «лесенкой» (гайд 4.2): fade + сдвиг снизу на 25 % + масштаб 0.85.
class StaggerIn extends StatefulWidget {
  const StaggerIn({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<StaggerIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _a;

  @override
  void initState() {
    super.initState();
    // задержка — частью анимации, без таймеров
    final total = widget.delay + Motion.panel;
    _c = AnimationController(vsync: this, duration: total);
    final start = widget.delay.inMicroseconds / total.inMicroseconds;
    _a = CurvedAnimation(
      parent: _c,
      curve: Interval(start, 1, curve: Motion.panelIn),
    );
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced =
        MediaQuery.disableAnimationsOf(context) || GlassScope.lightOf(context);
    if (reduced) {
      // Отключённые анимации / лёгкий режим: Appearance мгновенно (fade ≤150 ms
      // по DESIGN §4 — не 280 мс панели).
      return Opacity(opacity: 1.0, child: widget.child);
    }
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) => Opacity(
        opacity: _a.value,
        child: FractionalTranslation(
          translation: Offset(0, 0.25 * (1 - _a.value)),
          child: Transform.scale(scale: 0.85 + 0.15 * _a.value, child: child),
        ),
      ),
      child: widget.child,
    );
  }
}

/// Заголовок секции панели (13 w600 textMuted).
class PanelLabel extends StatelessWidget {
  const PanelLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: p.textMuted,
        ),
      ),
    );
  }
}
