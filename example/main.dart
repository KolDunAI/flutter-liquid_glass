// Минимальное приложение только на glass_ui: тема одной строкой,
// хост указателя один раз, дальше — готовые блоки.
import 'package:glass_ui/glass_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(
    MaterialApp(
      theme: buildTheme(GlassPalette.light),
      darkTheme: buildTheme(GlassPalette.dark),
      builder: (context, child) => GlassScope(
        palette: GlassPalette.of(context),
        child: MagneticPointerHost(
          child: GlassTuningHost(child: child ?? const SizedBox.shrink()),
        ),
      ),
      home: const DemoScreen(),
    ),
  );
}

class DemoScreen extends StatefulWidget {
  const DemoScreen({super.key});

  @override
  State<DemoScreen> createState() => _DemoScreenState();
}

class _DemoScreenState extends State<DemoScreen> {
  int _tab = 0;
  double _value = 40;
  bool _on = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          const Positioned.fill(child: GlassBackground()),
          Center(
            child: SizedBox(
              width: 360,
              child: GlassCard(
                glow: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PanelLabel('Glass UI demo'),
                    GlassSegmented<int>(
                      value: _tab,
                      onChanged: (v) => setState(() => _tab = v),
                      items: [
                        (
                          value: 0,
                          icon: Icons.home,
                          label: 'Home',
                          showLabel: true,
                        ),
                        (
                          value: 1,
                          icon: Icons.star,
                          label: 'Star',
                          showLabel: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    GlassSlider(
                      value: _value,
                      min: 0,
                      max: 100,
                      onChanged: (v) => setState(() => _value = v),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        GlassButton(
                          icon: Icons.check,
                          tooltip: 'Toggle',
                          label: _on ? 'On' : 'Off',
                          active: _on,
                          onPressed: () => setState(() => _on = !_on),
                        ),
                        const SizedBox(width: 8),
                        GlassButton(
                          icon: Icons.tune,
                          tooltip: 'Glass settings',
                          onPressed: () => GlassTuningHost.open.value =
                              !GlassTuningHost.open.value,
                        ),
                        const SizedBox(width: 8),
                        GlassButton(
                          icon: Icons.more_horiz,
                          tooltip: 'Menu',
                          onPressed: () async {
                            final box =
                                context.findRenderObject() as RenderBox?;
                            final offset =
                                (box?.localToGlobal(Offset.zero) ??
                                    Offset.zero) +
                                const Offset(120, 220);
                            await showGlassMenu<String>(context, offset, [
                              const GlassMenuItem(
                                value: 'a',
                                label: 'Action A',
                                icon: Icons.bolt,
                              ),
                            ]);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
