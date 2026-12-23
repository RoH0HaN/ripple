import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassSwipeAction, GlassSwipeActions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:ripple/core/widgets/ripple_icons.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/slide_up_route.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/database/database_provider.dart';
import '../library/song_options_sheet.dart';
import 'glow_providers.dart';
import 'sleep_timer.dart';
import 'player_providers.dart';
import '../together/jam_providers.dart';
import '../together/pairing_providers.dart';
import '../together/session_providers.dart';
import '../together/remote_listening.dart';
import '../together/shared_queue_view.dart';

typedef _Entry = ({int index, MediaItem item});

class QueueScreen extends ConsumerStatefulWidget {
  const QueueScreen({super.key});

  static Route<void> route() => slideUpRoute(const QueueScreen());

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends ConsumerState<QueueScreen> {
  // After a drag we show the new order immediately, until the player confirms it.
  List<_Entry>? _optimistic;
  // Rows already being removed (a swipe can report twice: the button,
  // then the end of the swipe-away animation).
  final _removing = <String>{};

  void _showQueueMenu(BuildContext context) {
    final handler = ref.read(audioHandlerProvider);
    final ids = handler.playOrderSongIds();
    final hasUpNext = handler.upNext().isNotEmpty;
    showActionSheet(
      context,
      title: 'Up Next',
      actions: [
        if (ids.isNotEmpty)
          sheetAction(RippleIcons.playlistAdd, 'Save as playlist', () async {
            final name = await askName(
              context,
              title: 'Save as playlist',
              action: 'Save',
            );
            if (name == null || name.isEmpty) return;
            final db = ref.read(databaseProvider);
            final id = await db.createPlaylist(name);
            for (final songId in ids) {
              await db.addToPlaylist(id, songId);
            }
            if (context.mounted) {
              showToast(
                context,
                'Saved ${ids.length} songs to $name',
                icon: RippleIcons.check,
              );
            }
          }),
        sleepTimerAction(context, ref),
        if (hasUpNext)
          sheetAction(RippleIcons.delete, 'Clear Up Next', () async {
            HapticFeedback.mediumImpact();
            await handler.clearUpNext();
            if (context.mounted) showToast(context, 'Cleared Up Next');
          }, destructive: true),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final handler = ref.read(audioHandlerProvider);

    // Keep showing the dropped order until the player's list matches it.
    ref.listen(upNextProvider, (_, next) {
      final now = next.value;
      if (_optimistic != null && now != null && _sameOrder(now, _optimistic!)) {
        setState(() => _optimistic = null);
      }
    });
    final upNext =
        _optimistic ?? ref.watch(upNextProvider).value ?? const <_Entry>[];
    final current = ref.watch(currentItemProvider).value;
    final shuffle = ref.watch(
      playbackStateProvider.select(
        (s) => s.value?.shuffleMode == AudioServiceShuffleMode.all,
      ),
    );
    // Listening along (Jam guest, Listen Together partner): show the
    // host's queue instead. (The lock flag also changes with Jam status.)
    ref.watch(jamControlsLockedProvider);
    final jamNow = ref.watch(jamProvider);
    final jamAlong = remoteListeningOf(jamNow);
    // Listen Together, as the partner: the host's queue, read only.
    final together = ref.watch(togetherProvider);
    final partnerSession =
        jamAlong == null && together != null && !together.link.isHost
        ? together
        : null;
    final partnerFirst =
        (ref.watch(pairingProvider).value?.partner.name ?? 'Your partner')
            .split(' ')
            .first;
    final remote = jamAlong != null || partnerSession != null;

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GlassTapButton(
                      onTap: () => Navigator.of(context).pop(),
                      width: 44,
                      height: 44,
                      child: Center(
                        child: RippleIcon(
                          RippleIcons.chevronDown,
                          size: 22,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    const Expanded(
                      child: Center(
                        child: Text(
                          'Up Next',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    // ••• : Save as playlist, Clear Up Next.
                    if (remote)
                      const SizedBox(width: 44)
                    else
                      GlassTapButton(
                        onTap: () => _showQueueMenu(context),
                        width: 44,
                        height: 44,
                        child: Center(
                          child: RippleIcon(
                            RippleIcons.more,
                            size: 22,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                if (current != null)
                  Glass(
                    radius: 22,
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        ArtworkImage(
                          songId: current.extras?['songId'] as int?,
                          fileUri: current.artUri, // a song sent by the host
                          seed: current.title,
                          size: 52,
                          radius: 14,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'NOW PLAYING',
                                style: t.labelSmall?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                current.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                current.artist ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.bodyMedium?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Little equaliser bars (design)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (final h in const [10.0, 18.0, 7.0, 14.0])
                                Container(
                                  width: 3,
                                  height: h,
                                  margin: const EdgeInsets.only(left: 3),
                                  decoration: BoxDecoration(
                                    color: c.accent,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 20),
                // Listening along: the host's queue, live, instead of yours.
                if (jamAlong != null)
                  Expanded(child: RemoteQueueView(jam: jamNow))
                else if (partnerSession != null)
                  Expanded(
                    child: TogetherQueueView(
                      session: partnerSession,
                      partnerFirst: partnerFirst,
                    ),
                  )
                else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('Playing next', style: t.titleMedium),
                      const SizedBox(width: 12),
                      // Flexible + ellipsis: on a narrower phone, or with
                      // bigger text, this shrinks instead of overflowing.
                      Expanded(
                        child: Text(
                          _summary(upNext),
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: c.textPrimary.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (shuffle)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Shuffle is on. Turn it off to reorder.',
                        style: t.bodyMedium?.copyWith(color: c.textSecondary),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: upNext.isEmpty
                        ? Center(
                            child: Text(
                              'Nothing after this song',
                              style: t.bodyLarge?.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          )
                        : ReorderableListView.builder(
                            buildDefaultDragHandles: false,
                            padding: const EdgeInsets.only(bottom: 24),
                            itemCount: upNext.length,
                            // Small vibration when you pick a row up.
                            onReorderStart: (_) =>
                                HapticFeedback.mediumImpact(),
                            // The row you're holding: frosted glass, lifted and tilted.
                            proxyDecorator: (child, _, animation) =>
                                AnimatedBuilder(
                                  animation: animation,
                                  child: child,
                                  builder: (context, child) {
                                    // 0 → 1 as the row lifts, eased for a smooth feel.
                                    final lift = Curves.easeOutCubic.transform(
                                      animation.value,
                                    );
                                    // The lifted row: the same iOS frosted glass as the
                                    // player, tilted about 1° and raised with a soft shadow.
                                    // Pulled in 6 px at the sides so the bigger, tilted
                                    // card stays inside the list.
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: Transform.rotate(
                                        angle: -0.012 * lift,
                                        child: Transform.scale(
                                          scale: 1 + 0.02 * lift,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(
                                                        alpha: 0.28 * lift,
                                                      ),
                                                  blurRadius: 24,
                                                  offset: Offset(0, 10 * lift),
                                                ),
                                              ],
                                            ),
                                            child: Material(
                                              color: Colors.transparent,
                                              child: Glass(
                                                liquid: true,
                                                radius: 18,
                                                // The glass may draw a little outside its
                                                // box, so the tilted corners aren't cut.
                                                clipExpansion:
                                                    const EdgeInsets.all(12),
                                                child: child!,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                            // onReorderItem gives the final position directly
                            // (newer Flutter does the "-1 when moving down" for us).
                            onReorderItem: (oldIndex, newIndex) {
                              if (shuffle || oldIndex == newIndex) return;
                              final from = upNext[oldIndex].index;
                              final to = upNext[newIndex].index;
                              setState(() {
                                final list = [...upNext];
                                list.insert(newIndex, list.removeAt(oldIndex));
                                _optimistic = list;
                              });
                              // Safety net: if the player never confirms, stop waiting after 2 s.
                              Future.delayed(const Duration(seconds: 2), () {
                                if (mounted && _optimistic != null) {
                                  setState(() => _optimistic = null);
                                }
                              });
                              handler.moveInQueue(from, to);
                            },
                            itemBuilder: (context, i) {
                              final e = upNext[i];
                              return _QueueRow(
                                key: ValueKey('${e.index}-${e.item.id}'),
                                item: e.item,
                                listIndex: i,
                                canDrag: !shuffle,
                                onTap: () {
                                  handler.skipToQueueItem(e.index);
                                  handler.play();
                                },
                                onRemove: () {
                                  if (!_removing.add(
                                    '${e.index}-${e.item.id}',
                                  )) {
                                    return;
                                  }
                                  // Take it off screen right away (a swiped-away
                                  // row must leave the list in the same frame).
                                  setState(() {
                                    _optimistic = [...upNext]..removeAt(i);
                                  });
                                  Future.delayed(
                                    const Duration(seconds: 2),
                                    () {
                                      if (mounted && _optimistic != null) {
                                        setState(() => _optimistic = null);
                                      }
                                    },
                                  );
                                  handler.removeFromQueue(e.index);
                                  Future.delayed(
                                    const Duration(seconds: 2),
                                    _removing.clear,
                                  );
                                },
                              );
                            },
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// "5 songs · 19 min"
  String _summary(List<_Entry> list) {
    final n = list.length;
    final songs = n == 1 ? '1 song' : '$n songs';
    var total = Duration.zero;
    for (final e in list) {
      // Some files (voice notes) report nonsense lengths: leave them out.
      final d = e.item.duration ?? Duration.zero;
      if (d > Duration.zero && d < const Duration(hours: 12)) total += d;
    }
    if (total == Duration.zero) return songs;
    final mins = total.inMinutes;
    final length = mins >= 60
        ? '${mins ~/ 60} hr ${mins % 60} min'
        : '$mins min';
    return '$songs · $length';
  }

  /// Same songs in the same order?
  bool _sameOrder(List<_Entry> a, List<_Entry> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].item.id != b[i].item.id) return false;
    }
    return true;
  }
}

/// Design: 58 high, 42 px cover, title + artist, drag handle on the right.
/// Swipe a row left to remove it from Up Next.
class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.item,
    required this.listIndex,
    required this.canDrag,
    required this.onTap,
    required this.onRemove,
  });

  final MediaItem item;
  final int listIndex;
  final bool canDrag;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // iOS swipe actions: swipe left to reveal a glass "Remove" button;
    // swipe all the way and the row slides off and folds away.
    return GlassSwipeActions(
      trailingActions: [
        GlassSwipeAction(
          icon: const Icon(RippleIcons.delete),
          label: const Text('Remove'),
          isDestructive: true,
          // Tapped button: let the row close first, then remove it.
          onTap: () =>
              Future.delayed(const Duration(milliseconds: 350), onRemove),
        ),
      ],
      onDismissed: onRemove, // full swipe: after the fold-away animation
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3), // 6 px between rows
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: SizedBox(
              height: 58,
              child: Row(
                children: [
                  ArtworkImage(
                    songId: item.extras?['songId'] as int?,
                    seed: item.title,
                    size: 42,
                    radius: 11,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.artist ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: c.textPrimary.withValues(alpha: 0.68),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: listIndex,
                    enabled: canDrag,
                    child: SizedBox(
                      width: 40,
                      height: 44,
                      child: Center(
                        child: RippleIcon(
                          RippleIcons.dragHandle,
                          color: canDrag
                              ? c.textPrimary.withValues(alpha: 0.7)
                              : c.divider,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
