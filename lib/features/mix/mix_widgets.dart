import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/format.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../library/data/song.dart';
import '../library/library_providers.dart';
import '../player/glow_providers.dart';
import '../player/player_providers.dart';
import 'mix_logic.dart';
import 'mix_providers.dart';
import 'mix_screen.dart';

/// A mix's cover: four of its songs' covers, two by two.
class MixCover extends StatelessWidget {
  const MixCover({
    super.key,
    required this.name,
    required this.songs,
    required this.size,
    this.radius = 16,
  });
  final String name;
  final List<Song> songs;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final half = size / 2;
    Widget tile(int i) => ArtworkImage(
      songId: songs[i].id,
      seed: songs[i].title,
      size: half,
      radius: 0,
    );
    // A new mix fades in over the old one.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutCubic,
      child: ClipRRect(
        key: ValueKey(songs.take(4).map((s) => s.id).join('-')),
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: size,
          height: size,
          child: songs.length < 4
              ? DefaultCover(seed: name, size: size, radius: radius)
              : Column(
                  children: [
                    Row(children: [tile(0), tile(1)]),
                    Row(children: [tile(2), tile(3)]),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The library's way into your mix. While Ripple is still getting to know
/// you, [showLearning] shows how far it is (else there's nothing yet).
class MixCard extends ConsumerWidget {
  const MixCard({super.key, this.showLearning = false});
  final bool showLearning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(searchQueryProvider).isNotEmpty) {
      return const SizedBox.shrink();
    }
    final mix = ref.watch(mixProvider).value;
    if (mix == null) {
      final knows = ref.watch(mixKnowsProvider);
      return showLearning && knows < kMixNeeds
          ? _Learning(knows: knows)
          : const SizedBox.shrink();
    }

    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final first = mix.songs.first;
    final glows = ref.watch(
      coverGlowsProvider((id: first.id, title: first.title)),
    );
    final artists = <String>{
      for (final s in mix.songs)
        if (mainArtist(s).isNotEmpty) mainArtist(s),
    }.take(2).join(', ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(MixScreen.route()),
        child: DecoratedBox(
          // Its own colours, shining through the glass.
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                glows[0].withValues(alpha: 0.38),
                glows[1].withValues(alpha: 0.22),
              ],
            ),
          ),
          child: Glass(
            radius: 24,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                MixCover(name: mix.name, songs: mix.songs, size: 58),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mix.kind == MixKind.now
                            ? 'YOUR ${mix.part.label.toUpperCase()} MIX'
                            : 'YOUR MIX · ${mix.kind.label.toUpperCase()}',
                        style: t.labelSmall?.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        mix.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyLarge?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          songCount(mix.songs.length),
                          if (artists.isNotEmpty) artists,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                GlassTapButton(
                  width: 44,
                  height: 44,
                  semanticLabel: 'Play your mix',
                  onTap: () => ref
                      .read(audioHandlerProvider)
                      .playSongs(mix.songs, 0, whole: true),
                  child: Center(
                    child: RippleIcon(
                      RippleIcons.play,
                      size: 18,
                      color: c.textPrimary,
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

class _Learning extends StatelessWidget {
  const _Learning({required this.knows});
  final int knows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Glass(
        radius: 24,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Inset(
              tone: InsetTone.raised,
              radius: 16,
              width: 58,
              height: 58,
              child: RippleIcon(
                RippleIcons.sparkles,
                size: 26,
                color: c.accent,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'A mix made for you',
                    style: t.bodyLarge?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Getting to know you: $knows of $kMixNeeds songs. '
                    'Keep listening, or ♥ some you love.',
                    style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: knows / kMixNeeds,
                      minHeight: 4,
                      color: c.accent,
                      backgroundColor: c.divider,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
