import 'package:material_ui/material_ui.dart';

/// Cover for songs without album art. The same title always gets the same cover.
///
/// Drawn in one go (not built from nested boxes): every song row has one,
/// also under its real cover, so it has to be light for smooth scrolling.
class DefaultCover extends StatelessWidget {
  const DefaultCover({
    super.key,
    required this.seed,
    this.size = 46,
    this.radius = 12,
    this.child,
  });

  final String seed;
  final double size;
  final double radius;

  /// Drawn on top, at the same size (the real cover, once it's loaded).
  final Widget? child;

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
  Widget build(BuildContext context) => CustomPaint(
    // A simple stable hash, so a song keeps its cover between app launches.
    painter: _CoverPainter(colors: paletteFor(seed), radius: radius),
    child: SizedBox(width: size, height: size, child: child),
  );
}

/// A soft gradient with a ring and a dot, like a record.
class _CoverPainter extends CustomPainter {
  const _CoverPainter({required this.colors, required this.radius});
  final List<Color> colors;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ).createShader(rect),
    );
    final s = size.width;
    final line = s * 0.045;
    canvas.drawCircle(
      rect.center,
      s * 0.23 - line / 2, // the line sits inside the ring's edge
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = line
        ..color = const Color(0xBFFFFFFF),
    );
    canvas.drawCircle(
      rect.center,
      s * 0.06,
      Paint()..color = const Color(0xFFFFFFFF),
    );
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.colors != colors || old.radius != radius; // palettes are constants
}
