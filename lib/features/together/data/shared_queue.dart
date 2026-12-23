import 'package:flutter/foundation.dart';

import '../../library/data/song.dart';

/// A song a partner or Jam guest sent to the host's queue. Either a song the
/// host already has ([local]), or a file that was sent over ([path]).
typedef SongAdded = ({
  Song? local,
  String? path,
  String title,
  String artist,
  Duration duration,
  Uri? artUri,
});

/// One song in the host's Up Next, as the partner / guest sees it.
class SharedQueueEntry {
  const SharedQueueEntry({
    required this.index,
    required this.key,
    required this.title,
    required this.artist,
    required this.durationMs,
    this.addedBy,
    this.addedByUid,
  });

  /// Position in the host's queue (sent back with commands, with [key]).
  final int index;
  final String key;
  final String title;
  final String artist;
  final int durationMs;
  final String? addedBy;
  final String? addedByUid;
}

/// The host's Up Next, as last sent.
class SharedQueue {
  const SharedQueue({required this.items, required this.shuffle});
  final List<SharedQueueEntry> items;
  final bool shuffle;
}

/// What the shared Up Next view needs from a session (a Jam guest's engine,
/// or a Listen Together partner's).
abstract interface class SharedQueueSource {
  /// The host's Up Next (null until the first copy arrives).
  ValueNotifier<SharedQueue?> get remoteQueue;

  /// Small covers for [remoteQueue], by song key.
  Map<String, Uint8List> get remoteArt;

  /// What the host allows (Listen Together's "can control" switch).
  ValueNotifier<bool> get partnerCanControl;

  /// This phone's user id (to spot the songs you added).
  String get myUid;

  /// May reorder, remove, and tap to play anything in the queue?
  bool get canEditQueue;

  /// May remove this song?
  bool canRemove(SharedQueueEntry e);

  /// Ask the host to change its queue: 'move', 'remove' or 'jump'.
  void sendQueueCommand(String action, SharedQueueEntry e, {int? to});
}
