import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show BoxHitTestResult, RenderBox, RenderProxyBox;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// Eine Dock-Element-Konfiguration: ein Glas-Button mit optionalen
/// Untertyp-Varianten (z. B. die verschiedenen Lassos unter einem
/// Auswahlwerkzeug).
class DockItem {
  const DockItem({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.label,
    this.active = false,
    this.variants,
  });

  final IconData icon;
  final String tooltip;
  final String? label;
  final bool active;
  final VoidCallback? onPressed;

  /// Werkzeug-Untertypen — bei Überfahren / langem Drücken werden sie als
  /// Kreisbogen um die Taste angezeigt (wie in BlueSketchy).
  final List<DockItem>? variants;
}

/// Lässt Berührungen an das darunterliegende Widget durchreichen, wenn am
/// globalen Punkt nichts unter diesem Widget liegt. Damit kann der Dock
/// über der Leinwand schweben, ohne das Ziehen/Pinnen der Leinwand zu
/// blockieren, wo der Dock keine Taste hat.
class HitOnly extends SingleChildRenderObjectWidget {
  const HitOnly({super.key, required this.test, required Widget super.child});

  /// `true`, wenn an der globalen Position ein Tasten-Element reagiert;
  /// `false` → Berührung fällt durch.
  final bool Function(Offset global) test;

  @override
  _RenderHitOnly createRenderObject(BuildContext context) =>
      _RenderHitOnly(test);

  @override
  void updateRenderObject(BuildContext context, _RenderHitOnly renderObject) {
    renderObject.test = test;
  }
}

class _RenderHitOnly extends RenderProxyBox {
  _RenderHitOnly(this.test);
  bool Function(Offset global) test;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!test(localToGlobal(position))) return false;
    return super.hitTest(result, position: position);
  }
}

/// Vertikale Glas-Dock-Spalte: Tasten dehnen sich dem Zeiger entgegen,
/// die Beschriftung erscheint, sobald die Taste breit genug ist. Leere
/// Dock-Fläche reicht Berührungen zur Leinwand durch (HitOnly).
class MagneticDock extends StatefulWidget {
  const MagneticDock({
    super.key,
    required this.groups,
    required this.footer,
    this.pointer,
    this.base = 44.0,
    this.grow = 150.0,
    this.spacing = 10.0,
    this.groupSpacing = 14.0,
  });

  /// Gruppen von Tasten (zwischen den Gruppen etwas mehr Platz).
  final List<List<DockItem>> groups;

  /// Fuß-Taste (immer ganz unten, z. B. „Übergang“ / Fertig).
  final DockItem footer;

  /// Zeigerposition für die Magnetisierung.
  final ValueListenable<Offset?>? pointer;

  /// Basis-Breite einer Taste (ungenähert).
  final double base;

  /// Maximale zusätzliche Breite bei voller Annäherung.
  final double grow;

  final double spacing;
  final double groupSpacing;

  @override
  State<MagneticDock> createState() => _MagneticDockState();
}

class _MagneticDockState extends State<MagneticDock> {
  final _keys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    widget.pointer?.addListener(_moved);
  }

  @override
  void didUpdateWidget(MagneticDock old) {
    super.didUpdateWidget(old);
    if (old.pointer != widget.pointer) {
      old.pointer?.removeListener(_moved);
      widget.pointer?.addListener(_moved);
    }
  }

  @override
  void dispose() {
    widget.pointer?.removeListener(_moved);
    super.dispose();
  }

  void _moved() => setState(() {});

  /// Horizontale Nähe des Zeigers (0…1) und vertikaler Abstand zur
  /// Tastenmitte; null, wenn der Zeiger weit weg oder die Taste nicht
  /// platziert ist.
  ({double fx, double dy})? _near(GlobalKey k) {
    final at = widget.pointer?.value;
    final box = k.currentContext?.findRenderObject() as RenderBox?;
    if (at == null || box == null || !box.hasSize || !box.attached) return null;
    final c = box.localToGlobal(box.size.center(Offset.zero));
    final dy = (at.dy - c.dy).abs();
    final dx = c.dx - at.dx; // Zeiger links der Taste → positiv
    if (dx > 300 || dx < -60) return null;
    final fx = dx <= 0 ? 1.0 : (1 - dx / 300).clamp(0.0, 1.0);
    return (fx: fx, dy: dy);
  }

  static const _snapAt = 0.35;
  static const _sigma = 34.0;

  Map<String, double> _stretch() {
    final near = <String, ({double fx, double dy})>{};
    for (final e in _keys.entries) {
      final n = _near(e.value);
      if (n != null) near[e.key] = n;
    }
    if (near.isEmpty) return const {};
    final nearest = near.entries.reduce(
      (a, b) => a.value.dy <= b.value.dy ? a : b,
    );
    final snapped =
        nearest.value.fx >= _snapAt && nearest.value.dy <= widget.base;
    return {
      for (final e in near.entries)
        e.key: snapped && e.key == nearest.key
            ? 1.0
            : math.exp(-(e.value.dy * e.value.dy) / (2 * _sigma * _sigma)) *
                  (snapped ? 0.6 : e.value.fx),
    };
  }

  Map<String, double> _t = const {};

  Widget _button(DockItem it) {
    final id = it.icon.toString() + it.tooltip;
    final k = _keys.putIfAbsent(id, GlobalKey.new);
    final t = _t[id] ?? 0.0;
    final w = widget.base + widget.grow * t;
    final label = w >= 120 ? it.label : null;
    final hasVariants = it.variants != null && it.variants!.isNotEmpty;
    Widget btn = GlassButton(
      key: k,
      icon: it.icon,
      tooltip: it.tooltip,
      label: label,
      expand: label != null,
      width: w,
      active: it.active,
      onPressed: it.onPressed,
    );
    if (hasVariants) {
      btn = RadialVariants(primary: it, variants: it.variants!);
    }
    return btn;
  }

  @override
  Widget build(BuildContext context) {
    final ids = <String>{
      for (final g in widget.groups)
        for (final it in g) it.icon.toString() + it.tooltip,
      widget.footer.icon.toString() + widget.footer.tooltip,
    };
    _keys.removeWhere((id, _) => !ids.contains(id));
    _t = _stretch();

    final children = <Widget>[];
    for (var gi = 0; gi < widget.groups.length; gi++) {
      final g = widget.groups[gi];
      if (gi > 0) children.add(SizedBox(height: widget.groupSpacing));
      for (var bi = 0; bi < g.length; bi++) {
        if (bi > 0) children.add(SizedBox(height: widget.spacing));
        children.add(_button(g[bi]));
      }
    }
    children.add(SizedBox(height: widget.groupSpacing));
    children.add(_button(widget.footer));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: children,
    );
  }
}

