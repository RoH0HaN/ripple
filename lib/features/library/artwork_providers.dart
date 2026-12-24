import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/artwork_source.dart';

/// Small covers for lists. Kept in memory once loaded, so scrolling back up
/// is instant. Songs with no cover are cached as null, so we don't ask again.
final artworkProvider = FutureProvider.family<Uint8List?, int>(
  (ref, songId) => ArtworkSource.loadForList(songId),
);

/// Big covers for Now Playing. autoDispose = forgotten when no screen shows it,
/// so big images don't pile up in memory.
final largeArtworkProvider = FutureProvider.autoDispose.family<Uint8List?, int>(
  (ref, songId) => ArtworkSource.load(songId, 900),
);
