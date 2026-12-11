import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../player/mini_player.dart';
import '../player/player_providers.dart';
import 'data/song.dart';
import 'library_screen.dart';

/// Album / artist / folder page: big cover, Play + Shuffle, track list.
class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.songs,
    this.round = false,
  });

  final String title;
  final String subtitle;
  final List<Song> songs;
  final bool round; // round cover for artists

  static Route<void> route({
    required String title,
    required String subtitle,
    required List<Song> songs,
    bool round = false,
  }) => MaterialPageRoute(
    builder: (_) => CollectionScreen(
      title: title,
      subtitle: subtitle,
      songs: songs,
      round: round,
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final handler = ref.read(audioHandlerProvider);
    final cover = math.min(MediaQuery.sizeOf(context).width * 0.56, 230.0);

    return Scaffold(
      body: GlowBackground(
        child: WithMiniPlayer(
          child: SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: GestureDetector(
                            onTap: () => Navigator.of(context).pop(),
                            child: Glass(
                              radius: 22,
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: Icon(
                                  Icons.arrow_back_ios_new_rounded,
                                  size: 18,
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        DefaultCover(
                          seed: title,
                          size: cover,
                          radius: round ? cover / 2 : 28,
                        ),
                        const SizedBox(height: 18),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: t.bodyMedium?.copyWith(color: c.textSecondary),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: _Pill(
                                icon: Icons.play_arrow_rounded,
                                label: 'Play',
                                solid: true,
                                onTap: () => handler.playSongs(songs, 0),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _Pill(
                                icon: Icons.shuffle_rounded,
                                label: 'Shuffle',
                                onTap: () => handler.playShuffled(songs),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                  sliver: SliverList.builder(
                    itemCount: songs.length,
                    itemBuilder: (context, i) => SongTile(
                      song: songs[i],
                      onTap: () => handler.playSongs(songs, i),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.solid = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.titleMedium;
    final content = SizedBox(
      height: 50,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22, color: solid ? c.onSolid : c.textPrimary),
          const SizedBox(width: 6),
          Text(
            label,
            style: style?.copyWith(color: solid ? c.onSolid : c.textPrimary),
          ),
        ],
      ),
    );

    return GestureDetector(
      onTap: onTap,
      child: solid
          ? DecoratedBox(
              decoration: ShapeDecoration(
                color: c.solid,
                shape: const StadiumBorder(),
              ),
              child: content,
            )
          : Glass(radius: 25, child: content),
    );
  }
}
