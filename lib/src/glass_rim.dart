import 'package:flutter/widgets.dart';

import 'liquid_surface.dart';

/// Только кромка стекла с бликами поверх [child]: для контейнера с
/// собственной заливкой. Готовое стекло с линзой — [LiquidSurface].
class GlassRim extends StatelessWidget {
  const GlassRim({
    super.key,
    required this.child,
    required this.radius,
    required this.color,
    this.width,
    this.glint = 1,
    this.shimmer = true,
    this.dark = true,
  });

  final Widget child;
  final double radius;

  /// Цвет кромки там, где нет блика.
  final Color color;
  final double? width;

  /// Множитель непрозрачности блика.
  final double glint;

  /// false — ровная одноцветная рамка.
  final bool shimmer;
  final bool dark;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: LiquidSurface(
              melts: false,
              radius: radius,
              color: const Color(0x00000000),
              material: GlassMaterial.raw,
              rim: color,
              rimWidth: width,
              glint: glint,
              plain: !shimmer,
              lens: false,
              dark: dark,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    ],
  );
}
