import 'package:material_ui/material_ui.dart';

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

/// Ask for a name (new playlist / rename). Returns null if cancelled.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
  String action = 'Save',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(title: title, initial: initial, action: action),
  );
}

/// Yes/no confirmation. Returns true only if confirmed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
}) async {
  final c = context.colors;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      backgroundColor: c.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: Text('Cancel', style: TextStyle(color: c.textSecondary)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(
            action,
            style: TextStyle(color: c.danger, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// A StatefulWidget, so the text controller is disposed at the right time
/// (after the dialog's closing animation, not before).
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.action,
  });
  final String title;
  final String initial;
  final String action;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AlertDialog(
      backgroundColor: c.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        cursorColor: c.accent,
        decoration: InputDecoration(
          hintText: 'Playlist name',
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: c.accent),
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: TextStyle(color: c.textSecondary)),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(
            widget.action,
            style: TextStyle(color: c.accent, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
