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
