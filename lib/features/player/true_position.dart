import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

/// Where the music really is, asked from Android's player itself.
///
/// just_audio's own `position` is worked out: where the song was at the last
/// event, plus the time since then. During a song there are no new events,
/// so it doesn't notice when the sound itself runs a little early or late.
/// Fine for a seek bar, not for two phones side by side.
class TruePosition {
  static const _channel = MethodChannel('ripple/position');
  static bool _works = true;
  static bool _told = false;

  /// How far the real position was from just_audio's, last time (ms). For
  /// the log.
  static int lastOff = 0;

  /// The position (ms) and the moment (ms since 1970) it was measured.
  /// Falls back on just_audio's when Android can't tell.
  static Future<({int pos, int at})> of(AudioPlayer player) async {
    ({int pos, int at}) guess() => (
      pos: player.position.inMilliseconds,
      at: DateTime.now().millisecondsSinceEpoch,
    );
    if (!_works || !player.playing) return guess();
    try {
      final m = await _channel
          .invokeMapMethod<String, int>('now')
          .timeout(const Duration(milliseconds: 500));
      final pos = m?['pos'], at = m?['at'];
      _tell(pos != null);
      if (pos == null || at == null) return guess();
      final g = guess();
      // Far apart: the song is just changing, or a seek is under way.
      final off = pos - (g.pos - (g.at - at));
      if (off.abs() > 700) return g;
      lastOff = off;
      return (pos: pos, at: at);
    } on MissingPluginException {
      _works = false;
      _tell(false);
    } catch (_) {}
    return guess();
  }

  static void _tell(bool real) {
    if (_told) return;
    _told = true;
    debugPrint(
      'Together / Jam: the real position ${real ? 'works' : 'is NOT available'}'
      ' on this phone',
    );
  }
}
