import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../theme/ripple_colors.dart';

bool _isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// Page background colours from the design (for fades).
Color pageBackground(BuildContext context) =>
    _isDark(context) ? const Color(0xFF0C0A14) : const Color(0xFFF3F0F8);

Color dangerText(BuildContext context) =>
    _isDark(context) ? const Color(0xFFFFB4B4) : const Color(0xFFC62F35);

enum InsetTone { sunken, raised, danger }

/// A FLAT surface for things that sit inside a Glass card: inputs,
/// small buttons, segments. Never put a Glass inside a Glass: two blurs
/// stacked on top of each other flicker on Android.
class Inset extends StatelessWidget {
  const Inset({
    super.key,
    required this.child,
    this.tone = InsetTone.sunken,
    this.radius = 16,
    this.padding,
    this.height,
    this.width,
  });

  final Widget child;
  final InsetTone tone;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double? height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final dark = _isDark(context);
    final (fill, border) = switch (tone) {
      InsetTone.sunken =>
        dark
            ? (const Color(0x40000000), const Color(0x1AFFFFFF))
            : (const Color(0x0F16131F), const Color(0x1416131F)),
      InsetTone.raised =>
        dark
            ? (const Color(0x29FFFFFF), const Color(0x1AFFFFFF))
            : (const Color(0xB3FFFFFF), const Color(0xE6FFFFFF)),
      InsetTone.danger =>
        dark
            ? (const Color(0x1FFF5A5A), const Color(0x2EFF7878))
            : (const Color(0x1AE5484D), const Color(0x40E5484D)),
    };
    return Container(
      width: width,
      height: height,
      padding: padding,
      alignment: height != null ? Alignment.center : null,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
      ),
      child: child,
    );
  }
}

/// The design's solid button: white on dark, ink on light ("Join", "Continue").
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.height = 50,
    this.width,
    this.radius = 16,
    this.leading,
  });

  final String label;
  final VoidCallback? onTap;
  final bool busy;
  final double height;
  final double? width;
  final double radius;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final dark = _isDark(context);
    final bg = dark ? const Color(0xF0FFFFFF) : const Color(0xFF16131F);
    final fg = dark ? const Color(0xFF120E1F) : Colors.white;
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        height: height,
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: busy
            ? SizedBox(
                width: 20,
                height: 20,
                child: GlassProgressIndicator.circular(
                  size: 18,
                  strokeWidth: 2.2,
                  color: fg,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 10)],
                  Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Ripple's concentric rings (from the logo), used as artwork.
class RippleRings extends StatelessWidget {
  const RippleRings({super.key, this.size = 170, this.dot = true});
  final double size;
  final bool dot;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _RingsPainter(
      color: _isDark(context) ? Colors.white : const Color(0xFF16131F),
      dot: dot,
    ),
  );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.color, required this.dot});
  final Color color;
  final bool dot;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;
    const rings = [
      (0.41, 0.55),
      (0.68, 0.30),
      (1.0, 0.14),
    ]; // (radius, opacity)
    for (final (f, o) in rings) {
      canvas.drawCircle(
        center,
        r * f - 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color.withValues(alpha: o),
      );
    }
    if (dot) {
      final d = r * 0.18;
      canvas.drawCircle(
        center,
        d * 1.6,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
      canvas.drawCircle(center, d, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.color != color || old.dot != dot;
}

// ======================================================================
// Design tokens that aren't in RippleColors (taken from the design files)
// ======================================================================

/// Idle filter chip ("Favourites", "Playlists"…): white 8% on dark.
Color chipIdle(BuildContext context) =>
    _isDark(context) ? const Color(0x14FFFFFF) : const Color(0x94FFFFFF);

/// Track behind the System / Light / Dark segmented control.
Color segmentTrack(BuildContext context) =>
    _isDark(context) ? const Color(0x40000000) : const Color(0x1216131F);

/// Switch track when off.
Color switchOff(BuildContext context) =>
    _isDark(context) ? const Color(0x2EFFFFFF) : const Color(0x2616131F);

/// Section heading above a settings group: 13 / 600 / caps / 70%.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.top = 14});
  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(6, top, 0, 10),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.8,
        color: context.colors.textPrimary.withValues(alpha: 0.7),
      ),
    ),
  );
}

/// iOS 27 style switch from liquid_glass_widgets: a glass lens lifts out
/// while you drag it. Accent colour when on.
class RippleSwitch extends StatelessWidget {
  const RippleSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => GlassSwitch(
    value: value,
    onChanged: onChanged,
    activeColor: context.colors.accent,
    inactiveColor: switchOff(context),
  );
}

/// System / Light / Dark: liquid glass segmented control (the selected
/// pill slides with a jelly lens).
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelect,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final index = values.indexOf(selected);
    return SizedBox(
      width: 64.0 * values.length,
      child: GlassSegmentedControl(
        segments: [for (final v in values) GlassSegment(label: label(v))],
        selectedIndex: index < 0 ? 0 : index,
        onSegmentSelected: (i) => onSelect(values[i]),
        backgroundColor: segmentTrack(context),
        selectedTextStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        ),
        unselectedTextStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: c.textPrimary.withValues(alpha: 0.75),
        ),
      ),
    );
  }
}

/// Filter chip from the Library design: 36 high, white when selected.
class FilterChipPill extends StatefulWidget {
  const FilterChipPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<FilterChipPill> createState() => _FilterChipPillState();
}

/// Light chip (no live glass: a row of glass layers lags while it
/// scrolls). It springs down under your finger and bounces back.
class _FilterChipPillState extends State<FilterChipPill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final selected = widget.selected;
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: Duration(milliseconds: _down ? 90 : 380),
        curve: _down ? Curves.easeOut : Curves.elasticOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.solid : chipIdle(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _isDark(context)
                  ? const Color(0x1AFFFFFF)
                  : const Color(0xD9FFFFFF),
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: selected ? c.onSolid : c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades content out where it slides under the status bar (top) or the
/// floating player / tab bar (bottom). Ignores touches.
class EdgeFade extends StatelessWidget {
  const EdgeFade.top({super.key, required this.height})
    : top = true,
      solidUntil = 0.45;
  const EdgeFade.bottom({super.key, required this.height})
    : top = false,
      solidUntil = 0.6;

  final bool top;
  final double height;
  final double solidUntil;

  @override
  Widget build(BuildContext context) {
    final bg = pageBackground(context);
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: top ? Alignment.bottomCenter : Alignment.topCenter,
              end: top ? Alignment.topCenter : Alignment.bottomCenter,
              colors: [
                bg.withValues(alpha: 0),
                // At the bottom, light enough for the list to show through
                // the glass bars.
                bg.withValues(alpha: top ? 0.94 : 0.62),
              ],
              stops: [0, solidUntil],
            ),
          ),
        ),
      ),
    );
  }
}
