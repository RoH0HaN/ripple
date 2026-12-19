import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../player/mini_player.dart';
import '../player/player_providers.dart';
import 'data/song.dart';
import 'library_screen.dart';
import 'song_options_sheet.dart';

/// Album / artist / folder page: big cover, Play + Shuffle, track list.
class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.songs,
    this.round = false,
    this.topAction,
    this.extraActions,
    this.coverSongId,
    this.numbered = false,
  });

  final int? coverSongId;
  final String title;
  final String subtitle;
  final List<Song> songs;
  final bool round;

  /// Albums: numbered rows without covers (design).
  final bool numbered;

  /// Optional button top-right (playlists use it for ⋯).
  final Widget? topAction;

  /// Extra long-press actions for the song at an index (e.g. "Remove from playlist").
  final List<SheetAction> Function(int index)? extraActions;

  static Route<void> route({
    required String title,
    required String subtitle,
    required List<Song> songs,
    int? coverSongId,
    bool round = false,
    bool numbered = false,
  }) => MaterialPageRoute(
    builder: (_) => CollectionScreen(
      coverSongId: coverSongId,
      title: title,
      subtitle: subtitle,
      songs: songs,
      round: round,
      numbered: numbered,
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final handler = ref.read(audioHandlerProvider);
    final cover = math.min(MediaQuery.sizeOf(context).width * 0.56, 220.0);
    final top = MediaQuery.paddingOf(context).top;

    return Scaffold(
      body: GlowBackground(
        child: WithMiniPlayer(
          // No SafeArea: the page scrolls under the status bar and fades there.
          child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(20, top + 8, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            GestureDetector(
                              onTap: () => Navigator.of(context).pop(),
                              child: Glass(
                                liquid: true,
                                radius: 22,
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: RippleIcon(
                                      RippleIcons.back,
                                      size: 20,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const Spacer(),
                            ?topAction,
                          ],
                        ),
                        const SizedBox(height: 14),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(round ? cover / 2 : 28),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x80000000),
                                blurRadius: 50,
                                offset: Offset(0, 26),
                              ),
                            ],
                          ),
                          child: ArtworkImage(
                          songId: coverSongId,
                          seed: title,
                          size: cover,
                          radius: round ? cover / 2 : 28,
                          ),
                        ),
                        const SizedBox(height: 20),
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
                          style: TextStyle(
                            fontSize: 13,
                            color: c.textPrimary.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _Pill(
                                icon: RippleIcons.play,
                                label: 'Play',
                                solid: true,
                                onTap: () => handler.playSongs(songs, 0),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _Pill(
                                icon: RippleIcons.shuffle,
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
                  padding: EdgeInsets.fromLTRB(
                    20,
                    4,
                    20,
                    MediaQuery.paddingOf(context).bottom + 120,
                  ),
                  sliver: SliverList.builder(
                    itemCount: songs.length,
                    itemBuilder: (context, i) {
                      final tile = SongTile(
                        song: songs[i],
                        number: numbered ? i + 1 : null,
                        onTap: () => handler.playSongs(songs, i),
                        onLongPress: () => showSongOptions(
                          context,
                          ref,
                          songs[i],
                          extra: extraActions?.call(i) ?? const [],
                        ),
                      );
                      if (!numbered) return tile;
                      // Album rows have a thin line between them (design).
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: c.textPrimary.withValues(alpha: 0.08),
                            ),
                          ),
                        ),
                        child: tile,
                      );
                    },
                  ),
                ),
              ],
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
  final RippleIconData icon;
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
          RippleIcon(icon, size: 22, color: solid ? c.onSolid : c.textPrimary),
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
