import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/services.dart' show HapticFeedback;

/// Opens a screen by sliding it up from the bottom (closing slides it down),
/// with the iOS sheet curve. Used for Now Playing, Up Next, Lyrics…
///
/// With [dragToDismiss] the whole screen follows your finger down and
/// closes when you let go far or fast enough (like iOS Now Playing);
/// otherwise it springs back.
Route<T> slideUpRoute<T>(Widget page, {bool dragToDismiss = false}) =>
    PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 420),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) =>
          dragToDismiss ? _DragToDismiss(child: page) : page,
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutQuint, // fast start, long soft landing
            reverseCurve: Curves.easeInCubic,
          ),
        ),
        child: child,
      ),
    );

class _DragToDismiss extends StatefulWidget {
  const _DragToDismiss({required this.child});
  final Widget child;

  @override
  State<_DragToDismiss> createState() => _DragToDismissState();
}

class _DragToDismissState extends State<_DragToDismiss>
    with SingleTickerProviderStateMixin {
  late final _offset = AnimationController.unbounded(vsync: this);
  bool _closing = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  /// While you drag, let the screen behind show through (otherwise it's
  /// black). Flutter already does this during the open/close animation;
  /// the rest of the time the page stays opaque, so the screen behind
  /// isn't redrawn while the player is open.
  void _seeThrough(bool on) {
    final route = ModalRoute.of(context);
    if (route != null && route.overlayEntries.isNotEmpty) {
      route.overlayEntries.first.opaque = !on && route.opaque;
    }
  }

  void _start(DragStartDetails d) {
    if (_closing) return;
    _seeThrough(true);
  }

  void _update(DragUpdateDetails d) {
    if (_closing) return;
    _offset.stop();
    // Follows your finger, downwards only.
    final next = (_offset.value + d.delta.dy).clamp(0.0, double.infinity);
    _offset.value = next;
  }

  void _end(DragEndDetails d) {
    if (_closing) return;
    final height = MediaQuery.sizeOf(context).height;
    final v = d.velocity.pixelsPerSecond.dy;
    if (_offset.value > height * 0.22 || v > 900) {
      _closing = true;
      HapticFeedback.lightImpact();
      Navigator.of(context).maybePop(); // slides on down from here
      return;
    }
    // Not far enough: spring back up.
    _offset
        .animateWith(
          SpringSimulation(
            const SpringDescription(mass: 1, stiffness: 420, damping: 34),
            _offset.value,
            0,
            v,
          ),
        )
        .whenComplete(() {
          if (mounted && !_closing) _seeThrough(false);
        });
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onVerticalDragStart: _start,
      onVerticalDragUpdate: _update,
      onVerticalDragEnd: _end,
      child: AnimatedBuilder(
        animation: _offset,
        builder: (context, child) {
          final dy = _offset.value;
          // Not being dragged: draw the page as is. (A clip around the whole
          // page, even with 0 radius, made the GPU draw it twice per frame.)
          if (dy <= 0.5) return child!;
          // Shrinks a touch and rounds its corners as it's pulled, like iOS.
          final t = (dy / 400).clamp(0.0, 1.0);
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: 1 - 0.04 * t,
              alignment: Alignment.topCenter,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(38 * t),
                child: child,
              ),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}
