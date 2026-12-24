import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../theme/ripple_colors.dart';

/// Real iOS-style frosted glass for things that pop up over the app
/// (dialogs, toasts, the A–Z bubble): what's behind is blurred and its
/// colours made richer, under a milky tint with a bright rim.
///
/// It only uses the blur that's built into Flutter's renderer, no custom
/// shader, so there's nothing to prepare the first time it's shown.
///
/// Never put it inside an Opacity / FadeTransition: the blur can't see the
/// screen from in there and pops in at the end. Fade it with [show].
class Frost extends StatelessWidget {
  const Frost({
    super.key,
    required this.child,
    this.radius = 34,
    this.show = 1,
  });

  final Widget child;
  final double radius;

  /// 0 = gone, 1 = fully there.
  final double show;

  /// Light enough that you still sense what's underneath, like iOS. More
  /// blur or tint (in [_FrostPainter]) = less see-through.
  static const _blur = 9.0;

  /// Colours [s] times richer (the usual luminance weights), like iOS
  /// materials.
  static ColorFilter _richer(double s) {
    final r = 0.2126 * (1 - s), g = 0.7152 * (1 - s), b = 0.0722 * (1 - s);
    return ColorFilter.matrix(<double>[
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0, //
      r, g, b + s, 0, 0, //
      0, 0, 0, 1, 0, //
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = show.clamp(0.0, 1.0);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Blur, colour and tint all grow from nothing, so no edge ever pops.
    // (The same widgets at 0 too: a text field inside keeps its focus.)
    final sigma = _blur * t;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, (dark ? 0.34 : 0.16) * t),
            blurRadius: 28,
            blurStyle: BlurStyle.outer, // around it only, never through it
          ),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.compose(
            outer: _richer(1 + 0.6 * t),
            inner: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          ),
          child: CustomPaint(
            painter: _FrostPainter(dark: dark, radius: radius, show: t),
            child: Opacity(opacity: t, child: child),
          ),
        ),
      ),
    );
  }
}

/// The milky tint and the rim, brightest along the top edge.
class _FrostPainter extends CustomPainter {
  const _FrostPainter({
    required this.dark,
    required this.radius,
    required this.show,
  });
  final bool dark;
  final double radius;
  final double show;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    Color c(int rgb, double opacity) =>
        Color(0xFF000000 | rgb).withValues(alpha: opacity * show);

    LinearGradient down(List<Color> colors) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    );

    final tint = dark
        ? down([c(0x453E57, 0.50), c(0x231E30, 0.58)])
        : down([c(0xFFFFFF, 0.66), c(0xF4F0FA, 0.60)]);
    canvas.drawRect(rect, Paint()..shader = tint.createShader(rect));

    final rim = dark
        ? down([c(0xFFFFFF, 0.38), c(0xFFFFFF, 0.08), c(0xFFFFFF, 0.16)])
        : down([c(0xFFFFFF, 1), c(0xFFFFFF, 0.45), c(0xFFFFFF, 0.75)]);
    final edge = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(radius),
    ).getOuterPath(rect.deflate(0.5));
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = rim.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_FrostPainter old) =>
      old.dark != dark || old.radius != radius || old.show != show;
}

/// A button of [showFrostedAlert].
class AlertAction<T> {
  const AlertAction(
    this.label,
    this.result, {
    this.primary = false,
    this.destructive = false,
  });
  final String label;

  /// What the alert returns; asked for at the moment of the tap.
  final T Function() result;

  /// Filled with the accent colour.
  final bool primary;

  /// Red text.
  final bool destructive;
}

/// An iOS alert on [Frost]: it settles into place from slightly larger, and
/// its buttons give under your finger. Returns null when closed by tapping
/// outside or going back.
Future<T?> showFrostedAlert<T>(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  required List<AlertAction<T>> actions,
  bool sideBySide = false,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: dark ? const Color(0x77000000) : const Color(0x35000000),
    transitionDuration: const Duration(milliseconds: 260),
    // The alert animates itself: a fade around it would switch the blur off.
    transitionBuilder: (_, _, _, child) => child,
    pageBuilder: (_, animation, _) => _FrostedAlert<T>(
      animation: animation,
      title: title,
      message: message,
      content: content,
      actions: actions,
      sideBySide: sideBySide,
    ),
  );
}

class _FrostedAlert<T> extends StatelessWidget {
  const _FrostedAlert({
    required this.animation,
    required this.title,
    required this.message,
    required this.content,
    required this.actions,
    required this.sideBySide,
  });
  final Animation<double> animation;
  final String title;
  final String? message;
  final Widget? content;
  final List<AlertAction<T>> actions;
  final bool sideBySide;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final text = message;

    final buttons = [for (final a in actions) _AlertButton<T>(action: a)];
    final body = Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(30, 22, 30, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  if (text != null) ...[
                    const SizedBox(height: 7),
                    Text(
                      text,
                      style: TextStyle(fontSize: 15, color: c.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (content != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: content,
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: sideBySide
                ? Row(
                    children: [
                      for (final (i, b) in buttons.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: b),
                      ],
                    ],
                  )
                : Column(
                    children: [
                      for (final (i, b) in buttons.indexed) ...[
                        if (i > 0) const SizedBox(height: 8),
                        b,
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );

    return Padding(
      // Stays above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        minimum: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: title,
              child: AnimatedBuilder(
                animation: animation,
                child: body,
                builder: (_, child) {
                  final t = Curves.easeOutCubic.transform(
                    animation.value.clamp(0.0, 1.0),
                  );
                  final leaving = animation.status == AnimationStatus.reverse;
                  // Arrives from a bit larger, leaves a bit smaller.
                  final from = still ? 1.0 : (leaving ? 0.95 : 1.12);
                  return Transform.scale(
                    scale: from + (1 - from) * t,
                    child: Frost(show: t, child: child!),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AlertButton<T> extends StatefulWidget {
  const _AlertButton({required this.action});
  final AlertAction<T> action;

  @override
  State<_AlertButton<T>> createState() => _AlertButtonState<T>();
}

class _AlertButtonState<T> extends State<_AlertButton<T>> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  void _tap() {
    // Only once: a second tap while it closes must not close what's under it.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop(widget.action.result());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = widget.action;
    final fill = a.primary
        ? c.accent.withValues(alpha: _down ? 0.75 : 1)
        : c.textPrimary.withValues(alpha: _down ? 0.18 : 0.09);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: _tap,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: Duration(milliseconds: _down ? 90 : 380),
          curve: _down ? Curves.easeOut : Curves.elasticOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: fill,
              shape: const StadiumBorder(),
            ),
            child: Text(
              a.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: a.primary ? FontWeight.w700 : FontWeight.w600,
                color: a.primary
                    ? c.background
                    : a.destructive
                    ? c.danger
                    : c.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
