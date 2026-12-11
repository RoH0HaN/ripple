import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../theme/ripple_colors.dart';

/// Frosted "liquid glass" panel.
/// Recipe from the design: blur 28 · saturate 180% · translucent fill ·
/// 1px edge · brighter top · soft shadow.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.strong = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool strong; // stronger glass for the mini-player and tab bar

  // CSS blur(28px) ≈ Flutter sigma 14 (Flutter's sigma is about half).
  static final ImageFilter _filter = ImageFilter.compose(
    outer: ColorFilter.matrix(_saturation(1.8)),
    inner: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    final fill = strong ? c.glassStrong : c.glass;
    final highlight = Colors.white.withValues(alpha: isDark ? 0.08 : 0.30);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: isDark ? const Color(0x47000000) : const Color(0x1F3C2878),
            blurRadius: 32,
            offset: const Offset(0, 12),
            blurStyle:
                BlurStyle.outer, // shadow only outside, never under the glass
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: _filter,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(color: c.glassEdge, width: 1),
              // Slightly brighter at the top, like light hitting glass.
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [Color.alphaBlend(highlight, fill), fill],
              ),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }

  /// Colour matrix that boosts saturation (1.0 = unchanged).
  static List<double> _saturation(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return [
      i * r + s,
      i * g,
      i * b,
      0,
      0,
      i * r,
      i * g + s,
      i * b,
      0,
      0,
      i * r,
      i * g,
      i * b + s,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
  }
}
