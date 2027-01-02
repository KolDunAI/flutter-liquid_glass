import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'adaptive_ink.dart';
import 'glass.dart';
import 'glass_dialog.dart';
import 'glass_rim.dart';
import 'liquid_surface.dart';
import 'palette.dart';
import 'slide_select.dart';

/// Стекло, на которое можно нажать: плитка, поле, строка. Общая основа
/// остальных элементов этого файла.
class GlassTile extends StatelessWidget {
  const GlassTile({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onDoubleTap,
    this.onSecondaryTap,
    this.selected = false,
    this.danger = false,
    this.enabled = true,
    this.radius = Dims.fieldRadius,
    this.padding = EdgeInsets.zero,
    this.color,
    this.strength = 1,
    this.tooltip,
    this.semanticsLabel,
  });

  final Widget child;
  final VoidCallback? onTap, onLongPress, onDoubleTap, onSecondaryTap;
  final bool selected, danger, enabled;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// Цвет стекла вместо обычного.
  final Color? color;

  /// Сила стекла: меньше 1 — тоньше, для плитки среди многих таких же.
  final double strength;
  final String? tooltip, semanticsLabel;

  @override
  Widget build(BuildContext context) => enabled && onTap != null
      ? SlideTarget(onActivate: onTap!, builder: _build)
      : _build(context, false);

