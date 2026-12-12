import 'dart:ui';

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
          Positioned.fill(
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 60,
                  sigmaY: 60,
                  tileMode: TileMode.decal,
                ),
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
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }

  Widget _blob(Color color, Alignment at, double size, double opacity) {
    return Align(
      alignment: at,
      // Animates from the previous colour to the new one whenever `color` changes.
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: color),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeInOut,
        builder: (_, animated, _) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (animated ?? color).withValues(alpha: opacity),
          ),
        ),
      ),
    );
  }
}
