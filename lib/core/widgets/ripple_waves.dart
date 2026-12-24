import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../theme/ripple_colors.dart';

/// Tells what's inside a tab whether that tab is the one on screen. Hidden
/// tabs stay alive (they keep their scroll position), so without this an
/// endless animation there would go on drawing, and draining the battery.
class ActiveTab extends InheritedWidget {
  const ActiveTab({super.key, required this.active, required super.child});
  final bool active;

  /// true outside of tabs.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ActiveTab>()?.active ?? true;

  @override
  bool updateShouldNotify(ActiveTab old) => old.active != active;
}

/// Ripple's own animation: circles born behind [child], one after another,
/// spreading and fading like drops in water.
///
/// They're drawn AROUND the child without taking any room, so leave space
/// for them: a scrolling list cuts off whatever sticks out of it. They run
/// only while they can be seen (see [ActiveTab]), and stand still when
/// "Remove animations" is on in the phone's settings.
class RippleWaves extends StatefulWidget {
  const RippleWaves({
    super.key,
    required this.child,
    required this.from,
    required this.reach,
    this.running = true,
    this.count = 4,
    this.period = const Duration(seconds: 5),
  });

  final Widget child;

  /// The radius they start at (just inside the child's edge), and end at.
  final double from;
  final double reach;

  /// false = no ripples (and no cost).
  final bool running;

  /// Circles at the same time, and how long each one takes.
  final int count;
  final Duration period;

  @override
  State<RippleWaves> createState() => _RippleWavesState();
}

class _RippleWavesState extends State<RippleWaves>
    with SingleTickerProviderStateMixin {
  /// How many periods have gone by since they started.
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(
    (elapsed) =>
        _time.value = elapsed.inMicroseconds / widget.period.inMicroseconds,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(RippleWaves old) {
    super.didUpdateWidget(old);
    if (old.running != widget.running) _update();
  }

  void _update() {
    final still = MediaQuery.disableAnimationsOf(context);
    final run = widget.running && !still && ActiveTab.of(context);
    if (run && !_ticker.isActive) {
      _time.value = 0;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
    if (still) _time.value = 0.95; // a nice moment, frozen
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    alignment: Alignment.center,
    children: [
      // Always in place, so the child isn't rebuilt from scratch (an avatar
      // loading its picture again) when the ripples start or stop.
      Positioned.fill(
        child: IgnorePointer(
          // Only this small layer is redrawn while they move.
          child: RepaintBoundary(
            child: widget.running
                ? CustomPaint(
                    painter: _WavesPainter(
                      time: _time,
                      color: context.colors.accent,
                      from: widget.from,
                      reach: widget.reach,
                      count: widget.count,
                    ),
                  )
                : null,
          ),
        ),
      ),
      widget.child,
    ],
  );
}

class _WavesPainter extends CustomPainter {
  _WavesPainter({
    required this.time,
    required this.color,
    required this.from,
    required this.reach,
    required this.count,
  }) : super(repaint: time);
  final ValueNotifier<double> time;
  final Color color;
  final double from;
  final double reach;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    for (var i = 0; i < count; i++) {
      final age = time.value - i / count;
      if (age < 0) continue; // not born yet
      final t = age % 1;
      final r = from + (reach - from) * Curves.easeOut.transform(t);
      // Fades in as it leaves the child, and out again on the way.
      final alpha = math.min(t * 6, 1.0) * (1 - t);
      canvas.drawCircle(
        centre,
        r,
        Paint()..color = color.withValues(alpha: 0.10 * alpha),
      );
      canvas.drawCircle(
        centre,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = reach > 100 ? 1.6 : 1.3
          ..color = color.withValues(alpha: 0.55 * alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_WavesPainter old) =>
      old.time != time ||
      old.color != color ||
      old.from != from ||
      old.reach != reach ||
      old.count != count;
}
