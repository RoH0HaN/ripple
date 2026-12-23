import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../player/audio_handler.dart';

/// Jam host: start each new song on every phone at the same moment.
///
/// When the song changes, every connected guest's engine says "wait for
/// me" ([waitFor]); the host's player holds the new song near its start
/// until each of them has it ([ready]: their own copy, a copy sent early,
/// or the file arrived), then everyone starts together. At most 15 s
/// (10 s more, once, if the slowest is 80 % there), so a slow phone never
/// stops the music for long: it joins a little late instead. A guest who
/// leaves stops being waited for ([gone]). Pressing play or pause while
/// holding means you decide: nothing is held any more.
///
/// The song that's already playing when someone joins is never held (they
/// join where everyone is); the engines only call [waitFor] on a change.
class JamStart {
  JamStart(this.handler, {required this.onChange}) {
    handler.onPlayPause = _pressed;
  }

  final RippleAudioHandler handler;

  /// Something to redraw (the pill says "Waiting for everyone").
  final VoidCallback onChange;

  String? _key; // the song being held
  final _waiting = <Object, double Function()>{}; // guest → their progress
  Timer? _timer;
  Timer? _tick; // redraws the "Waiting · %" while holding
  bool _extended = false;

  /// Holding the new song for the guests right now.
  bool get holding => _key != null;

  /// How far the slowest guest is (0..1), while holding; null if unknown.
  double? get slowest {
    if (_waiting.isEmpty) return null;
    var low = 1.0;
    for (final p in _waiting.values) {
      final v = p();
      if (v < low) low = v;
    }
    return low;
  }

  /// One guest's engine is now sending (or offering) the new song [key].
  /// [progress]: how much of it that guest has (0..1).
  void waitFor(Object guest, String key, double Function() progress) {
    if (key != _key) {
      final wasHolding = _key != null;
      _reset();
      // Paused (and not holding an earlier song): nothing to hold.
      if (!handler.player.playing && !wasHolding) return;
      _key = key;
      _extended = false;
      unawaited(handler.player.pause()); // the player itself: not a button
      _timer = Timer(const Duration(seconds: 15), _timeUp);
      _tick = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => onChange(),
      );
      _log('waiting for everyone before starting');
      onChange();
    }
    _waiting[guest] = progress;
  }

  /// That guest has the song [key] loaded and is ready to play it.
  void ready(Object guest, String key) {
    if (key != _key) return;
    _waiting.remove(guest);
    if (_waiting.isEmpty) _release('everyone is ready: starting together');
  }

  /// That guest left: don't wait for them.
  void gone(Object guest) {
    if (_waiting.remove(guest) == null) return;
    if (_key != null && _waiting.isEmpty) {
      _release('the others are ready: starting together');
    }
  }

  void _timeUp() {
    if (_key == null) return;
    final low = slowest ?? 0;
    if (!_extended && low >= 0.8) {
      _extended = true;
      _log('nearly there (${(low * 100).round()} %): waiting a little longer');
      _timer = Timer(const Duration(seconds: 10), _timeUp);
      return;
    }
    _release('still getting the song: starting anyway');
  }

  void _pressed(bool play) {
    if (_key == null) return;
    _reset();
    _log(
      play
          ? 'play pressed: not waiting for everyone'
          : 'pause pressed while waiting: staying paused',
    );
    onChange();
  }

  void _release(String why) {
    _reset();
    _log(why);
    unawaited(handler.player.play());
    onChange();
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _tick?.cancel();
    _tick = null;
    _key = null;
    _waiting.clear();
  }

  /// The Jam ended: carry on playing if a song was being held.
  void dispose() {
    if (handler.onPlayPause == _pressed) handler.onPlayPause = null;
    if (_key != null) {
      _reset();
      unawaited(handler.player.play());
    }
  }

  static void _log(String text) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    debugPrint('Jam $t: $text');
  }
}
