import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import 'jam_providers.dart';
import 'jam_screen.dart';
import '../library/song_options_sheet.dart';

String _jamLine(JamSession jam) {
  final n = jam.people.length;
  final people = n == 1 ? 'Just you so far' : '$n people';
  if (jam.isHost) {
    final start = jam.start;
    if (start != null && start.holding) {
      // The new song waits for everyone, then starts on all phones at once.
      final low = start.slowest;
      return low == null || low <= 0
          ? 'Waiting for everyone…'
          : 'Waiting for everyone · ${(low * 100).round()} %';
    }
    return 'Your Jam · ${jam.code} · $people';
  }
  return switch (jam.status) {
    JamStatus.connected when jam.reconnecting => 'Reconnecting…',
    _ when jam.rejoining => 'Reconnecting…',
    JamStatus.connected => '${jam.hostName.split(' ').first}\'s Jam · $people',
    JamStatus.failed => 'Couldn\'t connect · tap to see',
    JamStatus.ended => 'The Jam has ended',
    JamStatus.full => 'That Jam is full',
    _ => 'Joining ${jam.hostName.split(' ').first}\'s Jam…',
  };
}

/// On the Together tab: opens Jam, and shows the one you're in.
class JamCard extends ConsumerWidget {
  const JamCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final jam = ref.watch(jamProvider);
    Widget card(String title, String sub, {bool live = false}) =>
        GestureDetector(
          onTap: () => Navigator.of(context).push(JamScreen.route()),
          child: Glass(
            radius: 24,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: live
                        ? c.accent
                        : c.textPrimary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    RippleIcons.jam,
                    size: 24,
                    color: live ? const Color(0xFF120E1F) : c.textPrimary,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: live ? c.accent : c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(RippleIcons.chevronRight, color: c.textSecondary),
              ],
            ),
          ),
        );

    if (jam == null) {
      return card('Jam with friends', 'Up to 5 phones, in sync · Free');
    }
    return ListenableBuilder(
      listenable: jam,
      builder: (context, _) => card('Jam', _jamLine(jam), live: true),
    );
  }
}

/// On Now Playing while in a Jam: "Riya's Jam · 4 people". Tap → Jam.
class JamPill extends ConsumerWidget {
  const JamPill({super.key, required this.fallback});
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jam = ref.watch(jamProvider);
    if (jam == null) return fallback;
    final c = context.colors;
    return Center(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(JamScreen.route()),
        child: ListenableBuilder(
          listenable: jam,
          builder: (context, _) {
            final ok = jam.isHost || jam.status == JamStatus.connected;
            final color = ok ? c.accent : const Color(0xFFFFB020);
            return Container(
              height: 44,
              padding: const EdgeInsets.fromLTRB(6, 5, 14, 5),
              decoration: BoxDecoration(
                color: c.glass,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: color.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      RippleIcons.jam,
                      size: 17,
                      color: Color(0xFF120E1F),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      _jamLine(jam),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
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

/// "Leave Jam" (guest) or "End Jam" (host) for a ••• menu; null outside a Jam.
SheetAction? jamMenuAction(BuildContext context, WidgetRef ref) {
  final jam = ref.read(jamProvider);
  if (jam == null) return null;
  return sheetAction(
    RippleIcons.jam,
    jam.isHost ? 'End Jam for everyone' : 'Leave Jam',
    () => ref.read(jamProvider.notifier).leave(),
    destructive: true,
  );
}
