import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../player/glow_providers.dart';
import '../player/player_providers.dart';
import 'mix_logic.dart';
import 'mix_providers.dart';
import 'mix_screen.dart';
import 'mix_widgets.dart';

/// Where card [i] of [n] is when the stack stands at [at] (1.5 = halfway
/// between the second and the third). 0 = in front, 1 = just behind it, and
/// so on; between -1 and 0 it's on its way out to the left (or back in).
double stackDepth(int i, double at, int n) {
  final d = (i - at) % n; // 0 up to n, also for a negative number
  return d > n - 1 ? d - n : d;
}

/// Your mixes as a stack of cards. Swipe the front one to the left and the
/// next comes up; to the right, and the one before it comes back. Only
/// sideways swipes are caught, so the page still scrolls from here.
class MixStack extends ConsumerStatefulWidget {
  const MixStack({super.key, required this.mixes});
  final List<Mix> mixes; // at least one

  @override
  ConsumerState<MixStack> createState() => _MixStackState();
}

class _MixStackState extends ConsumerState<MixStack>
    with SingleTickerProviderStateMixin {
  static const _peek = 10.0; // how far each card sticks out below

  /// Which card is in front. It just counts on, past the last one too.
  late final _at = AnimationController.unbounded(
    vsync: this,
    value: _frontIndex().toDouble(),
  );
  late int _goal = _frontIndex(); // where it is, or is springing to
  double _width = 1;

  // While it springs: did it come from below its goal? (null = it doesn't.)
  bool? _rising;

  /// Where the stack is drawn. A spring goes a little past its goal and
  /// comes back; the front card would wobble sideways after a swipe to the
  /// left and not after one to the right. So it stops at the goal.
  double get _shown => switch (_rising) {
    true => _at.value.clamp(double.negativeInfinity, _goal.toDouble()),
    false => _at.value.clamp(_goal.toDouble(), double.infinity),
    null => _at.value,
  };

  int get _n => widget.mixes.length;

  /// The card you left in front.
  int _frontIndex() {
    final front = ref.read(mixFrontProvider);
    final i = widget.mixes.indexWhere((m) => m.kind == front);
    return i < 0 ? 0 : i;
  }

  @override
  void didUpdateWidget(MixStack old) {
    super.didUpdateWidget(old);
    // One came or went ("Missed" needs a while): keep the same one in front.
    if (!listEquals(
      [for (final m in old.mixes) m.kind],
      [for (final m in widget.mixes) m.kind],
    )) {
      _goal = _frontIndex();
      _rising = null;
      _at.value = _goal.toDouble();
    }
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  void _dragStart(DragStartDetails _) {
    final at = _shown;
    _rising = null;
    _at.value = at; // (this stops the spring)
  }

  void _drag(DragUpdateDetails d) {
    // One card at a time.
    _at.value = (_at.value - (d.primaryDelta ?? 0) / _width).clamp(
      _goal - 1.0,
      _goal + 1.0,
    );
  }

  void _dragEnd(DragEndDetails d) {
    final speed = -(d.primaryVelocity ?? 0) / _width; // cards a second
    final moved = _at.value - _goal;
    var step = 0;
    if (speed.abs() > 1.2) {
      // A flick; one back towards the middle only cancels.
      if (moved * speed >= 0) step = speed.sign.toInt();
    } else if (moved.abs() > 0.3) {
      step = moved.sign.toInt();
    }
    if (step != 0) {
      HapticFeedback.lightImpact();
      _goal += step;
      ref.read(mixFrontProvider.notifier).show(widget.mixes[_goal % _n].kind);
    }
    _settle(speed);
  }

  void _settle(double speed) {
    final goal = _goal.toDouble();
    _rising = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      _at.value = goal;
      return;
    }
    _rising = _at.value < goal;
    _at
        .animateWith(
          SpringSimulation(
            const SpringDescription(mass: 1, stiffness: 240, damping: 30),
            _at.value,
            goal,
            speed.clamp(-6.0, 6.0),
          ),
        )
        .then((_) {
          // A spring stops a hair beside its goal.
          if (!mounted) return;
          _rising = null;
          _at.value = goal;
        });
  }

  void _open() =>
      Navigator.of(context)
          .push(MixScreen.route(widget.mixes[_goal % _n].kind));

  @override
  Widget build(BuildContext context) {
    final n = _n;
    final behind = n > 3 ? 2 : n - 1; // cards you see sticking out
    // Made once per build, not at every frame of a swipe.
    final faces = [
      for (final (i, mix) in widget.mixes.indexed)
        RepaintBoundary(
          child: _Face(mix: mix, place: n > 1 ? '${i + 1} OF $n' : null),
        ),
    ];
    final colors = [
      for (final mix in widget.mixes)
        ref.watch(
          coverGlowsProvider((
            id: mix.songs.first.id,
            title: mix.songs.first.title,
          )),
        ),
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: 16 + behind * _peek),
      child: LayoutBuilder(
        builder: (context, box) {
          _width = box.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _open,
            onHorizontalDragStart: n > 1 ? _dragStart : null,
            onHorizontalDragUpdate: n > 1 ? _drag : null,
            onHorizontalDragEnd: n > 1 ? _dragEnd : null,
            onHorizontalDragCancel: n > 1 ? () => _settle(0) : null,
            child: AnimatedBuilder(
              animation: _at,
              builder: (context, _) => Stack(
                clipBehavior: Clip.none, // cards leave over the edge
                children: _cards(faces, colors),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The cards from back to front.
  List<Widget> _cards(List<Widget> faces, List<List<Color>> colors) {
    final n = faces.length;
    final cards = <({double depth, Widget card})>[];
    void add(int i, double depth, {double show = 1, bool ghost = false}) {
      // The fourth is out of sight, and fades in as it moves up.
      final seen = (3 - depth).clamp(0.0, 1.0) * show;
      if (seen <= 0) return;
      cards.add((
        depth: depth,
        card: _Card(
          key: ValueKey((widget.mixes[i].kind, ghost)),
          depth: depth,
          width: _width,
          peek: _peek,
          show: seen,
          colors: colors[i],
          child: faces[i],
        ),
      ));
    }

    for (var i = 0; i < n; i++) {
      final depth = stackDepth(i, _shown, n);
      add(i, depth);
      // On its way out: it's already growing at the back of the stack.
      if (depth < 0) add(i, depth + n, show: -depth, ghost: true);
    }
    cards.sort((a, b) => b.depth.compareTo(a.depth));
    return [for (final c in cards) c.card];
  }
}

/// One card at its place in the stack.
class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.depth,
    required this.width,
    required this.peek,
    required this.show,
    required this.colors,
    required this.child,
  });
  final double depth;
  final double width;
  final double peek;
  final double show; // 0 = invisible
  final List<Color> colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final back = depth < 0 ? 0.0 : (depth > 2 ? 2.0 : depth);
    final out = depth < 0 ? depth : 0.0;

    // Solid, not see-through: you'd see the cards behind through it.
    Color tint(Color color, double strength) => Color.alphaBlend(
      c.glass,
      Color.alphaBlend(color.withValues(alpha: strength), c.background),
    ).withValues(alpha: show);

    // The words only show on the front card.
    final words = (1 - back * 1.6).clamp(0.0, 1.0);

    return IgnorePointer(
      ignoring: depth.abs() > 0.5,
      child: Transform.translate(
        offset: Offset(out * (width + 60), back * peek),
        child: Transform.rotate(
          angle: out * 0.14,
          child: Transform.scale(
            scale: 1 - back * 0.06,
            alignment: Alignment.bottomCenter,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: c.glassEdge.withValues(alpha: c.glassEdge.a * show),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    tint(colors[0], dark ? 0.50 : 0.42),
                    tint(colors[1], dark ? 0.32 : 0.26),
                  ],
                ),
              ),
              child: ExcludeSemantics(
                excluding: words < 1,
                child: Opacity(opacity: words, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What's on a card: the covers, which mix it is, its name, and Play.
class _Face extends ConsumerWidget {
  const _Face({required this.mix, this.place});
  final Mix mix;
  final String? place; // "2 OF 4"

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final artists = <String>{
      for (final s in mix.songs)
        if (mainArtist(s) case final a
            when a.isNotEmpty && !looksLikeChannel(a))
          a,
    }.take(2).join(', ');

    Widget line(String text, TextStyle? style) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          MixCover(name: mix.name, songs: mix.songs, size: 58),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(
                  [
                    mix.kind == MixKind.now
                        ? 'YOUR ${mix.part.label.toUpperCase()} MIX'
                        : mix.kind.label.toUpperCase(),
                    ?place,
                  ].join(' · '),
                  t.labelSmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 3),
                line(
                  mix.name,
                  t.bodyLarge?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                line(
                  [
                    songCount(mix.songs.length),
                    if (artists.isNotEmpty) artists,
                  ].join(' · '),
                  t.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          GlassTapButton(
            width: 44,
            height: 44,
            semanticLabel: 'Play ${mix.name}',
            onTap: () => ref
                .read(audioHandlerProvider)
                .playSongs(mix.songs, 0, whole: true),
            child: Center(
              child: RippleIcon(
                RippleIcons.play,
                size: 18,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
