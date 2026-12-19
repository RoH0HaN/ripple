import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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
    this.liquid = false,
    this.clipExpansion = EdgeInsets.zero,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool strong; // stronger glass for the mini-player and tab bar

  /// Real refracting "liquid glass" (liquid_glass_widgets) instead of a
  /// plain blur. Used for things that FLOAT over content: mini-player,
  /// round buttons, the play button, the Now Playing dock. Strong glass is
  /// always liquid. Cards inside scrolling lists stay on the cheaper blur,
  /// as the package itself recommends.
  final bool liquid;

  /// Liquid glass only: room to draw outside its own box. A tilted
  /// (rotated) card needs this, or its corners get cut off.
  final EdgeInsets clipExpansion;

  // CSS blur(28px) ≈ Flutter sigma 14 (Flutter's sigma is about half).
  static final ImageFilter _filter = ImageFilter.compose(
    outer: ColorFilter.matrix(_saturation(1.8)),
    inner: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (strong || liquid) {
      // The liquid glass surface only "feels" touches where something is
      // drawn inside it (text, icons). In the gaps, taps fell THROUGH to the
      // list underneath, e.g. tapping the mini-player played another song.
      // An opaque Listener makes the whole panel catch touches, like before.
      return Listener(
        behavior: HitTestBehavior.opaque,
        child: GlassContainer(
          useOwnLayer: true,
          quality: GlassQuality.premium,
          shape: LiquidRoundedSuperellipse(borderRadius: radius),
          padding: padding,
          clipExpansion: clipExpansion,
          settings: frostedGlass(context, strong: strong),
          child: child,
        ),
      );
    }

    final shape = BorderRadius.circular(radius);
    final fill = strong ? c.glassStrong : c.glass;
    final highlight = Colors.white.withValues(alpha: isDark ? 0.08 : 0.30);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: isDark ? const Color(0x33000000) : const Color(0x143C2878),
            blurRadius: 24,
            blurStyle: BlurStyle.outer, // soft halo around the edges only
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

/// iOS 27 FROSTED glass (the package's own calibrated preset, with a bit
/// more frost): a soft milky blur with a bright rim, instead of clear glass.
/// [strong] = floating bars (mini-player, tab bar): a little more frost.
LiquidGlassSettings frostedGlass(BuildContext context, {bool strong = false}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final base = isDark
      ? LiquidGlassSettings.ios27Dark
      : LiquidGlassSettings.ios27Light;
  return base.copyWith(
    frost: strong ? 14 : 11,
    frostOpacity: isDark ? 0.8 : 0.7,
  );
}

/// A frosted glass button that reacts to your finger like iOS:
/// it squishes and stretches while pressed, glows where you touch,
/// and springs back when you let go.
class GlassTapButton extends StatelessWidget {
  const GlassTapButton({
    super.key,
    required this.child,
    required this.onTap,
    required this.width,
    required this.height,
    this.radius,
    this.strong = false,
    this.semanticLabel = '',
  });

  final Widget child;
  final VoidCallback onTap;
  final double width;
  final double height;

  /// null = round / oval.
  final double? radius;
  final bool strong;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final r = radius;
    return GlassButton.custom(
      onTap: onTap,
      label: semanticLabel,
      width: width,
      height: height,
      shape: r == null ? null : LiquidRoundedSuperellipse(borderRadius: r),
      useOwnLayer: true,
      quality: GlassQuality.premium,
      settings: frostedGlass(context, strong: strong),
      child: child,
    );
  }
}
