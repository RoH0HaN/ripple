import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio_handler.dart';

import 'dart:async';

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

/// What plays next. Recalculated when ANY of these change:
/// our queue list (reorder/remove), the current song, shuffle,
/// or the player's own sequence.
final upNextProvider = StreamProvider<List<({int index, MediaItem item})>>((
  ref,
) {
  final handler = ref.watch(audioHandlerProvider);
  final controller = StreamController<List<({int index, MediaItem item})>>();

  void refresh([_]) => controller.add(handler.upNext());

  final subscriptions = [
    handler.queue.listen(refresh),
    handler.player.currentIndexStream.listen(refresh),
    handler.player.shuffleModeEnabledStream.listen(refresh),
    handler.player.sequenceStateStream.listen(refresh),
  ];

  // Clean up when the Up Next screen closes.
  ref.onDispose(() {
    for (final s in subscriptions) {
      s.cancel();
    }
    controller.close();
  });

  return controller.stream;
});

/// Listening along, but the music was stopped on this phone only (see
/// [RippleAudioHandler.stoppedHere]): Play brings it back in.
final stoppedHereProvider = Provider<bool>((ref) {
  final stopped = ref.watch(audioHandlerProvider).stoppedHere;
  void changed() => ref.invalidateSelf();
  stopped.addListener(changed);
  ref.onDispose(() => stopped.removeListener(changed));
  return stopped.value;
});
