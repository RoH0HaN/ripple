import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../together/together_pill.dart';
import 'equalizer.dart';
import 'equalizer_screen.dart';
import 'sleep_timer.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/database/database_provider.dart';
import '../../core/widgets/close_when_gone.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/slide_up_route.dart';
import '../library/library_providers.dart';
import '../library/song_options_sheet.dart';
import '../lyrics/lyrics_screen.dart';
import '../together/together_screen.dart';
import 'glow_providers.dart';
import 'player_providers.dart';
import 'queue_screen.dart';
import '../together/jam_pill.dart';
import '../together/jam_providers.dart';

/// Now Playing, following the design: glass top bar, 320 px cover,
/// title + glass heart, glowing seek bar, controls, and a glass dock
/// (Lyrics · Together · Up Next) at the bottom.
class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  /// Slides up from the bottom, like opening a sheet.
  static Route<void> route() =>
      slideUpRoute(const NowPlayingScreen(), dragToDismiss: true);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final handler = ref.read(audioHandlerProvider);
    final item = ref.watch(currentItemProvider).value;
    final state = ref.watch(playbackStateProvider).value;
    if (item == null) {
      final player = ref.read(audioHandlerProvider);
      return CloseWhenGone(gone: () => player.mediaItem.value == null);
    }

    final songId = item.extras?['songId'] as int?;
    final playing = state?.playing ?? false;
    final shuffle = state?.shuffleMode == AudioServiceShuffleMode.all;
    final repeat = state?.repeatMode ?? AudioServiceRepeatMode.none;
    final size = MediaQuery.sizeOf(context);
    // 320 on a normal phone; smaller on short screens so everything fits.
    final coverSize = math.min(
      math.min(size.width - 48, 320.0),
      size.height * 0.4,
    );
    final idle = c.textPrimary.withValues(alpha: 0.75);
    // In someone else's Jam the host runs the music: controls are off.
    final jamHost = ref.watch(jamControlsLockedProvider);
    final locked = jamHost != null;
    // (Except Play, when the music was stopped on this phone only.)
    final stopped = ref.watch(stoppedHereProvider);

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              children: [
                // ---- Top bar
                Row(
                  children: [
                    GlassCircleButton(
                      icon: RippleIcons.chevronDown,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: TogetherPill(
                        // During Listen Together: "Listening with … · In sync".
                        fallback: JamPill(
                          fallback: Column(
                            children: [
                              Text(
                                'PLAYING FROM',
                                style: TextStyle(
                                  fontSize: 11,
                                  letterSpacing: 0.9,
                                  color: c.textPrimary.withValues(alpha: 0.7),
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'Library',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Builder(
                      builder: (button) => GlassCircleButton(
                        icon: RippleIcons.more,
                        onTap: () {
                          final song = songId == null
                              ? null
                              : ref.read(songsByIdProvider)[songId];
                          final leave = leaveSessionAction(ref);
                          final sleep = sleepTimerAction(context, ref);
                          final eq = sheetAction(
                            RippleIcons.equalizer,
                            'Equalizer · ${ref.read(equalizerProvider).label}',
                            () =>
                                Navigator.of(context)
                                    .push(EqualizerScreen.route()),
                          );
                          final jamAction = jamMenuAction(context, ref);
                          if (song != null) {
                            showSongOptions(
                              context,
                              ref,
                              song,
                              from: rectOf(button),
                              extra: [sleep, eq, ?leave, ?jamAction],
                            );
                          } else {
                            // A song the host sent (or added by a guest) isn't
                            // in your library: the menu has the rest.
                            showActionSheet(
                              context,
                              title: item.title,
                              message: item.artist,
                              actions: [sleep, eq, ?leave, ?jamAction],
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                // While a sleep timer is set: "Sleep · 23:41 left".
                const SleepTimerPill(),
                const Spacer(),

                // ---- Cover
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x73000000),
                        blurRadius: 60,
                        offset: Offset(0, 30),
                      ),
                    ],
                  ),
                  child: ArtworkImage(
                    songId: songId,
                    fileUri: item.artUri,
                    seed: item.title,
                    size: coverSize,
                    radius: 30,
                    large: true,
                  ),
                ),
                const Spacer(),

                // ---- Title + artist + heart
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
                            style: TextStyle(
                              fontSize: 16,
                              color: c.textPrimary.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _HeartButton(songId: songId),
                  ],
                ),
                const SizedBox(height: 22),
                _Locked(
                  locked: locked,
                  child: _SeekBar(songId: songId),
                ),
                const SizedBox(height: 22),

                // ---- Controls
                _Locked(
                  locked: locked && !stopped,
                  note: locked && !stopped
                      ? '$jamHost is playing the music for the Jam'
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _PlainButton(
                          size: 44,
                          onTap: () => handler.setShuffleMode(
                            shuffle
                                ? AudioServiceShuffleMode.none
                                : AudioServiceShuffleMode.all,
                          ),
                          child: RippleIcon(
                            RippleIcons.shuffle,
                            size: 22,
                            color: shuffle ? c.accent : idle,
                          ),
                        ),
                        _PlainButton(
                          size: 56,
                          onTap: handler.skipToPrevious,
                          child: RippleIcon(
                            RippleIcons.previous,
                            size: 30,
                            color: c.textPrimary,
                          ),
                        ),
                        GlassTapButton(
                          strong: true,
                          onTap: playing ? handler.pause : handler.play,
                          width: 80,
                          height: 80,
                          // Play ⇄ pause morphs with a little pop.
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            transitionBuilder: (child, anim) => ScaleTransition(
                              scale: Tween(begin: 0.6, end: 1.0).animate(
                                CurvedAnimation(
                                  parent: anim,
                                  curve: Curves.easeOutBack,
                                ),
                              ),
                              child: FadeTransition(
                                opacity: anim,
                                child: child,
                              ),
                            ),
                            child: RippleIcon(
                              playing ? RippleIcons.pause : RippleIcons.play,
                              key: ValueKey(playing),
                              size: 32,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        _PlainButton(
                          size: 56,
                          onTap: handler.skipToNext,
                          child: RippleIcon(
                            RippleIcons.next,
                            size: 30,
                            color: c.textPrimary,
                          ),
                        ),
                        _PlainButton(
                          size: 44,
                          // off → all → one → off
                          onTap: () => handler.setRepeatMode(switch (repeat) {
                            AudioServiceRepeatMode.none =>
                              AudioServiceRepeatMode.all,
                            AudioServiceRepeatMode.all =>
                              AudioServiceRepeatMode.one,
                            _ => AudioServiceRepeatMode.none,
                          }),
                          child: RippleIcon(
                            repeat == AudioServiceRepeatMode.one
                                ? RippleIcons.repeatOne
                                : RippleIcons.repeat,
                            size: 22,
                            color: repeat == AudioServiceRepeatMode.none
                                ? idle
                                : c.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),

                // ---- Dock (design: glass bar, 60 high, radius 30)
                Glass(
                  liquid: true,
                  radius: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    height: 58,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _DockButton(
                          icon: RippleIcons.lyrics,
                          label: 'Lyrics',
                          onTap: () =>
                              Navigator.of(context).push(LyricsScreen.route()),
                        ),
                        _DockButton(
                          icon: RippleIcons.together,
                          label: 'Listen together',
                          size: 24,
                          onTap: () =>
                              Navigator.of(context)
                                  .push(TogetherScreen.route()),
                        ),
                        _DockButton(
                          icon: RippleIcons.upNext,
                          label: 'Up next',
                          onTap: () =>
                              Navigator.of(context).push(QueueScreen.route()),
                        ),
                      ],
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

/// 44 px round glass button (back, close, ⋯). Used on several screens.
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 44,
    this.iconSize = 22,
  });
  final RippleIconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return GlassTapButton(
      onTap: onTap,
      width: size,
      height: size,
      child: RippleIcon(
        icon,
        size: iconSize,
        color: context.colors.textPrimary,
      ),
    );
  }
}

class _PlainButton extends StatelessWidget {
  const _PlainButton({
    required this.size,
    required this.onTap,
    required this.child,
  });
  final double size;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(
      width: size,
      height: size,
      child: Center(child: child),
    ),
  );
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 22,
  });
  final RippleIconData icon;
  final String label;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: RippleIcon(
            icon,
            size: size,
            color: context.colors.textPrimary,
          ),
        ),
      ),
    ),
  );
}

/// Heart in a 48 px glass circle (design). Filled when it's a favourite.
class _HeartButton extends ConsumerWidget {
  const _HeartButton({required this.songId});
  final int? songId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final id = songId;
    final isFav =
        id != null &&
        (ref.watch(favouriteIdsProvider).value ?? const []).contains(id);
    return Semantics(
      button: true,
      label: isFav ? 'Remove from favourites' : 'Add to favourites',
      child: GlassTapButton(
        onTap: () {
          if (id != null) ref.read(databaseProvider).toggleFavourite(id);
        },
        width: 48,
        height: 48,
        // The heart pops when it changes.
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: (child, anim) => ScaleTransition(
            scale: Tween(
              begin: 0.4,
              end: 1.0,
            ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
            child: child,
          ),
          child: RippleIcon(
            isFav ? RippleIcons.heartFilled : RippleIcons.heart,
            key: ValueKey(isFav),
            size: 22,
            color: isFav ? c.accent : c.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// Seek bar from the design: an 8 px glass groove, accent fill that glows,
/// 18 px white knob. Times left/right, file format in the middle.
/// While dragging it follows your finger, so it never jumps back and forth.
class _SeekBar extends ConsumerStatefulWidget {
  const _SeekBar({required this.songId});
  final int? songId;

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  double? _drag; // 0..1 while the finger is down

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final dur =
        ref.watch(durationProvider).value ??
        ref.watch(currentItemProvider).value?.duration ??
        Duration.zero;
    final id = widget.songId;
    final path = id == null ? null : ref.watch(songsByIdProvider)[id]?.path;
    final format = _format(path);

    final total = math.max(1, dur.inMilliseconds);
    final fraction = (_drag ?? pos.inMilliseconds / total).clamp(0.0, 1.0);
    final shown = Duration(milliseconds: (fraction * total).round());
    final label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: c.textPrimary.withValues(alpha: 0.7),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            double at(Offset local) =>
                (local.dx / box.maxWidth).clamp(0.0, 1.0);
            void seekTo(double f) => ref
                .read(audioHandlerProvider)
                .seek(Duration(milliseconds: (f * total).round()));
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => seekTo(at(d.localPosition)),
              onHorizontalDragStart: (d) =>
                  setState(() => _drag = at(d.localPosition)),
              onHorizontalDragUpdate: (d) =>
                  setState(() => _drag = at(d.localPosition)),
              onHorizontalDragEnd: (_) {
                final f = _drag;
                if (f != null) seekTo(f);
                setState(() => _drag = null);
              },
              onHorizontalDragCancel: () => setState(() => _drag = null),
              child: SizedBox(
                // Full width! Without it the bar was 0 px wide, and painting it
                // crashed, which also hid the shuffle/previous buttons and times.
                width: double.infinity,
                height: 28, // taller than it looks, so it's easy to grab
                child: CustomPaint(
                  painter: _SeekPainter(
                    fraction: fraction,
                    accent: c.accent,
                    groove: c.glass,
                    edge: c.glassEdge,
                    dragging: _drag != null,
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: Text(formatDuration(shown), style: label)),
            Text(format, style: label),
            Expanded(
              child: Text(
                '-${formatDuration(dur - shown)}',
                textAlign: TextAlign.right,
                style: label,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// "/Music/song.opus" → "OPUS" (real info, like the design's "FLAC · 24-bit").
  static String _format(String? path) {
    if (path == null) return '';
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot < path.lastIndexOf('/')) return '';
    return path.substring(dot + 1).toUpperCase();
  }
}

class _SeekPainter extends CustomPainter {
  _SeekPainter({
    required this.fraction,
    required this.accent,
    required this.groove,
    required this.edge,
    required this.dragging,
  });
  final double fraction;
  final Color accent;
  final Color groove;
  final Color edge;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    const h = 8.0;
    final top = (size.height - h) / 2;
    final track = RRect.fromLTRBR(
      0,
      top,
      size.width,
      top + h,
      const Radius.circular(4),
    );
    canvas.drawRRect(track, Paint()..color = groove);
    canvas.drawRRect(
      track,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = edge,
    );

    final x = size.width * fraction;
    final fill = RRect.fromLTRBR(0, top, x, top + h, const Radius.circular(4));
    // Glow: two soft halos around the fill (plain shapes, no blur filter,
    // so redrawing on every position update costs nothing).
    if (x > 0) {
      canvas.drawRRect(
        fill.inflate(5),
        Paint()..color = accent.withValues(alpha: 0.12),
      );
      canvas.drawRRect(
        fill.inflate(2.5),
        Paint()..color = accent.withValues(alpha: 0.22),
      );
    }
    canvas.drawRRect(fill, Paint()..color = accent);

    if (size.width < 18) return; // too narrow to draw a knob
    final knob = Offset(x.clamp(9.0, size.width - 9.0), size.height / 2);
    final r = dragging ? 11.0 : 9.0;
    // Soft shadow under the knob, as two plain circles (no blur filter).
    canvas.drawCircle(
      knob.translate(0, 2),
      r + 2,
      Paint()..color = const Color(0x22000000),
    );
    canvas.drawCircle(
      knob.translate(0, 1.5),
      r + 0.5,
      Paint()..color = const Color(0x33000000),
    );
    canvas.drawCircle(knob, r, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_SeekPainter old) =>
      old.fraction != fraction ||
      old.accent != accent ||
      old.dragging != dragging ||
      old.groove != groove;
}

/// Jam guests: dimmed and not tappable, with a short note on top.
class _Locked extends StatelessWidget {
  const _Locked({required this.locked, required this.child, this.note});
  final bool locked;
  final Widget child;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final body = IgnorePointer(
      ignoring: locked,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 250),
        opacity: locked ? 0.3 : 1,
        child: child,
      ),
    );
    if (note == null) return body;
    return Stack(
      alignment: Alignment.center,
      children: [
        body,
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: context.colors.glassStrong,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.colors.glassEdge),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(RippleIcons.jam, size: 15, color: context.colors.accent),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  note!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
