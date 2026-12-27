import 'package:material_ui/material_ui.dart';

/// Shown by a screen whose song is gone (a session ended, with no music of
/// your own to go back to): closes that screen instead of leaving it empty.
class CloseWhenGone extends StatefulWidget {
  const CloseWhenGone({super.key, required this.gone});

  /// Asked again just before closing: still nothing to show?
  final bool Function() gone;

  @override
  State<CloseWhenGone> createState() => _CloseWhenGoneState();
}

class _CloseWhenGoneState extends State<CloseWhenGone> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.gone()) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive || route.isFirst) return;
      final navigator = Navigator.of(context);
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route); // something is open on top of it
      }
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}
