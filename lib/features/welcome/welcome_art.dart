import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_logo.dart';
import '../../core/widgets/ripple_waves.dart';
import '../mix/mix_stack.dart' show stackDepth;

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

// ---------------- 3 · Your mixes ----------------

typedef _MixCardLook = ({String kind, String name, String seeds, Color color});

/// The four mixes in their stack, like in the library: every few seconds
/// the front one glides away and the next comes up.
class MixArt extends StatelessWidget {
  const MixArt({super.key});

  static const _mixes = <_MixCardLook>[
    (
      kind: 'YOUR EVENING MIX',
      name: 'Fairy Lights On',
      seeds: 'fabe',
      color: RippleColors.glowPink,
    ),
    (
      kind: 'MOST LOVED',
      name: 'The Good Stuff',
      seeds: 'bdca',
      color: RippleColors.glowPeach,
    ),
    (
      kind: 'MISSED',
      name: 'Hello Again, You',
      seeds: 'cefd',
      color: RippleColors.glowTeal,
    ),
    (
      kind: 'NEW TO YOU',
      name: 'Tiny Adventures',
      seeds: 'eacb',
      color: RippleColors.glowViolet,
    ),
  ];

  static const _width = 212.0;
  static const _peek = 15.0; // how far each card sticks out below

  @override
  Widget build(BuildContext context) {
    // Made once, not at every frame.
    final faces = [
      for (final mix in _mixes) RepaintBoundary(child: _MixArtFace(mix: mix)),
    ];
    return _Loop(
      period: Duration(milliseconds: 2600 * _mixes.length),
      builder: (context, t) {
        // It rests on each card, then glides on to the next.
        final turns = t * _mixes.length;
        final card = turns.floor();
        final glide = ((turns - card - 0.68) / 0.32).clamp(0.0, 1.0);
        final at = card + Curves.easeInOutCubic.transform(glide);
        return Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2 * _peek),
            child: Stack(
              clipBehavior: Clip.none,
              children: _cards(context, faces, at),
            ),
          ),
        );
      },
    );
  }

  /// The cards from back to front.
  static List<Widget> _cards(
    BuildContext context,
    List<Widget> faces,
    double at,
  ) {
    final c = context.colors;
    final n = faces.length;
    final cards = <({double depth, Widget card})>[];
    for (var i = 0; i < n; i++) {
      final depth = stackDepth(i, at, n);
      if (depth >= 3) continue; // the fourth is out of sight
      final back = depth.clamp(0.0, 2.0);
      final out = depth < 0 ? depth : 0.0;
      // The last one fades in; a leaving one fades out at the end.
      final show = depth > 2 ? 3 - depth : (1 + out) * 3;
      Color tint(double strength) => Color.alphaBlend(
        c.glass,
        Color.alphaBlend(
          _mixes[i].color.withValues(alpha: strength),
          c.background,
        ),
      );
      cards.add((
        depth: depth,
        card: Transform.translate(
          key: ValueKey(i),
          offset: Offset(out * (_width + 70), back * _peek),
          child: Transform.rotate(
            angle: out * 0.16,
            child: Transform.scale(
              scale: 1 - back * 0.07,
              alignment: Alignment.bottomCenter,
              child: Opacity(
                opacity: show.clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: c.glassEdge),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [tint(0.5), tint(0.28)],
                    ),
                  ),
                  // Only the front card shows what's on it.
                  child: Opacity(
                    opacity: (1 - back * 1.6).clamp(0.0, 1.0),
                    child: faces[i],
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
    }
    cards.sort((a, b) => b.depth.compareTo(a.depth));
    return [for (final card in cards) card.card];
  }
}

/// What's on one of those cards: four covers, which mix it is, its name.
class _MixArtFace extends StatelessWidget {
  const _MixArtFace({required this.mix});
  final _MixCardLook mix;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget tile(int i) => DefaultCover(seed: mix.seeds[i], size: 90, radius: 0);
    return SizedBox(
      width: MixArt._width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 15, 14, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                width: 180,
                child: Column(
                  children: [
                    Row(children: [tile(0), tile(1)]),
                    Row(children: [tile(2), tile(3)]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 13),
            Text(
              mix.kind,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              mix.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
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
