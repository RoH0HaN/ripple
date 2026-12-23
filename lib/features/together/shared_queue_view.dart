import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassSwipeAction, GlassSwipeActions;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/ripple_icons.dart';
import 'data/peer_link.dart' show LinkStatus;
import 'data/shared_queue.dart';
import 'jam_providers.dart';
import 'remote_listening.dart';
import 'session_providers.dart';

/// Follows the Jam / session as it connects (or ends) and shows the
/// host's queue for it.
class RemoteQueueView extends StatelessWidget {
  const RemoteQueueView({super.key, required this.jam});
  final JamSession? jam;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([jam]),
    builder: (context, _) {
      final remote = remoteListeningOf(jam);
      if (remote == null) return const SizedBox.shrink();
      // A new connection (the sync engine appears) starts fresh.
      return SharedQueueView(key: ObjectKey(remote.sync), remote: remote);
    },
  );
}

/// Listen Together, on the partner's phone: the host's queue, live.
class TogetherQueueView extends StatelessWidget {
  const TogetherQueueView({
    super.key,
    required this.session,
    required this.partnerFirst,
  });
  final TogetherSession session;
  final String partnerFirst;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session.link.status,
    builder: (context, _) => SharedQueueView(
      key: ObjectKey(session.sync),
      remote: (
        sync: session.sync,
        host: partnerFirst,
        jam: false,
        connected: session.link.status.value == LinkStatus.connected,
      ),
    ),
  );
}

/// Who you're listening along with, for [SharedQueueView]. (A Jam guest's
/// [RemoteListening] fits this too.)
typedef QueueAlong = ({
  SharedQueueSource? sync,
  String host, // their first name
  bool jam,
  bool connected,
});

/// Up Next while you listen along: the HOST's queue, live.
///
/// - Listen Together partner, with "can control" on: reorder, remove, tap
///   to play.
/// - Jam guest: see everything, remove the songs you added.
/// - Otherwise: see it.
/// Every change is a request; the host checks it, and its next copy of the
/// queue shows the result.
class SharedQueueView extends StatefulWidget {
  const SharedQueueView({super.key, required this.remote});
  final QueueAlong remote;

  @override
  State<SharedQueueView> createState() => _SharedQueueViewState();
}

class _SharedQueueViewState extends State<SharedQueueView> {
  // After a drag or a swipe we show the change right away, until the
  // host's next copy of the queue arrives.
  List<SharedQueueEntry>? _optimistic;
  final _removed = <String>{}; // asked to remove, until the next copy
  SharedQueue? _seen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final sync = widget.remote.sync;
    final host = widget.remote.host;

    if (sync == null) {
      return _note(context, RippleIcons.jam, 'Connecting to $host…', null);
    }

