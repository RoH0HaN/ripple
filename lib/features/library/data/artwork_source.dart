import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Song covers, read through MainActivity.kt.
class ArtworkSource {
  ArtworkSource._();

  static const _channel = MethodChannel('ripple/media');

  /// JPEG bytes about [size]×[size], or null if the song has no cover.
  static Future<Uint8List?> load(int songId, int size) =>
      _channel.invokeMethod<Uint8List>('artwork', {'id': songId, 'size': size});

  static const _atOnce = 3; // as many as MainActivity.kt works on
  static int _busy = 0;
  static final _waiting = <Completer<void>>[];

  /// A small cover for a song row. The rows asked for LAST go first: after a
  /// fast scroll or a jump to a letter, those are the ones on screen, and
  /// the hundreds you flew past can wait.
  static Future<Uint8List?> loadForList(int songId) async {
    if (_busy < _atOnce) {
      _busy++;
    } else {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // takes over the place of the one that finished
    }
    try {
      return await load(songId, 256);
    } finally {
      if (_waiting.isEmpty) {
        _busy--;
      } else {
        _waiting.removeLast().complete();
      }
    }
  }

  /// The cover saved as a file, for the notification and lock screen
  /// (Android's media controls need a file, not raw bytes).
  static Future<Uri?> fileFor(int songId) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/art_$songId.jpg');
    if (await file.exists()) return file.uri;
    final bytes = await load(songId, 512);
    if (bytes == null) return null;
    await file.writeAsBytes(bytes);
    return file.uri;
  }
}
