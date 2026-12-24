import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/utils/alphabet.dart';
import '../../core/widgets/frost.dart';

/// The A–Z strip at the right edge of the song list.
///
/// Resting: a slim pill of letters, with a dot of the accent colour that
/// springs to the letter you're at while the list scrolls. Touched: the
/// pill bulges out like liquid where your finger is, its letters swell, and
/// a frosted bubble shows the letter; the list jumps along.
///
/// Everything moves by repainting this small strip only, and the letters
/// are laid out once, so it never slows the list down.
class AlphabetBar extends StatefulWidget {
  const AlphabetBar({
    super.key,
    required this.current,
    required this.onLetter,
    required this.onHold,
  });

  static const width = 24.0;

  /// The letter of the songs on screen (its place in [indexLetters]).
  final ValueListenable<int> current;

  /// The finger reached a letter.
  final ValueChanged<int> onLetter;

  /// true while a finger is on the bar.
  final ValueChanged<bool> onHold;

  @override
  State<AlphabetBar> createState() => _AlphabetBarState();
}

class _AlphabetBarState extends State<AlphabetBar>
    with TickerProviderStateMixin {
  static const _bubble = 68.0;

  bool _held = false;
  int _letter = 0; // under the finger (stays while the bubble fades)
  final _finger = ValueNotifier<double>(0);

  /// 0 = resting, 1 = swollen. A spring, so it overshoots a little.
  late final _lift = AnimationController.unbounded(vsync: this);

  /// Where the accent dot is, in letters.
  late final _dot = AnimationController.unbounded(
    vsync: this,
    value: widget.current.value.toDouble(),
  );

  _Glyphs? _glyphs;

  @override
  void initState() {
    super.initState();
    widget.current.addListener(_moveDot);
  }

  @override
  void didUpdateWidget(AlphabetBar old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current) {
      old.current.removeListener(_moveDot);
      widget.current.addListener(_moveDot);
      _moveDot();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = context.colors;
    final font = DefaultTextStyle.of(context).style;
    final next = _Glyphs.key(c, font);
    if (_glyphs?.madeFor == next) return;
    _glyphs?.dispose();
    _glyphs = _Glyphs(c, font);
  }

  @override
  void dispose() {
    widget.current.removeListener(_moveDot);
    // Taken off the screen under a finger (a search, another tab): let go.
    if (_held) {
      final onHold = widget.onHold;
      WidgetsBinding.instance.addPostFrameCallback((_) => onHold(false));
    }
    _lift.dispose();
    _dot.dispose();
    _finger.dispose();
    _glyphs?.dispose();
    super.dispose();
  }

  void _spring(AnimationController it, double to, double damping) {
    if (MediaQuery.disableAnimationsOf(context)) {
      it.value = to;
      return;
    }
    it.animateWith(
      SpringSimulation(
        SpringDescription(mass: 1, stiffness: 420, damping: damping),
        it.value,
        to,
        it.velocity,
      ),
    );
  }

  void _moveDot() => _spring(_dot, widget.current.value.toDouble(), 34);

  void _touch(double y, double pitch) {
    final last = indexLetters.length - 1;
    _finger.value = y.clamp(pitch / 2, (last + 0.5) * pitch);
    final i = (y / pitch).floor().clamp(0, last);
    final first = !_held;
    if (!first && i == _letter) return;
    if (first) {
      _held = true;
      widget.onHold(true);
      _spring(_lift, 1, 26);
    }
    setState(() => _letter = i); // the letter in the bubble
    HapticFeedback.selectionClick();
    widget.onLetter(i);
  }

  void _release() {
    if (!_held) return;
    _held = false;
    _spring(_lift, 0, 36);
    widget.onHold(false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        // No room (the keyboard is up on a small phone): leave it out.
        if (box.maxHeight < 140) return const SizedBox.shrink();
        // Letters at most 18 px apart, in the middle of the space.
        final pitch = math.min(box.maxHeight / indexLetters.length, 18.0);
        final height = pitch * indexLetters.length;
        return Center(
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragDown: (d) => _touch(d.localPosition.dy, pitch),
              onVerticalDragUpdate: (d) => _touch(d.localPosition.dy, pitch),
              onVerticalDragEnd: (_) => _release(),
              onVerticalDragCancel: _release,
              child: SizedBox(
                width: AlphabetBar.width,
                height: height,
                child: Stack(
                  clipBehavior: Clip.none, // the wave and bubble go outside
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _WavePainter(
                            glyphs: _glyphs!,
                            lift: _lift,
                            finger: _finger,
                            dot: _dot,
                            track: c.glass,
                            // Hides the song times under the bulge.
                            solid: Color.alphaBlend(c.glass, c.background),
                            edge: c.glassEdge,
                            accent: c.accent,
                          ),
                        ),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: Listenable.merge([_lift, _finger]),
                      builder: (context, letter) {
                        final lift = _lift.value;
                        if (lift < 0.02) return const SizedBox.shrink();
                        return Positioned(
                          right: AlphabetBar.width + 46,
                          top: (_finger.value - _bubble / 2).clamp(
                            0.0,
                            height - _bubble,
                          ),
                          width: _bubble,
                          height: _bubble,
                          child: IgnorePointer(
                            child: Transform.scale(
                              scale: 0.55 + 0.45 * lift,
                              alignment: Alignment.centerRight,
                              child: Frost(
                                radius: _bubble / 2,
                                show: lift,
                                child: letter!,
                              ),
                            ),
                          ),
                        );
                      },
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 160),
                          switchInCurve: Curves.easeOutBack,
                          transitionBuilder: (child, a) =>
                              ScaleTransition(scale: a, child: child),
                          // Only the new letter: no pile-up while sliding.
                          layoutBuilder: (now, _) =>
                              now ?? const SizedBox.shrink(),
                          child: Text(
                            indexLetters[_letter],
                            key: ValueKey(_letter),
                            style: TextStyle(
                              fontSize: 32,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              color: c.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Every letter laid out once, in each colour it can have.
class _Glyphs {
  _Glyphs(RippleColors c, TextStyle font) : madeFor = key(c, font) {
    List<TextPainter> all(Color color, FontWeight weight) => [
      for (final letter in indexLetters.split(''))
        TextPainter(
          text: TextSpan(
            text: letter,
            style: font.copyWith(
              fontSize: size,
              height: 1,
              fontWeight: weight,
              color: color,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
    idle = all(c.textPrimary.withValues(alpha: 0.62), FontWeight.w600);
    lit = all(c.accent, FontWeight.w800);
    onDot = all(c.background, FontWeight.w800);
  }

  static const size = 10.5;

  static Object key(RippleColors c, TextStyle font) =>
      (c.textPrimary, c.accent, c.background, font);

  final Object madeFor;
  late final List<TextPainter> idle; // resting
  late final List<TextPainter> lit; // near the finger
  late final List<TextPainter> onDot; // on the accent dot

  void dispose() {
    for (final p in [...idle, ...lit, ...onDot]) {
      p.dispose();
    }
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.glyphs,
    required this.lift,
    required this.finger,
    required this.dot,
    required this.track,
    required this.solid,
    required this.edge,
    required this.accent,
  }) : super(repaint: Listenable.merge([lift, finger, dot]));

  final _Glyphs glyphs;
  final Animation<double> lift;
  final ValueListenable<double> finger;
  final Animation<double> dot;
  final Color track; // the pill, resting
  final Color solid; // the pill, bulging
  final Color edge;
  final Color accent;

  static const _reach = 2.4; // how many letters the wave spreads over
  static const _push = 34.0; // how far it pushes them out
  static const _half = 7.5; // half the pill's width

  /// How much the wave lifts whatever is at height [y] (0 to about 1).
  double _waveAt(double y, double pitch) {
    final far = (y - finger.value) / pitch / _reach;
    return lift.value * math.exp(-far * far / 2);
  }

  /// The pill, with its left side pushed out by the wave.
  Path _pill(double middle, double height, double pitch) {
    final left = middle - _half, right = middle + _half;
    final top = -8 + _half, bottom = height + 8 - _half;
    double edge(double y) => left - _waveAt(y, pitch) * (_push + 5);
    Radius cap(double from) => Radius.elliptical((right - from) / 2, _half);

    final path = Path()
      ..moveTo(right, top)
      ..arcToPoint(
        Offset(edge(top), top),
        radius: cap(edge(top)),
        clockwise: false,
      );
    if (lift.value.abs() > 0.002) {
      for (var y = top + 4; y < bottom; y += 4) {
        path.lineTo(edge(y), y);
      }
    }
    return path
      ..lineTo(edge(bottom), bottom)
      ..arcToPoint(
        Offset(right, bottom),
        radius: cap(edge(bottom)),
        clockwise: false,
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final last = indexLetters.length - 1;
    final pitch = size.height / indexLetters.length;
    final middle = size.width / 2 + 1.5; // clear of the song times
    final up = lift.value;
    final rest = (1 - up).clamp(0.0, 1.0);

    // The pill the letters sit on.
    final pill = _pill(middle, size.height, pitch);
    canvas.drawPath(
      pill,
      Paint()..color = Color.lerp(track, solid, up.clamp(0.0, 1.0))!,
    );
    canvas.drawPath(
      pill,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = edge,
    );

    // The dot on the letter you're at; it melts into the wave.
    final at = dot.value.clamp(0.0, last.toDouble());
    if (rest > 0) {
      canvas.drawCircle(
        Offset(middle, (at + 0.5) * pitch),
        _half * rest,
        Paint()..color = accent,
      );
    }

    // Too little room for all of them: draw every 2nd or 3rd. Sliding
    // still goes through every letter.
    final step = (11 / pitch).ceil();
    // Swollen letters mustn't run into each other.
    final grow = math.min(0.75, math.max(0.0, pitch * step / 9 - 1));
    final near = (at + 0.5).floor().clamp(0, last);
    for (var i = 0; i <= last; i++) {
      final onDot = i == near && rest > 0.5;
      // '#' is always there, with room above it, and so is the dot's.
      final shown = i == last || (i % step == 0 && last - i >= step);
      final besideDot = step > 1 && rest > 0.5 && (i - near).abs() < step;
      if (!onDot && (!shown || besideDot)) continue;

      final y = (i + 0.5) * pitch;
      final wave = _waveAt(y, pitch);
      final glyph = onDot
          ? glyphs.onDot[i]
          : (wave > 0.45 ? glyphs.lit : glyphs.idle)[i];
      canvas.save();
      canvas.translate(middle - wave * _push, y);
      canvas.scale(1 + wave * grow);
      glyph.paint(canvas, Offset(-glyph.width / 2, -glyph.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.glyphs != glyphs ||
      old.lift != lift ||
      old.finger != finger ||
      old.dot != dot ||
      old.track != track ||
      old.solid != solid ||
      old.edge != edge ||
      old.accent != accent;
}