    return ListenableBuilder(
      listenable: Listenable.merge([sync.remoteQueue, sync.partnerCanControl]),
      builder: (context, _) {
        final queue = sync.remoteQueue.value;
        if (queue != _seen) {
          _seen = queue;
          _optimistic = null; // the host's copy is the truth
          _removed.clear();
        }
        if (queue == null) {
          return _note(
            context,
            RippleIcons.upNext,
            '$host\'s queue will show here',
            widget.remote.connected
                ? 'If it doesn\'t, $host needs the newest Ripple.'
                : 'Connecting…',
          );
        }
        final items = _optimistic ?? queue.items;
        final canEdit = sync.canEditQueue;
        final canReorder = canEdit && !queue.shuffle;

        final hint = canEdit
            ? (queue.shuffle
                  ? 'Tap to play · swipe to remove · shuffle is on, so the order is fixed'
                  : 'Tap to play · drag to reorder · swipe to remove')
            : widget.remote.jam
            ? 'Swipe a song you added to remove it'
            : 'Only $host can change the queue';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  widget.remote.jam
                      ? 'Up next in the Jam'
                      : 'Up next for you both',
                  style: t.titleMedium,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _summary(items),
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
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                hint,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        'Nothing after this song',
                        style: t.bodyLarge?.copyWith(color: c.textSecondary),
                      ),
                    )
                  : ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: items.length,
                      onReorderStart: (_) => HapticFeedback.mediumImpact(),
                      onReorderItem: (oldIndex, newIndex) {
                        if (!canReorder || oldIndex == newIndex) {
                          return;
                        }
                        final moved = items[oldIndex];
                        final to = items[newIndex].index;
                        final list = [...items];
                        list.insert(newIndex, list.removeAt(oldIndex));
                        setState(() => _optimistic = list);
                        sync.sendQueueCommand('move', moved, to: to);
                      },
                      itemBuilder: (context, i) {
                        final e = items[i];
                        return _SharedRow(
                          key: ValueKey('${e.index}-${e.key}'),
                          entry: e,
                          art: sync.remoteArt[e.key],
                          listIndex: i,
                          canDrag: canReorder,
                          mine:
                              e.addedByUid != null &&
                              e.addedByUid == sync.myUid,
                          onTap: canEdit
                              ? () {
                                  HapticFeedback.lightImpact();
                                  sync.sendQueueCommand('jump', e);
                                }
                              : null,
                          onRemove: sync.canRemove(e)
                              ? () {
                                  // One swipe can report twice: ask once.
                                  final id = '${e.index}-${e.key}';
                                  if (_removed.contains(id)) return;
                                  _removed.add(id);
                                  setState(
                                    () => _optimistic = [...items]..removeAt(i),
                                  );
                                  sync.sendQueueCommand('remove', e);
                                }
                              : null,
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _note(BuildContext context, IconData icon, String title, String? sub) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: c.textSecondary),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: t.titleMedium),
            if (sub != null) ...[
              const SizedBox(height: 6),
              Text(
                sub,
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// "5 songs · 19 min"
  String _summary(List<SharedQueueEntry> list) {
    final n = list.length;
    final songs = n == 1 ? '1 song' : '$n songs';
    final ms = list.fold<int>(0, (sum, e) => sum + e.durationMs);
    if (ms == 0) return songs;
    final mins = ms ~/ 60000;
    final length = mins >= 60
        ? '${mins ~/ 60} hr ${mins % 60} min'
        : '$mins min';
    return '$songs · $length';
  }
}

/// One song of the shared queue: cover, title, artist, who added it.
class _SharedRow extends StatelessWidget {
  const _SharedRow({
    super.key,
    required this.entry,
    required this.art,
    required this.listIndex,
    required this.canDrag,
    required this.mine,
    required this.onTap,
    required this.onRemove,
  });

  final SharedQueueEntry entry;
  final Uint8List? art;
  final int listIndex;
  final bool canDrag;
  final bool mine;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final by = entry.addedBy;
    final cover = art == null
        ? DefaultCover(seed: entry.title, size: 42, radius: 11)
        : ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Image.memory(
              art!,
              width: 42,
              height: 42,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          );

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: SizedBox(
            height: 58,
            child: Row(
              children: [
                cover,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: entry.artist),
                            if (by != null || mine)
                              TextSpan(
                                text: mine
                                    ? ' · Added by you'
                                    : ' · Added by ${by!.split(' ').first}',
                                style: TextStyle(
                                  color: c.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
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
                if (canDrag)
                  ReorderableDragStartListener(
                    index: listIndex,
                    child: SizedBox(
                      width: 40,
                      height: 44,
                      child: Center(
                        child: RippleIcon(
                          RippleIcons.dragHandle,
                          color: c.textPrimary.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    final remove = onRemove;
    if (remove == null) return row;
    // Swipe left for a glass "Remove" button, or all the way to remove.
    return GlassSwipeActions(
      trailingActions: [
        GlassSwipeAction(
          icon: const Icon(RippleIcons.delete),
          label: const Text('Remove'),
          isDestructive: true,
          onTap: () =>
              Future.delayed(const Duration(milliseconds: 350), remove),
        ),
      ],
      onDismissed: remove,
      child: row,
    );
  }
}
