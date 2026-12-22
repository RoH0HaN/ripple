import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Every colour from the "App colours" section of the design.
/// Hex format is 0xAARRGGBB: the first two digits are opacity.
@immutable
class RippleColors extends ThemeExtension<RippleColors> {
  const RippleColors({
    required this.background,
    required this.glass,
    required this.glassStrong,
    required this.glassEdge,
    required this.textPrimary,
    required this.textSecondary,
    required this.divider,
    required this.solid,
    required this.onSolid,
    required this.accent,
    required this.success,
    required this.danger,
    required this.glowOpacity,
  });

  final Color background;
  final Color glass;
  final Color glassStrong;
  final Color glassEdge;
  final Color textPrimary;
  final Color textSecondary;
  final Color divider;
  final Color solid; // solid pill buttons (Play, Continue)
  final Color onSolid; // text on solid buttons
  final Color accent;
  final Color success;
  final Color danger;
  final double glowOpacity;

  // Album-art glow colours: the same in both themes.
  static const glowPeach = Color(0xFFFF9A76);
  static const glowViolet = Color(0xFF7C5CFF);
  static const glowTeal = Color(0xFF2FD4C4);
  static const glowPink = Color(0xFFFF7AA8);

  static const dark = RippleColors(
    background: Color(0xFF0C0A14),
    glass: Color(0x1CFFFFFF), // white 11%
    glassStrong: Color(0x73282040),
    glassEdge: Color(0x1AFFFFFF), // white 10% (softer than the design's 18%)
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xB8FFFFFF), // white 72%
    divider: Color(0x1FFFFFFF),
    solid: Color(0xF0FFFFFF),
    onSolid: Color(0xFF120E1F),
    accent: Color(0xFFB9A8FF),
    success: Color(0xFF5AF2B0),
    danger: Color(0xFFFFB4B4),
    glowOpacity: 0.5,
  );

  static const light = RippleColors(
    background: Color(0xFFF3F0F8),
    glass: Color(0x94FFFFFF), // white 58%
    glassStrong: Color(0xB3FFFFFF),
    glassEdge: Color(0xD9FFFFFF), // white 85%
    textPrimary: Color(0xFF16131F),
    textSecondary: Color(0xBD16131F), // ink 74%
    divider: Color(0x1F16131F),
    solid: Color(0xFF16131F),
    onSolid: Color(0xFFFFFFFF),
    accent: Color(0xFF6B5BEF),
    success: Color(0xFF0B7A4F),
    danger: Color(0xFFC0392B),
    glowOpacity: 0.33,
  );

  @override
  RippleColors copyWith({
    Color? background,
    Color? glass,
    Color? glassStrong,
    Color? glassEdge,
    Color? textPrimary,
    Color? textSecondary,
    Color? divider,
    Color? solid,
    Color? onSolid,
    Color? accent,
    Color? success,
    Color? danger,
    double? glowOpacity,
  }) {
    return RippleColors(
      background: background ?? this.background,
      glass: glass ?? this.glass,
      glassStrong: glassStrong ?? this.glassStrong,
      glassEdge: glassEdge ?? this.glassEdge,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      divider: divider ?? this.divider,
      solid: solid ?? this.solid,
      onSolid: onSolid ?? this.onSolid,
      accent: accent ?? this.accent,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      glowOpacity: glowOpacity ?? this.glowOpacity,
    );
  }

  /// Blends two palettes, so switching light/dark animates smoothly.
  @override
  RippleColors lerp(covariant RippleColors? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return RippleColors(
      background: c(background, other.background),
      glass: c(glass, other.glass),
      glassStrong: c(glassStrong, other.glassStrong),
      glassEdge: c(glassEdge, other.glassEdge),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      divider: c(divider, other.divider),
      solid: c(solid, other.solid),
      onSolid: c(onSolid, other.onSolid),
      accent: c(accent, other.accent),
      success: c(success, other.success),
      danger: c(danger, other.danger),
      glowOpacity: lerpDouble(glowOpacity, other.glowOpacity, t)!,
    );
  }
}

/// Lets any widget write `context.colors.accent`.
extension RippleColorsX on BuildContext {
  RippleColors get colors => Theme.of(this).extension<RippleColors>()!;
}
