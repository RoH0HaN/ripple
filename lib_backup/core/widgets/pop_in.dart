import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Brings a card in the first time it appears: it rises into place and
/// settles with a small overshoot. [index] staggers cards in a list
/// (0, 1, 2…) so they arrive one after another.
///
/// Only moves and scales (no fade and no blur): those are free for the
/// GPU, so the screen stays smooth while cards arrive.
class PopIn extends StatefulWidget {
  const PopIn({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends State<PopIn> {
  bool _shown = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration(milliseconds: 40 + widget.index * 70), () {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Respect "Remove animations" in the phone's accessibility settings.
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _shown ? 1 : 0),
      duration: const Duration(milliseconds: 480),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, 18 * (1 - t)),
        child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
      ),
      child: widget.child,
    );
  }
}
