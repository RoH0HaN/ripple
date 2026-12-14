import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ripple/core/widgets/slide_up_route.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/database/database_provider.dart';
import '../../core/widgets/ripple_icons.dart';
import '../library/library_providers.dart';
import '../library/song_options_sheet.dart';
import '../lyrics/lyrics_screen.dart';
import 'player_providers.dart';
import 'queue_screen.dart';
import 'glow_providers.dart';

class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  /// Slides up from the bottom, like opening a sheet.
  static Route<void> route() => slideUpRoute(const NowPlayingScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final handler = ref.read(audioHandlerProvider);
    final item = ref.watch(currentItemProvider).value;
    final state = ref.watch(playbackStateProvider).value;
    if (item == null) return const Scaffold();

    final playing = state?.playing ?? false;
    final shuffle = state?.shuffleMode == AudioServiceShuffleMode.all;
    final repeat = state?.repeatMode ?? AudioServiceRepeatMode.none;
    final coverSize = math.min(MediaQuery.sizeOf(context).width - 48, 330.0);

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
            child: Column(
              children: [
                // Top bar
                Row(
                  children: [
                    _GlassIconButton(
                      icon: RippleIcons.chevronDown,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            'PLAYING FROM',
                            style: t.labelSmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Library',
                            style: t.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _GlassIconButton(
                      icon: RippleIcons.more,
                      onTap: () {
                        final id = item.extras?['songId'] as int?;
                        final song = id == null
                            ? null
                            : ref.read(songsByIdProvider)[id];
                        if (song != null) showSongOptions(context, ref, song);
                      },
                    ),
                  ],
                ),
                const Spacer(),

                // Artwork
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x59000000),
                        blurRadius: 50,
                        offset: Offset(0, 26),
                      ),
                    ],
                  ),
                  child: ArtworkImage(
                    songId: item.extras?['songId'] as int?,
                    seed: item.title,
                    size: coverSize,
                    radius: 30,
                    large: true,
                  ),
                ),
                const Spacer(),

                // Title + artist + heart
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.headlineSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.artist ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodyLarge?.copyWith(
                              color: c.textSecondary,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Builder(
                      builder: (context) {
                        final songId = item.extras?['songId'] as int?;
                        final isFav =
                            songId != null &&
                            (ref.watch(favouriteIdsProvider).value ?? const [])
                                .contains(songId);
                        return IconButton(
                          iconSize: 28,
                          icon: RippleIcon(
                            isFav ? RippleIcons.heartFilled : RippleIcons.heart,
                            color: isFav ? c.accent : c.textSecondary,
                          ),
                          onPressed: songId == null
                              ? null
                              : () => ref
                                    .read(databaseProvider)
                                    .toggleFavourite(songId),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _PillButton(
                      icon: Icon(
                        Icons.lyrics_rounded,
                        size: 20,
                        color: c.textPrimary,
                      ),
                      label: 'Lyrics',
                      onTap: () =>
                          Navigator.of(context).push(LyricsScreen.route()),
                    ),
                    const SizedBox(width: 10),
                    _PillButton(
                      icon: RippleIcon(
                        RippleIcons.upNext,
                        size: 20,
                        color: c.textPrimary,
                      ),
                      label: 'Up Next',
                      onTap: () =>
                          Navigator.of(context).push(QueueScreen.route()),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const _SeekBar(),
                const SizedBox(height: 12),

                // Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: RippleIcon(
                        RippleIcons.shuffle,
                        color: shuffle ? c.accent : c.textSecondary,
                      ),
                      onPressed: () => handler.setShuffleMode(
                        shuffle
                            ? AudioServiceShuffleMode.none
                            : AudioServiceShuffleMode.all,
                      ),
                    ),
                    IconButton(
                      iconSize: 42,
                      color: c.textPrimary,
                      icon: const RippleIcon(RippleIcons.previous),
                      onPressed: handler.skipToPrevious,
                    ),
                    GestureDetector(
                      onTap: playing ? handler.pause : handler.play,
                      child: Glass(
                        strong: true,
                        radius: 40,
                        child: SizedBox(
                          width: 80,
                          height: 80,
                          child: RippleIcon(
                            playing ? RippleIcons.pause : RippleIcons.play,
                            size: 42,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      iconSize: 42,
                      color: c.textPrimary,
                      icon: const RippleIcon(RippleIcons.next),
                      onPressed: handler.skipToNext,
                    ),
                    IconButton(
                      icon: RippleIcon(
                        repeat == AudioServiceRepeatMode.one
                            ? RippleIcons.repeatOne
                            : RippleIcons.repeat,
                        color: repeat == AudioServiceRepeatMode.none
                            ? c.textSecondary
                            : c.accent,
                      ),
                      // off → all → one → off
                      onPressed: () => handler.setRepeatMode(switch (repeat) {
                        AudioServiceRepeatMode.none =>
                          AudioServiceRepeatMode.all,
                        AudioServiceRepeatMode.all =>
                          AudioServiceRepeatMode.one,
                        _ => AudioServiceRepeatMode.none,
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({required this.icon, required this.onTap});
  final RippleIconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Glass(
        radius: 22,
        child: SizedBox(
          width: 44,
          height: 44,
          child: RippleIcon(icon, color: context.colors.textPrimary),
        ),
      ),
    );
  }
}

/// Seek bar. While dragging, it shows your finger's position instead of
/// the player's, so it doesn't jump back and forth.
class _SeekBar extends ConsumerStatefulWidget {
  const _SeekBar();

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final dur =
        ref.watch(durationProvider).value ??
        ref.watch(currentItemProvider).value?.duration ??
        Duration.zero;

    final maxMs = math.max(1, dur.inMilliseconds).toDouble();
    final valueMs = (_dragMs ?? pos.inMilliseconds.toDouble()).clamp(
      0.0,
      maxMs,
    );
    final shown = Duration(milliseconds: valueMs.round());

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 6,
            activeTrackColor: c.accent,
            inactiveTrackColor: c.divider,
            thumbColor: Colors.white,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
          ),
          child: Slider(
            value: valueMs,
            max: maxMs,
            onChanged: (v) => setState(() => _dragMs = v),
            onChangeEnd: (v) {
              ref
                  .read(audioHandlerProvider)
                  .seek(Duration(milliseconds: v.round()));
              setState(() => _dragMs = null);
            },
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatDuration(shown),
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            Text(
              '-${formatDuration(dur - shown)}',
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ],
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(width: 8),
            Text(
              label,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
