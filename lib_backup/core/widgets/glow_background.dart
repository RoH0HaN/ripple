import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/ripple_colors.dart';

/// Dark/light base colour with soft coloured glows behind the content.
/// Later the glow colours will come from the current song's album art.
class GlowBackground extends StatelessWidget {
  const GlowBackground({
    super.key,
    required this.child,
    this.glows = const [
      RippleColors.glowPeach,
      RippleColors.glowViolet,
      RippleColors.glowTeal,
    ],
  });

  final Widget child;
  final List<Color> glows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ColoredBox(
      color: c.background,
      child: Stack(
        children: [
          // The glows are soft radial gradients, not blurred circles: a
          // full-screen blur was recomputed on EVERY animation frame
          // (Impeller doesn't cache it), which made opening the player,
          // sheets and folders stutter. The gradient's falloff is shaped
          // like the old blur (sigma 60), so it looks the same.
          Positioned.fill(
            child: RepaintBoundary(
              child: Stack(
                children: [
                  _blob(
                    glows[0],
                    const Alignment(-1.4, -0.8),
                    360,
                    c.glowOpacity,
                  ),
                  _blob(
                    glows[1],
                    const Alignment(1.5, 0.1),
                    380,
                    c.glowOpacity,
                  ),
                  _blob(
                    glows[2],
                    const Alignment(-0.6, 1.35),
                    320,
                    c.glowOpacity * 0.8,
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }

  /// How far the old blur spread the glow past the circle's edge.
  static const _sigma = 60.0;
  static const _spread = _sigma * 2.6;

  /// Opacity along the radius of a circle of [diameter] blurred by
  /// [_sigma]: about 1 well inside, 0.5 at the old edge, 0 past [_spread].
  /// (A logistic curve is a close, cheap stand-in for the Gaussian edge.)
  static List<double> _falloff(double diameter, List<double> stops) {
    final r0 = diameter / 2, outer = r0 + _spread;
    return [
      for (final t in stops)
        t >= 1 ? 0 : 1 / (1 + math.exp(1.702 * ((t * outer) - r0) / _sigma)),
    ];
  }

  static const _stops = [0.0, 0.25, 0.4, 0.5, 0.58, 0.66, 0.74, 0.82, 0.9, 1.0];

  Widget _blob(Color color, Alignment at, double size, double opacity) {
    final extent = size + _spread * 2;
    final falloff = _falloff(size, _stops);
    return Align(
      alignment: at,
      // Same spot as the old circle; the soft glow spills beyond it.
      child: SizedBox(
        width: size,
        height: size,
        child: OverflowBox(
          maxWidth: extent,
          maxHeight: extent,
          // Animates from the previous colour to the new one whenever `color` changes.
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: color),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeInOut,
            builder: (_, animated, _) {
              final base = animated ?? color;
              return Container(
                width: extent,
                height: extent,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      for (final f in falloff)
                        base.withValues(alpha: opacity * f),
                    ],
                    stops: _stops,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
