import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassMaterialize;

/// Brings a card in the first time it appears, the iOS 26 way: the glass
/// "materializes" (fades up out of a blur while settling from slightly
/// oversized) as it rises into place. [index] staggers cards in a list
/// (0, 1, 2…) so they arrive one after another.
///
/// GlassMaterialize is made for glass: a plain fade would make the glass
/// blur pop in all at once.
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
      tween: Tween(end: _shown ? 0 : 16),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutBack,
      builder: (context, dy, child) =>
          Transform.translate(offset: Offset(0, dy), child: child),
      child: GlassMaterialize(
        visible: _shown,
        scaleFrom: 1.06,
        child: widget.child,
      ),
    );
  }
}
