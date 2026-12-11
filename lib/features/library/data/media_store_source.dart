import 'package:flutter/services.dart';

import 'song.dart';

/// Talks to MainActivity.kt over the "ripple/media" channel.
class MediaStoreSource {
  MediaStoreSource._();

  static const _channel = MethodChannel('ripple/media');

  static Future<int> sdkInt() async =>
      await _channel.invokeMethod<int>('sdkInt') ?? 0;

  static Future<List<Song>> querySongs({
    Duration minDuration = const Duration(seconds: 30),
  }) async {
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'querySongs',
      {'minDurationMs': minDuration.inMilliseconds},
    );
    return (raw ?? const []).map(Song.fromMap).toList();
  }
}