/// Werkzeug-Untertypen im Kreisbogen um die Taste: erscheinen beim Überfahren
/// (450 ms) oder langem Drücken; Außenklick schließt sie.
class RadialVariants extends StatefulWidget {
  const RadialVariants({
    super.key,
    required this.primary,
    required this.variants,
    this.direction = math.pi,
    this.small = false,
    this.flat = false,
    this.width,
  });

  /// Richtung (Winkel im Bogenmaß) der Bogenmitte: π = links (Dock rechts),
  /// 0 = rechts (Dock links), −π/2 = oben (Dock unten).
  final double direction;

  /// Durchgereicht an die Haupt-Taste ([GlassButton.small] / flat / width).
  final bool small;
  final bool flat;
  final double? width;

  /// Haupt-Werkzeug-Taste (immer sichtbar).
  final DockItem primary;

  /// Untertypen im Kreisbogen (erscheinen bei Hover / Long-Press).
  final List<DockItem> variants;

  @override
  State<RadialVariants> createState() => _RadialVariantsState();
}

class _RadialVariantsState extends State<RadialVariants> {
  OverlayEntry? _entry;
  Timer? _hoverTimer;

  @override
  void dispose() {
    _hoverTimer?.cancel();
    _close();
    super.dispose();
  }

  void _close() {
    _entry?.remove();
    _entry = null;
  }

  void _open(BuildContext context) {
    if (_entry != null || !mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context);
    if (box == null || overlay == null) return;
    final ob = overlay.context.findRenderObject() as RenderBox;
    final center = box.localToGlobal(
      box.size.center(Offset.zero),
      ancestor: ob,
    );
    const vSize = 44.0;
    final n = widget.variants.length;
    final r = box.size.shortestSide / 2 + 6 + vSize / 2;
    final spread = n <= 1 ? 0.0 : math.min(math.pi * 0.9, (n - 1) * 0.95);
    _entry = OverlayEntry(
      builder: (ctx) => Stack(
        children: [
          Positioned.fill(
            child: MouseRegion(
              onHover: (e) {
                if ((e.localPosition - center).distance > r + vSize) _close();
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                child: const ColoredBox(color: Color(0x33000000)),
              ),
            ),
          ),
          Positioned(
            left: center.dx - box.size.width / 2,
            top: center.dy - box.size.height / 2,
            width: box.size.width,
            height: box.size.height,
            child: GlassButton(
              icon: widget.primary.icon,
              tooltip: widget.primary.tooltip,
              small: widget.small,
              flat: widget.flat,
              width: widget.width,
              active: widget.primary.active,
              onPressed: () {
                _close();
                widget.primary.onPressed?.call();
              },
            ),
          ),
          for (var k = 0; k < n; k++)
            Builder(
              builder: (_) {
                final a =
                    widget.direction +
                    (n <= 1 ? 0 : -spread / 2 + spread * k / (n - 1));
                final o = center + Offset(math.cos(a), math.sin(a)) * r;
                final v = widget.variants[k];
                return Positioned(
                  left: o.dx - vSize / 2 - 4,
                  top: o.dy - vSize / 2 - 4,
                  child: GlassButton(
                    icon: v.icon,
                    tooltip: v.tooltip,
                    active: v.active,
                    width: vSize,
                    onPressed: () {
                      _close();
                      v.onPressed?.call();
                    },
                  ),
                );
              },
            ),
        ],
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  Widget build(BuildContext context) {
    return GlassButton(
      icon: widget.primary.icon,
      tooltip: widget.primary.tooltip,
      label: widget.primary.label,
      expand: widget.primary.label != null,
      small: widget.small,
      flat: widget.flat,
      width: widget.width,
      active: widget.primary.active,
      onPressed: widget.primary.onPressed,
      onLongPress: () => _open(context),
      onHover: (v) {
        _hoverTimer?.cancel();
        if (v) {
          _hoverTimer = Timer(
            const Duration(milliseconds: 450),
            () => _open(context),
          );
        }
      },
    );
  }
}
