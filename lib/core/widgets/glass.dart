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
          quality: GlassQuality.standard, // premium is for static screens; it lagged over scrolling lists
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
      // No live blur: over our glow background (already a soft blur) a
      // translucent panel looks the same, and a BackdropFilter per card
      // made screens stutter on Mali GPUs.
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
    );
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
    // `blur` is what makes it frosted: the package only draws `frost` in its
    // heavy "premium" quality, which Ripple doesn't use, and leaves the blur
    // at 0.6, so the bars were see-through while still costing a full pass.
    // Light enough that you still sense what's underneath, like iOS.
    blur: strong ? 6 : 5,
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

  /// true = real liquid glass (the floating mini-player, the big play
  /// button). false = a light translucent button: every liquid glass
  /// element re-processes the screen behind it on every animation frame,
  /// so small header buttons use the light version to keep screens smooth.
  final bool strong;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final r = radius;
    if (!strong) {
      return _LightTapButton(
        onTap: onTap,
        width: width,
        height: height,
        radius: r,
        semanticLabel: semanticLabel,
        child: child,
      );
    }
    return GlassButton.custom(
      onTap: onTap,
      label: semanticLabel,
      width: width,
      height: height,
      shape: r == null ? null : LiquidRoundedSuperellipse(borderRadius: r),
      useOwnLayer: true,
      quality: GlassQuality.standard, // premium is for static screens; it lagged over scrolling lists
      settings: frostedGlass(context, strong: strong),
      child: child,
    );
  }
}

/// Translucent button that squishes under your finger and springs back.
/// Costs nothing to draw (no blur, no shader).
class _LightTapButton extends StatefulWidget {
  const _LightTapButton({
    required this.child,
    required this.onTap,
    required this.width,
    required this.height,
    required this.radius,
    required this.semanticLabel,
  });
  final Widget child;
  final VoidCallback onTap;
  final double width;
  final double height;
  final double? radius;
  final String semanticLabel;

  @override
  State<_LightTapButton> createState() => _LightTapButtonState();
}

class _LightTapButtonState extends State<_LightTapButton> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final r = widget.radius ?? widget.height / 2;
    return Semantics(
      button: true,
      label: widget.semanticLabel.isEmpty ? null : widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapCancel: () => _set(false),
        onTapUp: (_) => _set(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.9 : 1,
          duration: Duration(milliseconds: _down ? 90 : 420),
          curve: _down ? Curves.easeOut : Curves.elasticOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              // A touch brighter while pressed, like light catching glass.
              color: _down
                  ? Color.alphaBlend(
                      Colors.white.withValues(alpha: isDark ? 0.10 : 0.25),
                      c.glass,
                    )
                  : c.glass,
              borderRadius: BorderRadius.circular(r),
              border: Border.all(color: c.glassEdge),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
