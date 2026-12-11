import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio_handler.dart';

/// The audio handler is created in main.dart (before the UI starts)
/// and handed to Riverpod with an override.
final audioHandlerProvider = Provider<RippleAudioHandler>(
  (ref) => throw UnimplementedError('Overridden in main.dart'),
);

/// The song that's playing now (null before anything plays).
final currentItemProvider = StreamProvider<MediaItem?>(
  (ref) => ref.watch(audioHandlerProvider).mediaItem,
);

/// Playing/paused, shuffle, repeat…
final playbackStateProvider = StreamProvider<PlaybackState>(
  (ref) => ref.watch(audioHandlerProvider).playbackState,
);

final positionProvider = StreamProvider<Duration>(
  (ref) => ref.watch(audioHandlerProvider).player.positionStream,
);

final durationProvider = StreamProvider<Duration?>(
  (ref) => ref.watch(audioHandlerProvider).player.durationStream,
);
