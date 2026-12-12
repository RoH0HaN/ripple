import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/library/artwork_providers.dart';
import 'default_cover.dart';

/// A song's real cover if it has one, otherwise its default cover.
/// Fades smoothly from the default to the real cover when it arrives.
class ArtworkImage extends ConsumerWidget {
  const ArtworkImage({
    super.key,
    required this.songId,
    required this.seed,
    required this.size,
    this.radius = 12,
    this.large = false,
  });

  final int? songId; // null → always the default cover
  final String seed; // for the default cover's colour
  final double size;
  final double radius;
  final bool large; // Now Playing uses the high-resolution version

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback = DefaultCover(seed: seed, size: size, radius: radius);
    final id = songId;
    if (id == null) return fallback;

    final bytes =
        (large
                ? ref.watch(largeArtworkProvider(id))
                : ref.watch(artworkProvider(id)))
            .value;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: bytes == null
            ? KeyedSubtree(key: const ValueKey('default'), child: fallback)
            : Image.memory(
                bytes,
                key: ValueKey(id),
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: pixels, // decode only as many pixels as we show
              ),
      ),
    );
  }
}
