import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import 'now_playing_screen.dart';
import 'player_providers.dart';

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentItemProvider).value;
    if (item == null) return const SizedBox.shrink(); // nothing played yet

    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final handler = ref.read(audioHandlerProvider);
    final playing = ref.watch(
      playbackStateProvider.select((s) => s.value?.playing ?? false),
    );
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final dur =
        ref.watch(durationProvider).value ?? item.duration ?? Duration.zero;
    final progress = dur.inMilliseconds == 0
        ? 0.0
        : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);

    return GestureDetector(
      onTap: () => Navigator.of(context).push(NowPlayingScreen.route()),
      child: Glass(
        strong: true,
        radius: 32,
        child: SizedBox(
          height: 64,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    ArtworkImage(
                      songId: item.extras?['songId'] as int?,
                      seed: item.title,
                      size: 44,
                      radius: 22,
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
                            style: t.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            item.artist ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodyMedium?.copyWith(
                              color: c.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      iconSize: 30,
                      color: c.textPrimary,
                      icon: RippleIcon(
                        playing ? RippleIcons.pause : RippleIcons.play,
                      ),
                      onPressed: playing ? handler.pause : handler.play,
                    ),
                  ],
                ),
              ),
              // Thin progress line at the bottom of the pill
              Positioned(
                left: 28,
                right: 28,
                bottom: 5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 2,
                    color: c.accent,
                    backgroundColor: c.divider,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Puts the mini-player at the bottom of any screen.
class WithMiniPlayer extends StatelessWidget {
  const WithMiniPlayer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: 14,
          right: 14,
          bottom: MediaQuery.paddingOf(context).bottom + 12,
          child: const MiniPlayer(),
        ),
      ],
    );
  }
}
