import 'dart:async';

import '../library/data/song.dart';

/// Small messages and questions for Listen Together and Jam. HomeShell
/// connects these to its toast and glass dialog when the app starts.
class SessionUi {
  static void Function(String text)? toast;
  static Future<bool> Function(String title, String message, String action)?
  ask;
}

/// Most songs one list can add at once (each may be sent to the host).
const kMaxAddAtOnce = 30;

/// A partner / guest tapped a song (or Play / Shuffle on a list): ask once,
/// then add the songs to the host's queue, one after another.
///
/// [where] reads like "the Jam" or "Rohan's queue".
Future<void> askAndAdd({
  required List<Song> songs,
  required bool whole,
  required bool shuffled,
  required String host,
  required String where,
  required Future<bool> Function(Song song) add,
  required bool Function() stillHere,
}) async {
  if (songs.isEmpty) return;
  final list = songs.take(kMaxAddAtOnce).toList();
  final String title;
  final String message;
  if (!whole) {
    title = 'Add to $where?';
    message =
        '"${list.first.title}" will play next, after any songs others '
        'already added.';
  } else {
    title = 'Add ${list.length} songs to $where?';
    message = [
      shuffled ? 'They\'ll go in a random order' : 'They\'ll go in this order',
      ', and play next, after any songs others already added.',
      if (songs.length > list.length)
        ' (The first $kMaxAddAtOnce of ${songs.length}.)',
    ].join();
  }
  final ask = SessionUi.ask;
  final ok = ask == null ? true : await ask(title, message, 'Add');
  if (!ok || !stillHere()) return;
  SessionUi.toast?.call(
    list.length == 1
        ? 'Sending "${list.first.title}" to $host…'
        : 'Sending ${list.length} songs to $host…',
  );
  var failed = 0;
  for (final s in list) {
    if (!stillHere()) return;
    if (!await add(s)) failed++;
  }
  if (failed > 0) {
    SessionUi.toast?.call(
      failed == list.length
          ? 'Couldn\'t add to $where'
          : '$failed songs couldn\'t be added',
    );
  }
}
