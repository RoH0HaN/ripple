import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import 'now_playing_screen.dart';
import 'player_providers.dart';

/// Floating glass pill (design: 64 high, round cover, title, play/pause).
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentItemProvider).value;
    if (item == null) return const SizedBox.shrink(); // nothing played yet

    final c = context.colors;
    final handler = ref.read(audioHandlerProvider);
    final playing = ref.watch(
      playbackStateProvider.select((s) => s.value?.playing ?? false),
    );

    return GestureDetector(
      // opaque: the whole pill opens Now Playing, gaps included.
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(NowPlayingScreen.route()),
      child: Glass(
        strong: true,
        radius: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: SizedBox(
          height: 62, // 64 minus the 1px border, top and bottom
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
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.textPrimary.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: playing ? handler.pause : handler.play,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: RippleIcon(
                      playing ? RippleIcons.pause : RippleIcons.play,
                      size: 24,
                      color: c.textPrimary,
                    ),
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

/// Puts the mini-player at the bottom of a pushed screen (album, playlist…),
/// with the design's fade behind it.
class WithMiniPlayer extends StatelessWidget {
  const WithMiniPlayer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: EdgeFade.top(height: MediaQuery.paddingOf(context).top + 8),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: EdgeFade.bottom(height: 150),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: bottom + 16,
          child: const MiniPlayer(),
        ),
      ],
    );
  }
}
