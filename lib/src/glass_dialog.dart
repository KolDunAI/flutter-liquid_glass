import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/rendering.dart' show SingleChildLayoutDelegate;
import 'package:material_ui/material_ui.dart';

import 'edge_melt.dart' show MeltEdges;
import 'glass.dart';
import 'palette.dart';

/// Стеклянный диалог вместо AlertDialog / SimpleDialog: размытая подложка,
/// «solid»-стекло, заголовок и кнопки закреплены, содержимое прокручивается,
/// когда не помещается (маленький экран, открытая клавиатура).
///
/// Открывается по центру; за заголовок его можно перетащить, если не
/// выключить [draggable]. Окно может уйти за левый, правый и нижний край,
/// но заголовок всегда остаётся под рукой.
class GlassDialog extends StatefulWidget {
  const GlassDialog({
    super.key,
    this.title,
    this.content,
    this.children,
    this.actions,
    this.contentPadding,
    this.insetPadding,
    this.maxWidth = 460,
    this.scrollable = true,
    this.rim = false,
    this.clear = false,
    this.draggable = true,
    // совместимость с AlertDialog: игнорируются
    this.backgroundColor,
  });

  final Widget? title;
  final Widget? content;

  /// Как у SimpleDialog: список пунктов.
  final List<Widget>? children;
  final List<Widget>? actions;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsets? insetPadding;
  final double maxWidth;
  final bool scrollable;

  /// Кромка с бликом, см. [GlassCard.rim].
  final bool rim;

  /// Прозрачное стекло: сквозь диалог видно то, что он меняет.
  final bool clear;

  /// Перетаскивается ли окно за заголовок.
  final bool draggable;
  final Color? backgroundColor;

  @override
  State<GlassDialog> createState() => _GlassDialogState();
}

class _GlassDialogState extends State<GlassDialog> {
  final _area = GlobalKey();
  final _window = GlobalKey();

  /// Левый верхний угол окна; null, пока его не двигали (оно по центру).
  Offset? _at;
  Offset _grab = Offset.zero;

  void _dragStart(DragStartDetails d) {
    final area = _area.currentContext!.findRenderObject()! as RenderBox;
    final window = _window.currentContext!.findRenderObject()! as RenderBox;
    // от места, где окно видно, а не от [_at]: оно могло упереться в край
    _grab =
        window.localToGlobal(Offset.zero, ancestor: area) -
        area.globalToLocal(d.globalPosition);
  }

  void _dragUpdate(DragUpdateDetails d) {
    final area = _area.currentContext!.findRenderObject()! as RenderBox;
    setState(() => _at = area.globalToLocal(d.globalPosition) + _grab);
  }

