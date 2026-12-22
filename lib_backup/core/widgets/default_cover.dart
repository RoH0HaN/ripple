import 'package:material_ui/material_ui.dart';

/// Cover for songs without album art. The same title always gets the same cover.
class DefaultCover extends StatelessWidget {
  const DefaultCover({
    super.key,
    required this.seed,
    this.size = 46,
    this.radius = 12,
  });

  final String seed;
  final double size;
  final double radius;

  static const _palettes = [
    [Color(0xFFFFB38A), Color(0xFFFF7AA8), Color(0xFF7C5CFF)], // Dusk
    [Color(0xFF7FE7D6), Color(0xFF3A4BFF)], // Lagoon
    [Color(0xFFFFD36E), Color(0xFFFF7A59)], // Ember
    [Color(0xFFFF8FB8), Color(0xFF7C5CFF)], // Orchid
    [Color(0xFFC4F07A), Color(0xFF2FA66F)], // Fern
    [Color(0xFFA7B6FF), Color(0xFFFF9AD5)], // Haze
  ];

  /// The colours of the default cover for [seed] (also used as its glow).
  static List<Color> paletteFor(String seed) {
    final hash = seed.codeUnits.fold<int>(
      0,
      (h, c) => (h * 31 + c) & 0x7fffffff,
    );
    return _palettes[hash % _palettes.length];
  }

  @override
  Widget build(BuildContext context) {
    // A simple stable hash, so a song keeps its cover between app launches.
    final colors = paletteFor(seed);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Center(
        child: Container(
          width: size * 0.46,
          height: size * 0.46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.75),
              width: size * 0.045,
            ),
          ),
          child: Center(
            child: Container(
              width: size * 0.12,
              height: size * 0.12,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
