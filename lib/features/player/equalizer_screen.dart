import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/gestures.dart'
    show GestureDisposition, PanGestureRecognizer, PointerDownEvent;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import 'equalizer.dart';
import 'glow_providers.dart';

/// Equalizer: one big card with the sound curve you drag directly, and a
/// row of preset cards, each with a little picture of its curve.
class EqualizerScreen extends ConsumerWidget {
  const EqualizerScreen({super.key});

  static Route<void> route() =>
      CupertinoPageRoute(builder: (_) => const EqualizerScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eq = ref.watch(equalizerProvider);
    final ctl = ref.read(equalizerProvider.notifier);
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: ListView(
          padding: EdgeInsets.fromLTRB(0, top + 8, 0, bottom + 32),
          children: [
            // ---- Top bar: back · title · on/off
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  GlassTapButton(
                    width: 44,
                    height: 44,
                    semanticLabel: 'Back',
                    onTap: () => Navigator.of(context).pop(),
                    child: const Center(
                      child: RippleIcon(RippleIcons.back, size: 22),
                    ),
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        'Equalizer',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  RippleSwitch(value: eq.enabled, onChanged: ctl.setEnabled),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // ---- What's on now
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Text(
                  eq.enabled ? eq.preset.label : 'Off',
                  key: ValueKey(eq.label),
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: eq.enabled ? c.textPrimary : c.textSecondary,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 2, 26, 14),
              child: Text(
                eq.enabled
                    ? 'Slide up or down on a band to shape the sound'
                    : 'Turn it on, or pick a preset below',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            ),

            // ---- The curve
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Glass(
                radius: 28,
                padding: const EdgeInsets.fromLTRB(6, 18, 6, 12),
                child: _CurveEditor(
                  gains: eq.gains,
                  enabled: eq.enabled,
                  onChanged: ctl.setBand,
                ),
              ),
            ),

            // ---- Presets
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: SectionLabel('Presets', top: 26),
            ),
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: EqPreset.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final p = EqPreset.values[i];
                  return _PresetCard(
                    label: p.label,
                    gains: p == EqPreset.custom ? eq.custom : p.gains,
                    selected: eq.enabled && eq.preset == p,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ctl.setPreset(p);
                    },
                  );
                },
              ),
            ),

            // ---- Reset + note
            const SizedBox(height: 22),
            Center(
              child: _PillButton(
                label: 'Reset to Flat',
                icon: RippleIcons.refresh,
                onTap: eq.enabled && eq.preset != EqPreset.flat
                    ? () {
                        HapticFeedback.lightImpact();
                        ctl.reset();
                      }
                    : null,
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                'Applies to everything you play on this phone. '
                'In Listen Together, everyone keeps their own.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: c.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- The curve editor ----------------

/// Takes the finger the moment it lands. A normal drag has to win it from
/// the page first, and the page wins every straight up or down slide: that's
/// why it scrolled instead of moving the band.
class _HoldNow extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _CurveEditor extends StatefulWidget {
  const _CurveEditor({
    required this.gains,
    required this.enabled,
    required this.onChanged,
  });
  final List<double> gains;
  final bool enabled;
  final void Function(int band, double db) onChanged;

  @override
  State<_CurveEditor> createState() => _CurveEditorState();
}

class _CurveEditorState extends State<_CurveEditor>
    with SingleTickerProviderStateMixin {
  static const _height = 230.0;
  static const _pad = 22.0; // room above and below for the dots

  int? _active; // the band being dragged
  double _y = 0; // where its dot would be, following your finger
  int _lastStep = 0;

  // Smoothly animates between presets.
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late List<double> _from = widget.gains;
  late List<double> _to = widget.gains;

  @override
  void didUpdateWidget(_CurveEditor old) {
    super.didUpdateWidget(old);
    if (!_same(widget.gains, _to)) {
      _from = _current;
      _to = widget.gains;
      if (_active != null) {
        // Following your finger: no animation.
        _from = _to;
        _anim.value = 1;
      } else {
        _anim.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  List<double> get _current {
    final t = Curves.easeOutCubic.transform(_anim.value);
    return [
      for (var i = 0; i < _to.length; i++) _from[i] + (_to[i] - _from[i]) * t,
    ];
  }

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  double _xOf(int i, double width) {
    final step = width / kEqFrequencies.length;
    return step * (i + 0.5);
  }

  int _bandAt(double x, double width) => (x / (width / kEqFrequencies.length))
      .floor()
      .clamp(0, kEqFrequencies.length - 1);

  double _dbAt(double y) {
    final f = ((y - _pad) / (_height - 2 * _pad)).clamp(0.0, 1.0);
    var db = kEqMaxDb - f * 2 * kEqMaxDb;
    db = (db * 2).round() / 2; // half-dB steps
    if (db.abs() < 0.75) db = 0; // easy to land back on 0
    return db;
  }

  double _yOf(double db) =>
      _pad + (kEqMaxDb - db) / (2 * kEqMaxDb) * (_height - 2 * _pad);

  /// Your finger is on a band: take hold of its dot, wherever in the column
  /// you touched. The sound only changes once you move.
  void _grab(Offset p, double width) {
    final band = _bandAt(p.dx, width);
    _y = _yOf(widget.gains[band]);
    _lastStep = widget.gains[band].round();
    setState(() => _active = band);
    HapticFeedback.selectionClick();
  }

  /// The dot moves as far as your finger does.
  void _drag(double dy) {
    final band = _active;
    if (band == null) return;
    // Stops at the ends, so turning round works at once.
    _y = (_y + dy).clamp(_pad, _height - _pad);
    final db = _dbAt(_y);
    if (db == widget.gains[band]) return;
    final step = db.round();
    if (step != _lastStep) {
      _lastStep = step;
      HapticFeedback.selectionClick();
    }
    widget.onChanged(band, db);
  }

  void _end() {
    if (mounted && _active != null) setState(() => _active = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return Column(
          children: [
            RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                _HoldNow: GestureRecognizerFactoryWithHandlers<_HoldNow>(
                  _HoldNow.new,
                  (it) => it
                    ..onStart = ((d) => _grab(d.localPosition, width))
                    ..onUpdate = ((d) => _drag(d.delta.dy))
                    ..onEnd = ((_) => _end())
                    ..onCancel = _end,
                ),
              },
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) => CustomPaint(
                  size: Size(width, _height),
                  painter: _CurvePainter(
                    gains: _current,
                    active: _active,
                    enabled: widget.enabled,
                    accent: c.accent,
                    ink: c.textPrimary,
                    knob: c.solid,
                    paper: c.background,
                    pad: _pad,
                    xOf: (i) => _xOf(i, width),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (var i = 0; i < kEqFrequencies.length; i++)
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          _hz(kEqFrequencies[i]),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _active == i
                                ? c.accent
                                : c.textPrimary.withValues(alpha: 0.8),
                          ),
                        ),
                        Text(
                          _db(widget.gains[i]),
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

String _hz(double hz) => hz >= 1000
    ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}k'
    : hz.toStringAsFixed(0);

String _db(double db) {
  if (db == 0) return '0 dB';
  final n = db.toStringAsFixed(db % 1 == 0 ? 0 : 1);
  return '${db > 0 ? '+' : ''}$n dB';
}

/// A smooth line through points (Catmull-Rom, turned into cubic Béziers).
Path _smooth(List<Offset> pts) {
  final path = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = i == 0 ? pts[i] : pts[i - 1];
    final p1 = pts[i];
    final p2 = pts[i + 1];
    final p3 = i + 2 < pts.length ? pts[i + 2] : p2;
    final c1 = p1 + (p2 - p0) / 6;
    final c2 = p2 - (p3 - p1) / 6;
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return path;
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.gains,
    required this.active,
    required this.enabled,
    required this.accent,
    required this.ink,
    required this.knob,
    required this.paper,
    required this.pad,
    required this.xOf,
  });

  final List<double> gains;
  final int? active;
  final bool enabled;
  final Color accent, ink, knob, paper;
  final double pad;
  final double Function(int) xOf;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    double yOf(double db) =>
        pad + (kEqMaxDb - db) / (2 * kEqMaxDb) * (h - 2 * pad);
    final zero = yOf(0);
    final color = enabled ? accent : ink.withValues(alpha: 0.35);

    // Guides: +12, +6, 0, −6, −12 dB.
    final guide = Paint()
      ..color = ink.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    for (final db in [-12.0, -6.0, 6.0, 12.0]) {
      final y = yOf(db);
      canvas.drawLine(Offset(8, y), Offset(size.width - 8, y), guide);
    }
    // Dashed 0 dB line.
    final zeroPaint = Paint()
      ..color = ink.withValues(alpha: 0.22)
      ..strokeWidth = 1.2;
    for (double x = 8; x < size.width - 8; x += 9) {
      canvas.drawLine(Offset(x, zero), Offset(x + 4, zero), zeroPaint);
    }
    // A faint column behind each band; brighter while dragging it.
    for (var i = 0; i < gains.length; i++) {
      final col = Paint()
        ..color = ink.withValues(alpha: active == i ? 0.07 : 0.025);
      final x = xOf(i);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, h / 2), width: 34, height: h - 8),
          const Radius.circular(17),
        ),
        col,
      );
    }

    // The curve: flat to the edges, then through the five dots.
    final pts = [
      Offset(0, yOf(gains.first)),
      for (var i = 0; i < gains.length; i++) Offset(xOf(i), yOf(gains[i])),
      Offset(size.width, yOf(gains.last)),
    ];
    final line = _smooth(pts);

    // Fill between the curve and 0 dB, fading away from the line.
    final fill = Path.from(line)
      ..lineTo(size.width, zero)
      ..lineTo(0, zero)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, pad),
          Offset(0, h - pad),
          [
            color.withValues(alpha: 0.30),
            color.withValues(alpha: 0.04),
            color.withValues(alpha: 0.30),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );
    // Soft glow under the line, then the line.
    canvas.drawPath(
      line,
      Paint()
        ..color = color.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );

    // Dots.
    for (var i = 0; i < gains.length; i++) {
      final p = Offset(xOf(i), yOf(gains[i]));
      final big = active == i;
      if (big) {
        canvas.drawCircle(
          p,
          20,
          Paint()..color = color.withValues(alpha: 0.18),
        );
      }
      canvas.drawCircle(
        p.translate(0, 1.5),
        big ? 12 : 10,
        Paint()..color = const Color(0x33000000),
      );
      canvas.drawCircle(p, big ? 12 : 10, Paint()..color = knob);
      canvas.drawCircle(
        p,
        big ? 12 : 10,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    // While dragging: the value in a little bubble above the dot.
    if (active case final i?) {
      final p = Offset(xOf(i), yOf(gains[i]));
      final tp = TextPainter(
        text: TextSpan(
          text: _db(gains[i]),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: paper,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = tp.width + 16;
      final cx = p.dx.clamp(w / 2 + 4, size.width - w / 2 - 4).toDouble();
      // Above the dot, or below it near the top.
      final above = p.dy - 22 - 24 > 0;
      final cy = above ? p.dy - 34 : p.dy + 34;
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: w, height: 24),
        const Radius.circular(12),
      );
      canvas.drawRRect(r, Paint()..color = ink);
      tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.active != active ||
      old.enabled != enabled ||
      old.accent != accent ||
      old.ink != ink ||
      !_sameList(old.gains, gains);

  static bool _sameList(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return a.length == b.length;
  }
}

// ---------------- Presets ----------------

class _PresetCard extends StatefulWidget {
  const _PresetCard({
    required this.label,
    required this.gains,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final List<double> gains;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PresetCard> createState() => _PresetCardState();
}

class _PresetCardState extends State<_PresetCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sel = widget.selected;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.94 : 1,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 104,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          decoration: BoxDecoration(
            color: sel ? c.accent.withValues(alpha: 0.18) : c.glass,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: sel ? c.accent : c.glassEdge,
              width: sel ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _MiniCurvePainter(
                    gains: widget.gains,
                    color: sel
                        ? c.accent
                        : c.textPrimary.withValues(alpha: 0.55),
                    zero: c.textPrimary.withValues(alpha: 0.15),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w600,
                  color: sel
                      ? c.textPrimary
                      : c.textPrimary.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniCurvePainter extends CustomPainter {
  _MiniCurvePainter({
    required this.gains,
    required this.color,
    required this.zero,
  });
  final List<double> gains;
  final Color color, zero;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    double yOf(double db) => h / 2 - db / kEqMaxDb * (h / 2 - 2);
    canvas.drawLine(
      Offset(0, h / 2),
      Offset(size.width, h / 2),
      Paint()
        ..color = zero
        ..strokeWidth = 1,
    );
    final step = size.width / (gains.length - 1);
    final line = _smooth([
      for (var i = 0; i < gains.length; i++) Offset(step * i, yOf(gains[i])),
    ]);
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_MiniCurvePainter old) =>
      old.color != color || old.zero != zero || old.gains != gains;
}

// ---------------- Small pill button ----------------

class _PillButton extends StatelessWidget {
  const _PillButton({required this.label, required this.icon, this.onTap});
  final String label;
  final RippleIconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = onTap != null;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: on ? 1 : 0.4,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: c.glass,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.glassEdge),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RippleIcon(icon, size: 16, color: c.accent),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
