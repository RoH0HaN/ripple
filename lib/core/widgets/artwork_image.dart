import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/library/artwork_providers.dart';
import 'default_cover.dart';

/// A song's real cover if it has one, otherwise its default cover.
/// The default cover is always drawn underneath; the real cover sits
/// on top and fades in once it has been decoded.
class ArtworkImage extends ConsumerWidget {
  const ArtworkImage({
    super.key,
    required this.songId,
    required this.seed,
    required this.size,
    this.radius = 12,
    this.large = false,
    this.fileUri,
  });

  final int? songId; // null → always the default cover
  final String seed; // for the default cover's colour
  final double size;
  final double radius;
  final bool large; // Now Playing uses the high-resolution version

  /// For songs that aren't in the library (sent by your partner):
  /// the cover saved next to the song file.
  final Uri? fileUri;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback = DefaultCover(seed: seed, size: size, radius: radius);
    final id = songId;
    final file = fileUri;
    if (id == null && file != null && file.isScheme('file')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File.fromUri(file),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    if (id == null) return fallback;

    final bytes =
        (large
                ? ref.watch(largeArtworkProvider(id))
                : ref.watch(artworkProvider(id)))
            .value;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Default cover, always underneath
            fallback,

            // 2. Real cover on top, fades in when ready
            if (bytes != null)
              Image.memory(
                bytes,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback:
                    true, // keep old picture until new one is ready
                cacheWidth: pixels, // decode only as many pixels as we show
                frameBuilder: (context, child, frame, wasSyncLoaded) {
                  if (wasSyncLoaded) return child; // already cached → show now
                  return AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    child: child,
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
