import 'dart:async';
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

/// How smooth Ripple really is on a phone, in the log every 5 seconds:
///
///   Frames 10:42:05: 284 drawn, 6 late (2%) · usual 3.1 + 5.4 ms · worst …
///
/// The two numbers are Dart (building the screen) + GPU (drawing it), so a
/// lag's cause shows. Off, and free, unless the app is run with
/// `--dart-define=FRAMES=true`; releases never have it.
class FrameLog {
  FrameLog._();

  static const _on = bool.fromEnvironment('FRAMES');
  static final _frames = <FrameTiming>[];

  static void start() {
    if (!_on) return;
    SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
    Timer.periodic(const Duration(seconds: 5), (_) => _report());
  }

  static void _report() {
    if (_frames.length < 10) {
      _frames.clear(); // nothing moving
      return;
    }
    final views = PlatformDispatcher.instance.views;
    final rate = views.isEmpty ? 60.0 : views.first.display.refreshRate;
    final budget = 1000 / (rate > 0 ? rate : 60); // ms for one frame
    final build = [for (final f in _frames) _ms(f.buildDuration)]..sort();
    final draw = [for (final f in _frames) _ms(f.rasterDuration)]..sort();
    final late = _frames
        .where(
          (f) =>
              _ms(f.buildDuration) > budget || _ms(f.rasterDuration) > budget,
        )
        .length;
    final n = _frames.length;
    _frames.clear();
    String ms(double v) => v.toStringAsFixed(1);
    debugPrint(
      'Frames ${DateTime.now().toIso8601String().substring(11, 19)}: '
      '$n drawn, $late late (${(100 * late / n).round()}%) · '
      'usual ${ms(build[n ~/ 2])} + ${ms(draw[n ~/ 2])} ms · '
      'worst ${ms(build.last)} + ${ms(draw.last)} ms · '
      'limit ${ms(budget)} ms',
    );
  }

  static double _ms(Duration d) => d.inMicroseconds / 1000;
}
