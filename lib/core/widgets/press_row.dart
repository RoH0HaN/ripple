import 'package:material_ui/material_ui.dart';

/// A list row that lights up under your finger and fades back, like iOS.
///
/// It replaces InkWell for song rows: an InkWell brings a dozen widgets
/// (hover, focus, ink…) to every row, and a fast scroll or a jump to a
/// letter builds a whole screen of rows in one frame.
class PressRow extends StatefulWidget {
  const PressRow({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = 14,
    this.lit = false,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;

  /// Stays lit, in the accent colour (a selected song).
  final bool lit;

  @override
  State<PressRow> createState() => _PressRowState();
}

class _PressRowState extends State<PressRow>
    with SingleTickerProviderStateMixin {
  final _light = ValueNotifier<double>(0);
  AnimationController? _fade; // made at the first press only

  void _down() {
    final fade = _fade ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() => _light.value = _fade!.value);
    fade.value = 1;
  }

  void _up() => _fade?.reverse();

  @override
  void dispose() {
    _fade?.dispose();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    final onLongPress = widget.onLongPress;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: onTap == null ? null : (_) => _down(),
      onTapUp: onTap == null ? null : (_) => _up(),
      onTapCancel: onTap == null ? null : _up,
      onTap: onTap,
      onLongPress: onLongPress,
      child: CustomPaint(
        painter: _LightPainter(
          light: _light,
          color: Theme.of(context).colorScheme.onSurface,
          radius: widget.radius,
          steady: widget.lit ? Theme.of(context).colorScheme.primary : null,
        ),
        child: widget.child,
      ),
    );
  }
}

class _LightPainter extends CustomPainter {
  _LightPainter({
    required this.light,
    required this.color,
    required this.radius,
    this.steady,
  }) : super(repaint: light);
  final ValueNotifier<double> light;
  final Color color;
  final double radius;
  final Color? steady;

  @override
  void paint(Canvas canvas, Size size) {
    final steady = this.steady;
    if (light.value <= 0 && steady == null) return;
    // A little wider than the row, so the cover isn't at its very edge.
    final box = RRect.fromRectAndRadius(
      Rect.fromLTRB(-8, 0, size.width + 8, size.height),
      Radius.circular(radius),
    );
    if (steady != null) {
      // A hair lower than the row: two lit ones in a row stay two.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(-8, 1.5, size.width + 8, size.height - 1.5),
          Radius.circular(radius),
        ),
        Paint()..color = steady.withValues(alpha: 0.13),
      );
    }
    if (light.value > 0) {
      canvas.drawRRect(
        box,
        Paint()..color = color.withValues(alpha: 0.09 * light.value),
      );
    }
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      old.light != light ||
      old.color != color ||
      old.radius != radius ||
      old.steady != steady;
}
