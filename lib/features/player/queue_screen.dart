import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:ripple/core/widgets/ripple_icons.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/slide_up_route.dart';
import 'player_providers.dart';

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

    return Scaffold(
      body: GlowBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Glass(
                        radius: 22,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: RippleIcon(
                            RippleIcons.chevronDown,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Text('Up Next', style: t.titleMedium),
                      ),
                    ),
                    const SizedBox(width: 44),
                  ],
                ),
                const SizedBox(height: 16),
                if (current != null)
                  Glass(
                    radius: 22,
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        ArtworkImage(
                          songId: current.extras?['songId'] as int?,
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
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Text('Playing next', style: t.titleMedium),
                    const Spacer(),
                    Text(
                      '${upNext.length} songs',
                      style: t.bodyMedium?.copyWith(color: c.textSecondary),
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
                          onReorderStart: (_) => HapticFeedback.mediumImpact(),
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
                                  return Transform.rotate(
                                    angle: -0.015 * lift, // about 1 degree
                                    child: Transform.scale(
                                      scale: 1 + 0.03 * lift,
                                      child: Material(
                                        color: Colors.transparent,
                                        child: Glass(
                                          strong: true,
                                          radius: 18,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          child: child!,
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
                              onRemove: () => handler.removeFromQueue(e.index),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            ArtworkImage(
              songId: item.extras?['songId'] as int?,
              seed: item.title,
              size: 44,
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
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    item.artist ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove',
              icon: RippleIcon(RippleIcons.remove, color: c.textSecondary),
              onPressed: onRemove,
            ),
            ReorderableDragStartListener(
              index: listIndex,
              enabled: canDrag,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: RippleIcon(
                  RippleIcons.dragHandle,
                  color: canDrag ? c.textSecondary : c.divider,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
