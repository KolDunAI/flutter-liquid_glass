import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'edge_melt.dart';
import 'glass.dart';
import 'glass_controls.dart';
import 'glass_slider.dart';
import 'glass_tuning.dart';
import 'palette.dart';

/// Показывает панель настройки стекла поверх всего приложения, включая
/// диалоги: поставить в `MaterialApp.builder` над содержимым, внутри
/// [GlassScope] и `MagneticPointerHost`. Открывается через [open].
class GlassTuningHost extends StatefulWidget {
  const GlassTuningHost({super.key, required this.child});
  final Widget child;

  /// Открыта ли панель.
  static final ValueNotifier<bool> open = ValueNotifier(false);

  @override
  State<GlassTuningHost> createState() => _GlassTuningHostState();
}

class _GlassTuningHostState extends State<GlassTuningHost> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (_) => const _Floating(),
  );

  @override
  void dispose() {
    _entry
      ..remove()
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      // свой Overlay: подсказкам и полям панели он нужен, а навигатор ниже
      Positioned.fill(
        child: ValueListenableBuilder(
          valueListenable: GlassTuningHost.open,
          builder: (_, open, child) => Offstage(offstage: !open, child: child),
          child: Overlay(initialEntries: [_entry]),
        ),
      ),
    ],
  );
}

class _Floating extends StatefulWidget {
  const _Floating();

  @override
  State<_Floating> createState() => _FloatingState();
}

class _FloatingState extends State<_Floating> {
  Offset? _at;
  bool _folded = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: GlassTuningHost.open,
    builder: (context, open, _) => !open
        ? const SizedBox.shrink()
        : LayoutBuilder(
            builder: (context, box) {
              final safe = MediaQuery.paddingOf(context);
              final w = math.min(380.0, box.maxWidth - 16);
              final h = _folded
                  ? 60.0
                  : math.min(420.0, math.max(220.0, box.maxHeight * 0.45));
              final right = math.max(8.0, box.maxWidth - w - 8);
              final bottom = math.max(
                safe.top + 8,
                box.maxHeight - h - safe.bottom - 8,
              );
              final at = _at ?? Offset(right, bottom);
              return Stack(
                children: [
                  Positioned(
                    left: at.dx.clamp(8.0, right),
                    top: at.dy.clamp(safe.top + 8, bottom),
                    width: w,
                    height: h,
                    child: Material(
                      type: MaterialType.transparency,
                      child: GlassTuningPanel(
                        folded: _folded,
                        onFold: () => setState(() => _folded = !_folded),
                        onClose: () => GlassTuningHost.open.value = false,
                        onDrag: (d) => setState(() {
                          _at =
                              Offset(
                                at.dx.clamp(8.0, right),
                                at.dy.clamp(safe.top + 8, bottom),
                              ) +
                              d;
                        }),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
  );
}

/// Слайдеры всех [GlassParam]. Меняют вид сразу; «Копировать» кладёт в буфер
/// обмена текст [GlassTuning.toText], «Вставить» читает его оттуда.
class GlassTuningPanel extends StatefulWidget {
  const GlassTuningPanel({
    super.key,
    this.folded = false,
    this.onFold,
    this.onClose,
    this.onDrag,
  });

  final bool folded;
  final VoidCallback? onFold, onClose;
  final ValueChanged<Offset>? onDrag;

  @override
  State<GlassTuningPanel> createState() => _GlassTuningPanelState();
}

class _GlassTuningPanelState extends State<GlassTuningPanel> {
  GlassParamGroup _group = GlassParamGroup.lens;
  String? _note;

  bool get _ru =>
      WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'ru';
  String _t(String en, String ru) => _ru ? ru : en;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: GlassTuning.instance.toText()));
    _say(_t('Copied', 'Скопировано'));
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    _say(
      GlassTuning.instance.load(text)
          ? _t('Applied', 'Применено')
          : _t('No values in the clipboard', 'В буфере нет значений'),
    );
  }

  void _say(String s) {
    if (mounted) setState(() => _note = s);
  }

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final title = _t('Glass settings', 'Настройка стекла');
    final header = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: widget.onDrag == null
          ? null
          : (d) => widget.onDrag!(d.delta),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                _note ?? title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (widget.onFold != null)
              GlassButton(
                icon: widget.folded ? Icons.unfold_more : Icons.unfold_less,
                tooltip: widget.folded
                    ? _t('Expand', 'Развернуть')
                    : _t('Collapse', 'Свернуть'),
                small: true,
                onPressed: widget.onFold,
              ),
            if (widget.onClose != null)
              GlassButton(
                icon: Icons.close,
                tooltip: _t('Close', 'Закрыть'),
                small: true,
                onPressed: widget.onClose,
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
    return GlassCard(
      solid: true,
      radius: 26,
      padding: const EdgeInsets.symmetric(vertical: 4),
      fit: StackFit.passthrough,
      child: widget.folded
          ? header
          : Column(
              children: [
                header,
                // выше кнопок: ореолу выбранной нужно место
                SizedBox(
                  height: 64,
                  child: GlassScrollRow(
                    squeeze: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final g in GlassParamGroup.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GlassChip(
                            label: Text(_t(g.en, g.ru)),
                            selected: g == _group,
                            onSelected: (_) => setState(() {
                              _group = g;
                              _note = null;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: MeltEdges(
                    child: ListView(
                      key: ValueKey(_group),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                      children: [
                        for (final v in GlassParam.values)
                          if (v.group == _group) _ParamRow(v, _t(v.en, v.ru)),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    spacing: 6,
                    children: [
                      GlassTextButton(
                        primary: true,
                        onPressed: _copy,
                        child: Text(_t('Copy all', 'Копировать')),
                      ),
                      GlassTextButton(
                        onPressed: _paste,
                        child: Text(_t('Paste', 'Вставить')),
                      ),
                      GlassTextButton(
                        onPressed: () {
                          GlassTuning.instance.reset();
                          _say(_t('Reset', 'Сброшено'));
                        },
                        child: Text(_t('Reset', 'Сбросить')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _ParamRow extends StatelessWidget {
  const _ParamRow(this.param, this.label);
  final GlassParam param;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = GlassScope.paletteOf(context);
    final t = GlassTuning.instance;
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) {
        final v = t[param];
        if (param.isSwitch) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                GlassSwitch(
                  value: v > 0,
                  onChanged: (on) => t[param] = on ? 1 : 0,
                ),
              ],
            ),
          );
        }
        final range = param.max - param.min;
        final digits = range > 100 ? 0 : (range > 8 ? 1 : 2);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                // нажать — вернуть исходное значение
                GlassTile(
                  key: ValueKey('glass.${param.name}'),
                  radius: 10,
                  strength: 0.6,
                  selected: t.isChanged(param),
                  onTap: () => t.reset(param),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  child: Text(
                    '${v.toStringAsFixed(digits)}${param.unit}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: kMonoFont,
                      fontFamilyFallback: kMonoFallback,
                    ),
                  ),
                ),
              ],
            ),
            GlassSlider(
              value: v,
              min: param.min,
              max: param.max,
              magnetic: false,
              onChanged: (x) => t[param] = x,
            ),
          ],
        );
      },
    );
  }
}
