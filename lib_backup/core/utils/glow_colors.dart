import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/ripple_colors.dart';

/// The glows used when nothing is playing.
const defaultGlows = [
  RippleColors.glowPeach,
  RippleColors.glowViolet,
  RippleColors.glowTeal,
];

/// Sorts pixels into 12 hue "buckets" (red, orange, yellow, …).
class _Bucket {
  int count = 0;
  double hue = 0, sat = 0, light = 0;

  void add(HSLColor c) {
    count++;
    hue += c.hue;
    sat += c.saturation;
    light += c.lightness;
  }

  // Common colours win, but vivid ones get a boost over dull ones.
  double get score => count * (0.3 + sat / count);

  HSLColor get average =>
      HSLColor.fromAHSL(1, hue / count, sat / count, light / count);
}

/// The 3 most important colours of a cover, tuned to glow nicely.
Future<List<Color>> extractGlows(Uint8List bytes) async {
  // Shrink the cover to 24×24 (576 pixels): plenty to judge its colours.
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: 24,
    targetHeight: 24,
  );
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.image.dispose();
  codec.dispose();
  if (data == null) return defaultGlows;

  final buckets = <int, _Bucket>{};
  // Pixels are stored as R, G, B, A, R, G, B, A, …
  for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
    final hsl = HSLColor.fromColor(
      Color.fromARGB(
        255,
        data.getUint8(i),
        data.getUint8(i + 1),
        data.getUint8(i + 2),
      ),
    );
    // Skip near-black, near-white and grey: they make muddy glows.
    if (hsl.lightness < 0.12 || hsl.lightness > 0.9 || hsl.saturation < 0.15) {
      continue;
    }
    buckets.putIfAbsent(hsl.hue ~/ 30, _Bucket.new).add(hsl);
  }

  final ranked = buckets.values.where((b) => b.count >= 3).toList()
    ..sort((a, b) => b.score.compareTo(a.score));
  if (ranked.isEmpty) return defaultGlows; // black-and-white cover

  return completeGlows([for (final b in ranked.take(3)) _asGlow(b.average)]);
}

/// Make sure there are always 3 colours (rotate the hue of the first one).
List<Color> completeGlows(List<Color> colors) {
  if (colors.isEmpty) return defaultGlows;
  final result = [...colors.take(3)];
  final base = HSLColor.fromColor(result.first);
  while (result.length < 3) {
    result.add(base.withHue((base.hue + 40.0 * result.length) % 360).toColor());
  }
  return result;
}

/// Rich and bright enough to glow, whatever the original looked like.
Color _asGlow(HSLColor c) => c
    .withSaturation(c.saturation.clamp(0.55, 0.9))
    .withLightness(0.6)
    .toColor();
