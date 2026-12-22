import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../theme/ripple_colors.dart';
import 'glass.dart';
import 'ripple_icons.dart';

import 'dart:async';

/// Small floating message above the mini-player and tab bar.
/// The toast that's currently on screen (only one at a time).
OverlayEntry? _currentToast;

/// A frosted-glass pill that floats up above the mini-player, then fades away.
/// Uses the Overlay: a layer above every screen, so it works from anywhere,
/// even right after a sheet or dialog closes.
void showToast(
  BuildContext context,
  String message, {
  RippleIconData icon = RippleIcons.check,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);

  // Replace any toast that's still showing.
  _currentToast?.remove();
  _currentToast = null;

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _GlassToast(
      message: message,
      icon: icon,
      onDone: () {
        if (_currentToast == entry) {
          entry.remove();
          _currentToast = null;
        }
      },
    ),
  );
  _currentToast = entry;
  overlay.insert(entry);
}

class _GlassToast extends StatefulWidget {
  const _GlassToast({
    required this.message,
    required this.icon,
    required this.onDone,
  });
  final String message;
  final RippleIconData icon;
  final VoidCallback onDone;

  @override
  State<_GlassToast> createState() => _GlassToastState();
}

class _GlassToastState extends State<_GlassToast>
    with SingleTickerProviderStateMixin {
  // SingleTickerProviderStateMixin gives the controller a "clock" (one tick per frame).
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    reverseDuration: const Duration(milliseconds: 240),
  );
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller.forward(); // glide in
    _timer = Timer(const Duration(milliseconds: 1900), () async {
      await _controller.reverse(); // fade out
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom + 158, // just above the mini-player
      child: IgnorePointer(
        // never blocks taps on what's underneath
        child: Material(
          type: MaterialType
              .transparency, // proper text style, no yellow underline
          child: FadeTransition(
            opacity: _curve,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.6),
                end: Offset.zero,
              ).animate(_curve),
              child: ScaleTransition(
                scale: Tween(begin: 0.94, end: 1.0).animate(_curve),
                child: Center(
                  child: Glass(
                    strong: true,
                    radius: 26,
                    padding: const EdgeInsets.fromLTRB(8, 8, 18, 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: c.accent,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: RippleIcon(
                            widget.icon,
                            size: 16,
                            color: c.background,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            widget.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where on screen a widget is (for menus that grow out of it).
Rect? rectOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The row that was just long-pressed, so its menu can grow out of it.
/// Only valid for a moment (the long press that opens the menu).
Rect? _pressedRect;
DateTime _pressedAt = DateTime(0);

void rememberPressed(BuildContext context) {
  _pressedRect = rectOf(context);
  _pressedAt = DateTime.now();
}

Rect? takePressedRect() {
  final fresh =
      DateTime.now().difference(_pressedAt) < const Duration(milliseconds: 400);
  final r = fresh ? _pressedRect : null;
  _pressedRect = null;
  return r;
}

/// Ask for a name (new playlist / rename). Returns null if cancelled.
/// An iOS glass alert with a glass text field.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
  String action = 'Save',
  String placeholder = 'Playlist name',
  bool capitals = false, // promo codes: type in CAPITALS
}) async {
  final controller = TextEditingController(text: initial);
  final nav = Navigator.of(context, rootNavigator: true);
  final name = await GlassDialog.show<String>(
    context: context,
    title: title,
    barrierDismissible: true,
    content: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GlassTextField(
        controller: controller,
        autofocus: true,
        placeholder: placeholder,
        textCapitalization: capitals
            ? TextCapitalization.characters
            : TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => nav.pop(controller.text.trim()),
      ),
    ),
    actions: [
      GlassDialogAction(label: 'Cancel', onPressed: () => nav.pop()),
      GlassDialogAction(
        label: action,
        isPrimary: true,
        tintColor: context.colors.accent,
        onPressed: () => nav.pop(controller.text.trim()),
      ),
    ],
  );
  // Dispose after the closing animation, not during it.
  Future.delayed(const Duration(milliseconds: 600), controller.dispose);
  return name;
}

/// Yes/no confirmation, as an iOS glass alert. Returns true only if confirmed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
  bool destructive = true,
}) async {
  var ok = false;
  await showGlassConfirmationDialog<void>(
    context: context,
    title: title,
    message: message,
    actions: [
      GlassConfirmationDialogAction(
        label: action,
        isDestructive: destructive,
        onPressed: () => ok = true,
      ),
    ],
  );
  return ok;
}
