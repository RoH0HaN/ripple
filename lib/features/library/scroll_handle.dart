import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/frost.dart';

/// Where a list is: [at] goes from 0 (the top) to 1 (the end). [show] =
/// far enough from the top for a handle to be useful.
typedef ScrollSpot = ({double at, bool show});

/// Where the list of [scroll] is, or null when that isn't known now.
ScrollSpot? spotOf(ScrollController scroll) {
  if (scroll.positions.length != 1) return null;
  final p = scroll.position;
  if (!p.hasContentDimensions || !p.hasPixels) return null;
  final end = p.maxScrollExtent;
  return (
    at: end <= 0 ? 0.0 : (p.pixels / end).clamp(0.0, 1.0),
    show: p.pixels > 160 && end > p.viewportDimension,
  );
}

/// What the bubble says. [tick] = you feel it change under your finger (not
/// for numbers: they change all the time).
typedef HandleLabel = ({String text, bool tick});

/// A handle at the right edge of a long list that has no A–Z bar. It moves
/// along as the list scrolls; drag it to get anywhere quickly. While you
/// hold it, a frosted bubble tells where you are.
///
/// Only the handle takes touches, so the rows beside it still work.
class ScrollHandle extends StatefulWidget {
  const ScrollHandle({
    super.key,
    required this.spot,
    required this.onDrag,
    required this.label,
  });

  static const width = 28.0;

  /// Shorter lists don't need one.
  static const fromSongs = 20;

  final ValueListenable<ScrollSpot> spot;

  /// Go to this place in the list, 0 to 1.
  final ValueChanged<double> onDrag;

  /// What the bubble says about the place the list is at now.
  final HandleLabel Function() label;

  @override
  State<ScrollHandle> createState() => _ScrollHandleState();
}

class _ScrollHandleState extends State<ScrollHandle>
    with SingleTickerProviderStateMixin {
  static const _grip = 64.0; // what you can touch
  static const _line = 46.0; // what you see
  static const _bubble = 46.0;

  bool _held = false;
  HandleLabel _label = (text: '', tick: false);

  // Where the finger and the list were when the drag began.
  double _fromY = 0;
  double _fromAt = 0;

  late final _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    reverseDuration: const Duration(milliseconds: 220),
  );

  @override
  void dispose() {
    _lift.dispose();
    super.dispose();
  }

  void _start(double y) {
    _fromY = y;
    _fromAt = widget.spot.value.at;
  }

  void _hold(double y) {
    _start(y);
    widget.onDrag(_fromAt); // the list may still be gliding: stop it here
    HapticFeedback.selectionClick();
    setState(() {
      _held = true;
      _label = widget.label();
    });
    _lift.forward();
  }

  void _drag(double y, double room) {
    if (!_held || room <= 0) return;
    widget.onDrag((_fromAt + (y - _fromY) / room).clamp(0.0, 1.0));
    final label = widget.label();
    if (label == _label) return;
    if (label.tick) HapticFeedback.selectionClick();
    setState(() => _label = label);
  }

  void _release() {
    if (!_held) return;
    setState(() => _held = false);
    _lift.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        // No room (the keyboard is up on a small phone): leave it out.
        if (box.maxHeight < 140) return const SizedBox.shrink();
        final room = box.maxHeight - _grip; // how far the handle can go

        final handle = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragDown: (d) => _hold(d.globalPosition.dy),
          onVerticalDragStart: (d) => _start(d.globalPosition.dy),
          onVerticalDragUpdate: (d) => _drag(d.globalPosition.dy, room),
          onVerticalDragEnd: (_) => _release(),
          onVerticalDragCancel: _release,
          child: Align(
            alignment: Alignment.centerRight,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.only(right: 7),
              width: _held ? 9 : 5,
              height: _line,
              decoration: BoxDecoration(
                color: _held ? c.accent : c.textPrimary.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        );

        return ExcludeSemantics(
          child: Stack(
            clipBehavior: Clip.none, // the bubble goes outside
            children: [
              ValueListenableBuilder(
                valueListenable: widget.spot,
                builder: (context, spot, child) {
                  final show = spot.show || _held;
                  return Positioned(
                    top: spot.at * room,
                    right: 0,
                    width: ScrollHandle.width,
                    height: _grip,
                    child: IgnorePointer(
                      ignoring: !show,
                      child: AnimatedOpacity(
                        opacity: show ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: child,
                      ),
                    ),
                  );
                },
                child: handle,
              ),
              AnimatedBuilder(
                animation: Listenable.merge([_lift, widget.spot]),
                builder: (context, text) {
                  final lift = Curves.easeOutCubic.transform(_lift.value);
                  if (lift < 0.02 || _label.text.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Positioned(
                    right: ScrollHandle.width + 14,
                    top: widget.spot.value.at * room + (_grip - _bubble) / 2,
                    height: _bubble,
                    child: IgnorePointer(
                      child: Transform.scale(
                        scale: 0.7 + 0.3 * lift,
                        alignment: Alignment.centerRight,
                        child: Frost(
                          radius: _bubble / 2,
                          show: lift,
                          child: text!,
                        ),
                      ),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Center(
                    widthFactor: 1, // as wide as the words
                    child: Text(
                      _label.text,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: c.accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
