import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_logo.dart';
import '../../core/widgets/ripple_waves.dart';

/// The moving pictures of the welcome tour. Each one is drawn for a
/// 320 × 320 space (the page scales it down on small phones) and made of
/// Ripple's own pieces, so it always matches the app and its theme.
const kArtSize = 320.0;

/// Gives [builder] a time that runs from 0 to 1 every [period], for ever.
/// Stands still when "Remove animations" is on.
class _Loop extends StatefulWidget {
  const _Loop({required this.period, required this.builder});
  final Duration period;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => widget.builder(context, _c.value),
  );
}

/// Up and down between -1 and 1, [phase] turns later.
double _sway(double t, [double phase = 0]) =>
    math.sin((t + phase) * 2 * math.pi);

// ---------------- 1 · Hello ----------------

class HelloArt extends StatelessWidget {
  const HelloArt({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: RippleWaves(from: 62, reach: 180, child: RippleLogo(size: 132)),
  );
}

// ---------------- 2 · Colours ----------------

/// A floating player, with two covers behind it and dancing bars.
class PlayerArt extends StatelessWidget {
  const PlayerArt({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget side(String seed) => Opacity(
      opacity: 0.75,
      child: DefaultCover(seed: seed, size: 130, radius: 24),
    );
    return _Loop(
      period: const Duration(seconds: 6),
      builder: (context, t) => Stack(
        alignment: Alignment.center,
        children: [
          Transform.translate(
            offset: Offset(-92, -8 + 5 * _sway(t, 0.3)),
            child: Transform.rotate(angle: -0.18, child: side('a')),
          ),
          Transform.translate(
            offset: Offset(92, -8 + 5 * _sway(t, 0.6)),
            child: Transform.rotate(angle: 0.18, child: side('e')),
          ),
          Transform.translate(
            offset: Offset(0, 5 * _sway(t)),
            child: SizedBox(
              width: 200,
              child: _Panel(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const DefaultCover(seed: 'f', size: 168, radius: 20),
                    const SizedBox(height: 14),
                    _bars(c, t),
                    const SizedBox(height: 12),
                    _Progress(value: t, color: c.accent),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _bars(RippleColors c, double t) => SizedBox(
    height: 30,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 13; i++)
          Container(
            width: 6,
            height: 7 + 21 * (0.5 + 0.5 * _sway(t * (3 + i % 3), i * 0.17)),
            margin: const EdgeInsets.symmetric(horizontal: 2.5),
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    ),
  );
}

// ---------------- 3 · Your mix ----------------

/// Four covers that make one mix, and its name, which keeps changing.
class MixArt extends StatefulWidget {
  const MixArt({super.key});

  @override
  State<MixArt> createState() => _MixArtState();
}

class _MixArtState extends State<MixArt> {
  static const _names = [
    'Umbrella for Two',
    'Midnight Cookies',
    'Heart Eyes Only',
    'Five More Minutes',
    'Kitchen Disco',
  ];
  int _at = 0;
  late final Timer _timer = Timer.periodic(
    const Duration(milliseconds: 2400),
    (_) => setState(() => _at++),
  );

  @override
  void initState() {
    super.initState();
    _timer; // starts it
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = _names[_at % _names.length];
    // Another four covers with every name.
    Widget tile(int i) => AnimatedSwitcher(
      duration: Duration(milliseconds: 420 + i * 120),
      child: DefaultCover(
        key: ValueKey('$_at-$i'),
        seed: String.fromCharCode(97 + (_at * 3 + i) % 6),
        size: 96,
        radius: 0,
      ),
    );
    return Center(
      child: _Panel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [tile(0), tile(1)],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [tile(2), tile(3)],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                RippleIcon(RippleIcons.sparkles, size: 14, color: c.accent),
                const SizedBox(width: 6),
                Text(
                  'YOUR MIX',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: 210,
              height: 26,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.4),
                      end: Offset.zero,
                    ).animate(a),
                    child: child,
                  ),
                ),
                child: Text(
                  name,
                  key: ValueKey(name),
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- 4 · Listen Together ----------------

/// Two phones, far apart, on exactly the same beat.
class TogetherArt extends StatelessWidget {
  const TogetherArt({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Loop(
      period: const Duration(seconds: 6),
      builder: (context, t) => Stack(
        alignment: Alignment.center,
        children: [
          Transform.translate(
            offset: Offset(-94, 5 * _sway(t)),
            child: Transform.rotate(
              angle: -0.07,
              child: _MiniPhone(width: 116, seed: 'f', time: t),
            ),
          ),
          Transform.translate(
            offset: Offset(94, 5 * _sway(t, 0.5)),
            child: Transform.rotate(
              angle: 0.07,
              child: _MiniPhone(width: 116, seed: 'f', time: t),
            ),
          ),
          // Kept as one widget, so its ripples aren't restarted.
          RippleWaves(
            from: 22,
            reach: 84,
            count: 3,
            period: const Duration(seconds: 3),
            child: Container(
              width: 54,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.accent,
                shape: BoxShape.circle,
              ),
              child: RippleIcon(
                RippleIcons.together,
                size: 26,
                color: c.background,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- 5 · Jam ----------------

/// The host in the middle, four friends circling around.
class JamArt extends StatelessWidget {
  const JamArt({super.key});

  @override
  Widget build(BuildContext context) => _Loop(
    period: const Duration(seconds: 24),
    builder: (context, t) => Stack(
      alignment: Alignment.center,
      children: [
        for (var i = 0; i < 4; i++)
          Transform.translate(
            offset: Offset(
              116 * math.cos((t + i / 4) * 2 * math.pi + math.pi / 4),
              100 * math.sin((t + i / 4) * 2 * math.pi + math.pi / 4),
            ),
            child: _MiniPhone(width: 58, seed: 'd', time: (t * 4) % 1),
          ),
        RippleWaves(
          from: 40,
          reach: 165,
          child: _MiniPhone(width: 88, seed: 'd', time: (t * 4) % 1),
        ),
      ],
    ),
  );
}

// ---------------- Pieces ----------------

/// A solid, glass-looking card (things move behind it).
class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.background.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Glass(radius: 30, padding: const EdgeInsets.all(16), child: child),
    );
  }
}

/// A tiny phone playing a song.
class _MiniPhone extends StatelessWidget {
  const _MiniPhone({
    required this.width,
    required this.seed,
    required this.time,
  });
  final double width;
  final String seed;
  final double time; // how far the song is, 0 to 1

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = c.textPrimary;
    final w = width;
    Widget line(double length, double alpha) => Container(
      width: length,
      height: w * 0.045,
      decoration: BoxDecoration(
        color: ink.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(w),
      ),
    );
    return Container(
      width: w,
      height: w * 1.95,
      padding: EdgeInsets.fromLTRB(w * 0.1, w * 0.2, w * 0.1, 0),
      decoration: BoxDecoration(
        color: Color.alphaBlend(c.glass, c.background),
        borderRadius: BorderRadius.circular(w * 0.19),
        border: Border.all(color: ink.withValues(alpha: 0.28), width: 1.4),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DefaultCover(seed: seed, size: w * 0.77, radius: w * 0.1),
          SizedBox(height: w * 0.13),
          line(w * 0.52, 0.85),
          SizedBox(height: w * 0.05),
          line(w * 0.34, 0.4),
          SizedBox(height: w * 0.12),
          _Progress(value: time, color: c.accent, height: w * 0.035),
          SizedBox(height: w * 0.1),
          Center(
            child: Container(
              width: w * 0.24,
              height: w * 0.24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: RippleIcon(RippleIcons.pause, size: w * 0.13, color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.value, required this.color, this.height = 5});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: ColoredBox(
        color: context.colors.textPrimary.withValues(alpha: 0.16),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: value.clamp(0.0, 1.0),
          child: ColoredBox(color: color),
        ),
      ),
    ),
  );
}