  Widget _header(GlassPalette p) {
    final title = widget.title;
    final header = title == null
        ? const SizedBox(height: 14)
        : Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: p.text,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
              child: title,
            ),
          );
    if (!widget.draggable) return header;
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // окно держится за ту точку, на которую нажали
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: _dragStart,
        onPanUpdate: _dragUpdate,
        child: header,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final mq = MediaQuery.of(context);
    final inset =
        widget.insetPadding ??
        const EdgeInsets.symmetric(horizontal: 20, vertical: 24);
    final textStyle = TextStyle(color: p.text, fontSize: 14, height: 1.35);
    Widget body = DefaultTextStyle.merge(
      style: textStyle,
      child: Padding(
        padding:
            widget.contentPadding ?? const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child:
            widget.content ??
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: widget.children ?? const [],
            ),
      ),
    );
    if (widget.scrollable)
      body = Flexible(
        child: MeltEdges(
          child: Scrollbar(child: SingleChildScrollView(child: body)),
        ),
      );
    return TweenAnimationBuilder<EdgeInsets>(
      tween: EdgeInsetsTween(end: mq.viewInsets + inset),
      duration: const Duration(milliseconds: 100),
      curve: Curves.decelerate,
      builder: (context, margin, child) => CustomSingleChildLayout(
        key: _area,
        delegate: _WindowLayout(
          at: _at,
          margin: margin,
          typing: mq.viewInsets.bottom > 0,
        ),
        child: child,
      ),
      child: MediaQuery.removeViewInsets(
        removeLeft: true,
        removeTop: true,
        removeRight: true,
        removeBottom: true,
        context: context,
        child: KeyedSubtree(
          key: _window,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: 260,
              maxWidth: widget.maxWidth,
            ),
            child: Material(
              type: MaterialType.transparency,
              // Размытие подложки (σ18) делает сам solid-GlassCard —
              // второй фильтр поверх только утяжелял бы картинку.
              child: GlassCard(
                solid: true,
                clear: widget.clear,
                padding: const EdgeInsets.only(bottom: 14),
                child: IconTheme.merge(
                  data: IconThemeData(color: p.text),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(p),
                      body,
                      if (widget.actions != null && widget.actions!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 6,
                            children: widget.actions!,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ставит окно по центру или туда, куда его перетащили.
class _WindowLayout extends SingleChildLayoutDelegate {
  const _WindowLayout({
    required this.at,
    required this.margin,
    required this.typing,
  });

  /// Сколько окна остаётся на экране, когда его уводят за край.
  static const _keep = Size(96, 56);

  final Offset? at;

  /// Отступы от краёв вместе с клавиатурой.
  final EdgeInsets margin;

  /// Открыта клавиатура: окно целиком держится над ней.
  final bool typing;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.deflate(margin).loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final at = this.at;
    if (at == null) {
      return margin.topLeft +
          Alignment.center.alongOffset(
            margin.deflateSize(size) - child as Offset,
          );
    }
    final bottom = typing
        ? size.height - margin.bottom - child.height
        : size.height - _keep.height;
    final side = math.min(_keep.width, child.width);
    return Offset(
      at.dx.clamp(
        side - child.width,
        math.max(side - child.width, size.width - side),
      ),
      at.dy.clamp(0, math.max(0, bottom)),
    );
  }

  @override
  bool shouldRelayout(_WindowLayout old) =>
      old.at != at || old.margin != margin || old.typing != typing;
}

/// Пункт стеклянного меню.
class GlassMenuItem<T> {
  const GlassMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.iconBuilder,
    this.checkIcon,
    this.danger = false,
    this.enabled = true,
    this.checked = false,
  });

  /// Заголовок (не нажимается).
  const GlassMenuItem.header(this.label, {this.icon, this.iconBuilder})
    : value = null,
      checkIcon = null,
      danger = false,
      enabled = false,
      checked = false;

  final T? value;
  final String label;
  final IconData? icon;

  /// Свой рисунок значка вместо [icon].
  final GlassIconBuilder? iconBuilder;

  /// Своя галочка вместо стандартной.
  final GlassIconBuilder? checkIcon;

  /// Красный пункт («Снять выделение», «Удалить»).
  final bool danger;
  final bool enabled;

  /// Текущий вариант (галочка).
  final bool checked;
}

/// Стеклянное всплывающее меню у точки [global] (вместо showMenu):
/// прокручивается, если пунктов больше, чем помещается.
Future<T?> showGlassMenu<T>(
  BuildContext context,
  Offset global,
  List<GlassMenuItem<T>> items, {
  double width = 248,
  bool rim = false,
}) {
  // недоступные пункты не показываются, меню без пунктов не открывается
  items = [
    for (final it in items)
      if (it.enabled || it.value == null) it,
  ];
  if (!items.any((it) => it.enabled)) return Future.value();
  final palette = GlassScope.paletteOf(context);
  final light = GlassScope.lightOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Закрыть меню',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, a1, a2) {
      final size = MediaQuery.of(ctx).size;
      final pad = MediaQuery.of(ctx).padding;
      const rowH = 44.0;
      final want = items.length * rowH + 16;
      final maxH = (size.height - pad.vertical - 24).clamp(120.0, 560.0);
      final h = want.clamp(0.0, maxH);
      var x = global.dx;
      var y = global.dy;
      if (x + width > size.width - 8) x = size.width - 8 - width;
      if (y + h > size.height - pad.bottom - 8)
        y = size.height - pad.bottom - 8 - h;
      x = x.clamp(8.0, size.width);
      y = y.clamp(pad.top + 8, size.height);
      return GlassScope(
        palette: palette,
        light: light,
        child: Stack(
          children: [
            Positioned(
              left: x,
              top: y,
              width: width,
              height: h,
              child: Material(
                type: MaterialType.transparency,
                // Размытие подложки делает сам solid-GlassCard (σ18).
                child: GlassCard(
                  solid: true,
                  radius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: MeltEdges(
                    child: Scrollbar(
                      child: ListView(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        children: [
                          for (final it in items)
                            _GlassMenuRow<T>(item: it, height: rowH),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
    transitionBuilder: (ctx, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: ScaleTransition(
        scale: Tween(begin: 0.96, end: 1.0).animate(a),
        alignment: Alignment.topLeft,
        child: child,
      ),
    ),
  );
}

class _GlassMenuRow<T> extends StatelessWidget {
  const _GlassMenuRow({required this.item, required this.height});
  final GlassMenuItem<T> item;
  final double height;

  static const danger = Color(0xFFE5534B);

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final header = item.value == null;
    final color = !item.enabled && !header
        ? p.textMuted.withValues(alpha: 0.5)
        : item.danger
        ? danger
        : p.text;
    final row = SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            if (item.iconBuilder != null || item.icon != null) ...[
              item.iconBuilder?.call(18, color) ??
                  Icon(item.icon, size: 18, color: color),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: header || item.danger
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
            ),
            if (item.checked)
              item.checkIcon?.call(18, p.accent) ??
                  Icon(Icons.check, size: 18, color: p.accent),
          ],
        ),
      ),
    );
    if (header) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          Divider(height: 1, color: p.glassBorder),
        ],
      );
    }
    return InkWell(
      onTap: item.enabled ? () => Navigator.of(context).pop(item.value) : null,
      child: row,
    );
  }
}