  Widget _build(BuildContext context, bool over) {
    final selected = this.selected || over;
    final p = GlassScope.paletteOf(context);
    final light = GlassScope.lightOf(context);
    final material = light
        ? GlassMaterial.raw
        : danger
        ? GlassMaterial.danger
        : selected || color != null
        ? GlassMaterial.tinted
        : GlassMaterial.button;
    Color tone(GlassPalette p) => danger
        ? kGlassDanger
        : color ?? (selected ? p.activeFill : p.glassFill);
    final fill = material.fill(tone(p), dark: p.isDark);
    Widget tile = AdaptiveInk(
      fill: fill.withValues(alpha: fill.a * strength),
      builder: (context, p) {
        final ink = enabled ? p.text : p.textMuted.withValues(alpha: 0.62);
        return LiquidSurface(
          radius: radius,
          color: tone(p),
          material: material,
          dark: p.isDark,
          plain: light,
          rim: light ? p.glassBorder : null,
          opacity: (enabled ? 1 : 0.6) * (selected ? 1 : strength),
          halo: (danger ? kGlassDanger : p.activeFill).withValues(
            alpha: selected && enabled ? 1 : 0,
          ),
          haloBlur: 12,
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(radius),
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: enabled ? onTap : null,
              onLongPress: enabled ? onLongPress : null,
              onDoubleTap: enabled ? onDoubleTap : null,
              onSecondaryTap: enabled ? onSecondaryTap : null,
              child: Padding(
                padding: padding,
                child: IconTheme.merge(
                  data: IconThemeData(color: ink),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: ink),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    if (tooltip != null) tile = Tooltip(message: tooltip!, child: tile);
    if (semanticsLabel != null) {
      tile = Semantics(
        button: onTap != null,
        selected: this.selected,
        enabled: enabled,
        label: semanticsLabel,
        child: tile,
      );
    }
    return tile;
  }
}

/// Кнопка с одной подписью: действия диалога. [primary] — главное. Без
/// действия ([onPressed] — null) не показывается.
class GlassTextButton extends StatelessWidget {
  const GlassTextButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.danger = false,
    this.showDisabled = false,
  });

  /// Показывать ли кнопку, которую сейчас нельзя нажать.
  final bool showDisabled;
  final Widget child;
  final Widget? icon;
  final VoidCallback? onPressed;
  final bool primary, danger;

  @override
  Widget build(BuildContext context) => onPressed == null && !showDisabled
      ? const SizedBox.shrink()
      : Semantics(
          button: true,
          enabled: onPressed != null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Dims.minTouch),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: GlassTile(
                radius: 20,
                onTap: onPressed,
                enabled: onPressed != null,
                selected: primary && onPressed != null,
                danger: danger && onPressed != null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 40,
                    minWidth: 64,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (icon != null) ...[
                          IconTheme.merge(
                            data: const IconThemeData(size: 18),
                            child: icon!,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: DefaultTextStyle.merge(
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                            child: child,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
}

/// Переключатель: капля стекла переезжает по стеклянной дорожке.
class GlassSwitch extends StatelessWidget {
  const GlassSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final light = GlassScope.lightOf(context);
    final on = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: on ? () => onChanged!(!value) : null,
        onHorizontalDragEnd: on
            ? (d) {
                final v = d.primaryVelocity ?? 0;
                if (v != 0 && (v > 0) != value) onChanged!(v > 0);
              }
            : null,
        child: FocusableActionDetector(
          enabled: on,
          mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                onChanged?.call(!value);
                return null;
              },
            ),
          },
          child: SizedBox(
            width: 60,
            height: Dims.minTouch,
            child: Center(
              child: LensGroup(
                onlyIfNone: true,
                child: AdaptiveInk(
                  builder: (context, p) {
                    final track =
                        (value ? GlassMaterial.tinted : GlassMaterial.button)
                            .fill(
                              value ? p.activeFill : p.glassFill,
                              dark: p.isDark,
                            );
                    return SizedBox(
                      width: 56,
                      height: 30,
                      child: LiquidSurface(
                        radius: 15,
                        color: value ? p.activeFill : p.glassFill,
                        material: value
                            ? GlassMaterial.tinted
                            : GlassMaterial.button,
                        dark: p.isDark,
                        plain: light,
                        opacity: on ? 1 : 0.5,
                        child: AnimatedAlign(
                          duration: Motion.of(context, Motion.standard),
                          curve: Curves.easeOutBack,
                          alignment: value
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: SizedBox(
                              width: 32,
                              height: 24,
                              child: LiquidSurface(
                                radius: 12,
                                color: Colors.white,
                                material: GlassMaterial.tinted,
                                dark: p.isDark,
                                plain: light,
                                underlay: (
                                  rect: Rect.fromLTWH(
                                    value ? -21 : -3,
                                    -3,
                                    56,
                                    30,
                                  ),
                                  radius: 15,
                                  split: 0,
                                  left: track,
                                  right: track,
                                ),

                                opacity: on ? 1 : 0.5,
                                glint: 1.4,
                                shadow: p.shadow,
                                shadowBlur: 5,
                                shadowOffset: 1,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Флажок.
class GlassCheckbox extends StatelessWidget {
  const GlassCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.checkIcon,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final GlassIconBuilder? checkIcon;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: value,
    enabled: onChanged != null,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: SizedBox.square(
            dimension: 24,
            child: GlassTile(
              radius: 8,
              selected: value,
              enabled: onChanged != null,
              onTap: onChanged == null ? null : () => onChanged!(!value),
              child: Builder(
                builder: (context) {
                  final ink = IconTheme.of(context).color!;
                  return AnimatedScale(
                    scale: value ? 1 : 0,
                    duration: Motion.of(context, Motion.micro),
                    child: Center(
                      child:
                          checkIcon?.call(17, ink) ??
                          Icon(Icons.check, size: 17, color: ink),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Вариант из набора: капсула с подписью.
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GlassTile(
      radius: 18,
      selected: selected,
      enabled: onSelected != null,
      onTap: onSelected == null ? null : () => onSelected!(!selected),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        // у края прокрутки капсула сужается до кружка
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        child: label,
      ),
    ),
  );
}

/// Стеклянная подложка поля ввода: сам `TextField` — без своей рамки
/// (`InputDecoration.collapsed`). [focused] подсвечивает контур.
class GlassField extends StatelessWidget {
  const GlassField({
    super.key,
    required this.child,
    this.focused = false,
    this.radius = Dims.fieldRadius,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  });

  final Widget child;
  final bool focused;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final light = GlassScope.lightOf(context);
    return LiquidSurface(
      radius: radius,
      color: p.glassFill,
      dark: p.isDark,
      plain: light,
      material: light ? GlassMaterial.raw : GlassMaterial.button,
      rim: focused ? p.accent : (light ? p.glassBorder : null),
      rimWidth: focused ? 1.6 : null,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Поле ввода на стекле.
class GlassTextField extends StatefulWidget {
  const GlassTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.hint,
    this.label,
    this.minLines,
    this.maxLines = 1,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.textAlign = TextAlign.start,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.prefix,
    this.style,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  });

  final bool enabled;

  /// Слева в самом поле: значок или короткая подпись.
  final Widget? prefix;
  final TextStyle? style;
  final EdgeInsetsGeometry padding;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hint, label;
  final int? minLines, maxLines;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextAlign textAlign;
  final ValueChanged<String>? onChanged, onSubmitted;

  @override
  State<GlassTextField> createState() => _GlassTextFieldState();
}

class _GlassTextFieldState extends State<GlassTextField> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final w = widget;
    final field = ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => GlassField(
        focused: _focus.hasFocus,
        padding: w.padding,
        child: w.prefix == null
            ? child!
            : Row(
                children: [
                  w.prefix!,
                  const SizedBox(width: 10),
                  Expanded(child: child!),
                ],
              ),
      ),
      child: TextField(
        enabled: w.enabled,
        controller: w.controller,
        focusNode: _focus,
        autofocus: w.autofocus,
        minLines: w.minLines,
        maxLines: w.maxLines,
        keyboardType: w.keyboardType,
        textInputAction: w.textInputAction,
        textAlign: w.textAlign,
        style: TextStyle(
          color: w.enabled ? p.text : p.textMuted,
          fontSize: 15,
        ).merge(w.style),
        cursorColor: p.accent,
        decoration: InputDecoration.collapsed(
          hintText: w.hint,
          hintStyle: TextStyle(color: p.textMuted),
        ),
        onChanged: w.onChanged,
        onSubmitted: w.onSubmitted,
      ),
    );
    if (w.label == null) return field;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [PanelLabel(w.label!), field],
    );
  }
}

/// Образец цвета, миниатюра: само изображение непрозрачно, стеклянная у
/// него кромка с бликом. Кромка двойная, снаружи тёмная линия, внутри
/// светлая: белое видно на белом, чёрное на чёрном. [selected] — толще и
/// цветом выделения.
class GlassSwatch extends StatelessWidget {
  const GlassSwatch({
    super.key,
    required this.child,
    this.radius = 8,
    this.selected = false,
    this.width,
    this.height,
  });

  /// Образец одного цвета.
  GlassSwatch.color(
    Color color, {
    super.key,
    this.radius = 8,
    this.selected = false,
    this.width,
    this.height,
  }) : child = ColoredBox(color: color, child: const SizedBox.expand());

  final Widget child;
  final double radius;
  final bool selected;
  final double? width, height;

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    const line = 1.0;
    final inner = selected ? radius : math.max(0.0, radius - line);
    final body = GlassRim(
      radius: inner,
      color: selected ? p.accent : const Color(0x80FFFFFF),
      width: selected ? 2.2 : 1.2,
      glint: 1.4,
      dark: p.isDark,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(inner),
        child: child,
      ),
    );
    return SizedBox(
      width: width,
      height: height,
      child: selected
          ? body
          : DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: const Color(0x73000000)),
              ),
              child: Padding(padding: const EdgeInsets.all(line), child: body),
            ),
    );
  }
}

/// Ход работы: цветное стекло заполняет стеклянную трубку. [value] null —
/// сколько осталось, неизвестно: капля ходит из конца в конец.
class GlassProgress extends StatefulWidget {
  const GlassProgress({super.key, this.value});
  final double? value;

  @override
  State<GlassProgress> createState() => _GlassProgressState();
}

class _GlassProgressState extends State<GlassProgress>
    with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  void _sync() {
    final run =
        widget.value == null && !MediaQuery.disableAnimationsOf(context);
    if (run && !_run.isAnimating) _run.repeat(reverse: true);
    if (!run) _run.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(GlassProgress old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final light = GlassScope.lightOf(context);
    final v = widget.value?.clamp(0.0, 1.0);
    Widget tube(Color color, GlassMaterial m, Widget child) => LiquidSurface(
      radius: 5,
      color: color,
      material: m,
      dark: p.isDark,
      plain: light,
      blur: 0,
      child: child,
    );
    return Semantics(
      value: v == null ? null : '${(v * 100).round()}%',
      child: SizedBox(
        height: 10,
        child: tube(
          p.glassFill,
          GlassMaterial.button,
          AnimatedBuilder(
            animation: _run,
            builder: (context, child) => FractionallySizedBox(
              alignment: v == null
                  ? Alignment(Curves.easeInOut.transform(_run.value) * 2 - 1, 0)
                  : Alignment.centerLeft,
              widthFactor: v == null ? 0.3 : (v == 0 ? 0.0001 : v),
              child: child,
            ),
            child: tube(
              p.accent,
              GlassMaterial.tinted,
              const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Сообщение внизу экрана на стекле вместо сплошной плашки.
SnackBar glassSnackBar(
  String text, {
  Duration duration = const Duration(seconds: 4),
}) => SnackBar(
  duration: duration,
  behavior: SnackBarBehavior.floating,
  backgroundColor: const Color(0x00000000),
  elevation: 0,
  padding: EdgeInsets.zero,
  content: Center(
    child: Builder(
      builder: (context) => GlassCard(
        clear: true,
        radius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: GlassScope.paletteOf(context).text,
          ),
        ),
      ),
    ),
  ),
);

/// Выбор из списка: стеклянное поле, которое открывает стеклянное меню.
class GlassDropdown<T> extends StatelessWidget {
  const GlassDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.semanticsLabel,
  });

  final T value;
  final List<(T, String)> items;
  final ValueChanged<T>? onChanged;
  final String? semanticsLabel;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height + 4));
    // номер вместо значения: само значение может быть null
    final picked = await showGlassMenu<int>(context, at, [
      for (final (i, (v, label)) in items.indexed)
        GlassMenuItem(value: i, label: label, checked: v == value),
    ]);
    if (picked != null) onChanged?.call(items[picked].$1);
  }

  @override
  Widget build(BuildContext context) => Builder(
    builder: (context) => GlassTile(
      semanticsLabel: semanticsLabel,
      enabled: onChanged != null,
      radius: 14,
      onTap: onChanged == null ? null : () => _open(context),
      padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
      child: Row(
        children: [
          Expanded(
            child: Text(
              items
                  .firstWhere((e) => e.$1 == value, orElse: () => items.first)
                  .$2,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          CustomPaint(
            size: const Size(12, 14),
            painter: _Chevrons(GlassScope.paletteOf(context).textMuted),
          ),
        ],
      ),
    ),
  );
}

class _Chevrons extends CustomPainter {
  _Chevrons(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final c = s.width / 2;
    canvas.drawPath(
      Path()
        ..moveTo(c - 3.5, s.height * 0.36)
        ..lineTo(c, s.height * 0.36 - 3.5)
        ..lineTo(c + 3.5, s.height * 0.36)
        ..moveTo(c - 3.5, s.height * 0.64)
        ..lineTo(c, s.height * 0.64 + 3.5)
        ..lineTo(c + 3.5, s.height * 0.64),
      paint,
    );
  }

  @override
  bool shouldRepaint(_Chevrons old) => old.color != color;
}
