import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../features/settings/app_settings.dart';
import 'ripple_colors.dart';

class RippleTheme {
  RippleTheme._();

  static ThemeData dark(AccentChoice accent) =>
      _build(Brightness.dark, RippleColors.dark.copyWith(accent: accent.dark));
  static ThemeData light(AccentChoice accent) => _build(
    Brightness.light,
    RippleColors.light.copyWith(accent: accent.light),
  );

  static ThemeData _build(Brightness brightness, RippleColors c) {
    final base = ThemeData(brightness: brightness, useMaterial3: true);

    final text = GoogleFonts.interTextTheme(base.textTheme)
        .copyWith(
          // Large title · 34 / 800
          headlineLarge: GoogleFonts.inter(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.0,
          ),
          // Title · 26 / 800
          headlineSmall: GoogleFonts.inter(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
          // Headline · 17 / 700
          titleMedium: GoogleFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
          // Body · 15 / 500
          bodyLarge: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
          // Caption · 13 / 400
          bodyMedium: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w400,
          ),
          // Label · 11 / 600 caps
          labelSmall: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.9,
          ),
        )
        .apply(bodyColor: c.textPrimary, displayColor: c.textPrimary);

    return base.copyWith(
      // iOS has no ink ripple: taps just highlight softly.
      splashFactory: NoSplash.splashFactory,
      scaffoldBackgroundColor: c.background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: brightness,
      ).copyWith(primary: c.accent, surface: c.background),
      textTheme: text,
      extensions: [c],
    );
  }
}
