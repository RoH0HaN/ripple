import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../library/song_options_sheet.dart';
import 'data/peer_link.dart';
import 'pairing_providers.dart';
import 'session_providers.dart';
import 'together_screen.dart';

/// What a session looks like right now, in a few words and a colour.
({String text, Color color}) _sessionLine(
  BuildContext context,
  TogetherSession s,
  String partner,
) {
  const amber = Color(0xFFFFC46B);
  final c = context.colors;
  final transfer = s.sync.transfer.value;
  switch (s.link.status.value) {
    case LinkStatus.waiting:
      return (
        text: s.again
            ? 'Waiting for $partner to come back…'
            : 'Waiting for $partner…',
        color: amber,
      );
    case LinkStatus.connecting:
      return (text: 'Connecting…', color: amber);
    case LinkStatus.failed:
      return (
        text: 'Couldn\'t connect · tap to retry',
        color: dangerText(context),
      );
    case LinkStatus.idle:
      return (text: 'Not connected', color: c.textSecondary);
    case LinkStatus.connected:
      if (s.link.reconnecting.value) {
        return (text: 'Reconnecting…', color: amber);
      }
      if (s.link.isHost && s.sync.holding.value) {
        // The new song waits for them, then starts on both phones at once.
        return (
          text: transfer == null
              ? 'Waiting for $partner…'
              : 'Waiting for $partner · ${(transfer * 100).round()} %',
          color: amber,
        );
      }
      if (transfer != null) {
        final pct = (transfer * 100).round();
        return (
          text: s.link.isHost
              ? 'Sending the song · $pct %'
              : 'Getting the song · $pct %',
          color: amber,
        );
      }
      return (text: 'In sync', color: c.accent);
  }
}

/// Top of Now Playing during a session: "Listening with Souparna · In sync".
/// Tap it to open the session. Shows [fallback] when there's no session.
class TogetherPill extends ConsumerWidget {
  const TogetherPill({super.key, required this.fallback});
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(togetherProvider);
    if (session == null) return fallback;
    final partner = ref.watch(pairingProvider).value?.partner;
    final first = (partner?.name ?? 'your partner').split(' ').first;
    final c = context.colors;

    return Center(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(TogetherScreen.route()),
        child: AnimatedBuilder(
          animation: Listenable.merge([
            session.link.status,
            session.link.reconnecting,
            session.sync.transfer,
            session.sync.holding,
          ]),
          builder: (context, _) {
            final line = _sessionLine(context, session, first);
            return AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 44,
              padding: const EdgeInsets.fromLTRB(5, 5, 14, 5),
              decoration: BoxDecoration(
                color: c.glass,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: line.color.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Avatar(
                    name: partner?.name ?? '?',
                    photo: partner?.photo,
                    size: 34,
                  ),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Listening with $first',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _PulseDot(color: line.color),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                line.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: c.textPrimary.withValues(alpha: 0.75),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Small coloured dot; it gently pulses to show the session is live.
class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color});
  final Color color;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Respect "Remove animations" in accessibility settings.
    if (MediaQuery.disableAnimationsOf(context)) {
      return _dot(1);
    }
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, _) => _dot(0.45 + 0.55 * _pulse.value),
    );
  }

  Widget _dot(double alpha) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(
      color: widget.color.withValues(alpha: alpha),
      shape: BoxShape.circle,
    ),
  );
}

/// The partner's photo on a corner of the mini-player's cover, while you're
/// connected. Nothing otherwise.
class PartnerBadge extends ConsumerWidget {
  const PartnerBadge({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(togetherProvider);
    if (session == null) return const SizedBox.shrink();
    final partner = ref.watch(pairingProvider).value?.partner;
    return ValueListenableBuilder<LinkStatus>(
      valueListenable: session.link.status,
      builder: (context, status, _) {
        final on = status == LinkStatus.connected;
        return AnimatedScale(
          scale: on ? 1 : 0,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: pageBackground(context), width: 1.5),
            ),
            child: Avatar(
              name: partner?.name ?? '?',
              photo: partner?.photo,
              size: size,
            ),
          ),
        );
      },
    );
  }
}

/// "Leave session" for menus, or null when you're not in one.
SheetAction? leaveSessionAction(WidgetRef ref) {
  if (ref.read(togetherProvider) == null) return null;
  return sheetAction(
    RippleIcons.close,
    'Leave listening together',
    () => ref.read(togetherProvider.notifier).leave(),
    destructive: true,
  );
}
