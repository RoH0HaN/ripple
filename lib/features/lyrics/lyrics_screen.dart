import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassProgressIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/close_when_gone.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/slide_up_route.dart';
import '../../core/database/database_provider.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/surfaces.dart';
import '../player/glow_providers.dart';
import '../player/player_providers.dart';
import 'data/lyrics.dart';
import 'lyrics_providers.dart';

class LyricsScreen extends ConsumerWidget {
  const LyricsScreen({super.key});

  static Route<void> route() => slideUpRoute(const LyricsScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentItemProvider).value;
    final id = ref.watch(currentSongIdProvider);
    if (item == null) {
      final player = ref.read(audioHandlerProvider);
      return CloseWhenGone(gone: () => player.mediaItem.value == null);
    }

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: SafeArea(
          child: Column(
            children: [
              _TopBar(item: item),
              Expanded(
                child: id != null
                    ? _LyricsBody(key: ValueKey(id), songId: id)
                    // A song your partner sent: it has a file, not a library id.
                    : item.extras?['remote'] == true &&
                          item.id.startsWith('file:')
                    ? _RemoteLyricsBody(key: ValueKey(item.id), item: item)
                    : const _Message('No lyrics for this song'),
              ),
              // Design: small glass player at the bottom of the lyrics.
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: _LyricsControls(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- top bar

class _TopBar extends StatelessWidget {
  const _TopBar({required this.item});
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: Row(
        children: [
          ArtworkImage(
            songId: item.extras?['songId'] as int?,
            fileUri: item.artUri,
            seed: item.title,
            size: 48,
            radius: 12,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.artist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: c.textPrimary.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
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
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- states

class _LyricsBody extends ConsumerWidget {
  const _LyricsBody({super.key, required this.songId});
  final int songId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(fileAccessProvider).value ?? false;
    return ref
        .watch(lyricsProvider(songId))
        .when(
          skipLoadingOnRefresh:
              false, // ← show the spinner on "Search again" too
          loading: () => const Center(
            child: GlassProgressIndicator.circular(size: 28, strokeWidth: 3),
          ),
          error: (_, _) => const _Message('Couldn\'t load lyrics'),
          data: (lyrics) {
            if (lyrics != null) return _LyricsView(lyrics: lyrics);
            // Nothing found: offer file access in case there are .lrc/.ttml files
            return access ? _NoLyrics(songId: songId) : const _AccessCard();
          },
        );
  }
}

/// Lyrics for a shared song (Listen Together, partner's phone).
class _RemoteLyricsBody extends ConsumerWidget {
  const _RemoteLyricsBody({super.key, required this.item});
  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = (
      path: Uri.parse(item.id).toFilePath(),
      title: item.title,
      artist: item.artist ?? '',
      durationMs: item.duration?.inMilliseconds ?? 0,
    );
    return ref
        .watch(remoteLyricsProvider(song))
        .when(
          loading: () => const Center(
            child: GlassProgressIndicator.circular(size: 28, strokeWidth: 3),
          ),
          error: (_, _) => const _Message('Couldn\'t load lyrics'),
          data: (lyrics) => lyrics == null
              ? const _Message('No lyrics for this song')
              : _LyricsView(lyrics: lyrics),
        );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyLarge
          ?.copyWith(color: context.colors.textSecondary),
    ),
  );
}

class _NoLyrics extends ConsumerWidget {
  const _NoLyrics({required this.songId});
  final int songId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'No lyrics for this song',
            style: t.bodyLarge?.copyWith(color: context.colors.textSecondary),
          ),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: () async {
              // Forget the saved "nothing found" and look again
              await ref.read(databaseProvider).forgetLyrics(songId);
              ref.invalidate(lyricsProvider(songId));
            },
            child: Glass(
              radius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              child: Text(
                'Search again',
                style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccessCard extends ConsumerWidget {
  const _AccessCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Glass(
          radius: 24,
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No lyrics found online',
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Have .ttml or .lrc files next to your songs? Allow "All files access" so Ripple can read them.',
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: 18),
              // Solid button, not glass: glass inside glass flickers.
              PrimaryButton(
                label: 'Allow access',
                height: 46,
                radius: 23,
                onTap: () => ref.read(fileAccessProvider.notifier).request(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- lyrics

class _LyricsView extends ConsumerStatefulWidget {
  const _LyricsView({required this.lyrics});
  final Lyrics lyrics;

  @override
  ConsumerState<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<_LyricsView> {
  late final List<GlobalKey> _keys = List.generate(
    widget.lyrics.lines.length,
    (_) => GlobalKey(),
  );
  int _active = -2; // -2 = nothing shown yet
  bool _first = true;
  DateTime _pausedUntil = DateTime(0); // auto-scroll paused while you scroll

  /// Scrolls so the active line sits ~30% from the top.
  void _follow() {
    if (!mounted || DateTime.now().isBefore(_pausedUntil)) return;
    final i = _active < 0 ? 0 : _active;
    if (i >= _keys.length) return;
    final ctx = _keys[i].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.3,
      duration: _first ? Duration.zero : const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
    _first = false;
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final index = lyrics.indexAt(pos);

    // The line changed → scroll to it after this frame is drawn.
    if (index != _active) {
      _active = index;
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    }

    return LayoutBuilder(
      builder: (context, box) => ShaderMask(
        // Soft fade at the top and bottom edges
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, 0.08, 0.85, 1],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            final byFinger =
                (n is ScrollStartNotification && n.dragDetails != null) ||
                (n is ScrollUpdateNotification && n.dragDetails != null);
            if (byFinger) {
              _pausedUntil = DateTime.now().add(const Duration(seconds: 3));
            }
            return false;
          },
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              box.maxHeight * 0.3,
              24,
              box.maxHeight * 0.55,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < lyrics.lines.length; i++)
                  _LineTile(
                    key: _keys[i],
                    line: lyrics.lines[i],
                    synced: lyrics.synced,
                    // Before the first line, the first line counts as "next".
                    offset: i - (index < 0 ? -1 : index),
                    position: pos,
                    onTap: lyrics.synced
                        ? () => ref
                              .read(audioHandlerProvider)
                              .seek(lyrics.lines[i].time)
                        : null,
                  ),

                if (lyrics.source == 'lrclib')
                  Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: Text(
                      'Lyrics from LRCLIB',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: context.colors.textSecondary),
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

class _LineTile extends StatelessWidget {
  const _LineTile({
    super.key,
    required this.line,
    required this.synced,
    required this.offset,
    required this.position,
    required this.onTap,
  });

  final LyricLine line;
  final bool synced;

  /// 0 = the line being sung, -1 = the one before, 1 = the next one…
  final int offset;
  final Duration position;
  final VoidCallback? onTap;

  bool get active => offset == 0;

  /// Design: sung lines 40%, current 100% (with a soft glow), next 55%,
  /// lines further ahead 32%.
  double get _opacity {
    if (!synced || active) return 1;
    if (offset < 0) return 0.4;
    if (offset == 1) return 0.55;
    return 0.32;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = TextStyle(
      fontSize: 28,
      fontWeight: FontWeight.w800,
      height: 1.2,
      letterSpacing: -0.56,
      color: c.textPrimary,
      shadows: active
          ? [
              Shadow(
                color: c.textPrimary.withValues(alpha: 0.45),
                blurRadius: 24,
              ),
            ]
          : null,
    );

    final Widget text;
    if (line.text.isEmpty) {
      text = Text('•  •  •', style: style); // instrumental gap
    } else if (active && line.words.isNotEmpty) {
      // Karaoke: words already sung are bright, the rest dim
      text = Text.rich(
        TextSpan(
          children: [
            for (final w in line.words)
              TextSpan(
                text: w.text,
                style: TextStyle(
                  color: w.start <= position
                      ? c.textPrimary
                      : c.textPrimary.withValues(alpha: 0.4),
                ),
              ),
          ],
        ),
        style: style,
      );
    } else {
      text = Text(line.text, style: style);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: 11,
        ), // 22 px between lines
        child: AnimatedOpacity(
          opacity: _opacity,
          duration: const Duration(milliseconds: 300),
          child: text,
        ),
      ),
    );
  }
}

/// Glass card under the lyrics: thin progress line, time, ⏮ ⏯ ⏭, time left.
class _LyricsControls extends ConsumerWidget {
  const _LyricsControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final handler = ref.read(audioHandlerProvider);
    final playing = ref.watch(
      playbackStateProvider.select((s) => s.value?.playing ?? false),
    );
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final dur =
        ref.watch(durationProvider).value ??
        ref.watch(currentItemProvider).value?.duration ??
        Duration.zero;
    final total = dur.inMilliseconds;
    final fraction = total == 0
        ? 0.0
        : (pos.inMilliseconds / total).clamp(0.0, 1.0);
    final time = TextStyle(
      fontSize: 12,
      color: c.textPrimary.withValues(alpha: 0.75),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Glass(
      liquid: true,
      radius: 28,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              width:
                  double.infinity, // full width (it was shrinking to the fill)
              height: 6,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: c.textPrimary.withValues(alpha: 0.2),
                    ),
                  ),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: fraction,
                    heightFactor: 1,
                    child: ColoredBox(color: c.textPrimary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 52,
                child: Text(formatDuration(pos), style: time),
              ),
              const Spacer(),
              _Tap(
                onTap: handler.skipToPrevious,
                child: RippleIcon(
                  RippleIcons.previous,
                  size: 26,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(width: 18),
              GestureDetector(
                onTap: playing ? handler.pause : handler.play,
                child: Inset(
                  tone: InsetTone.raised,
                  radius: 26,
                  width: 52,
                  height: 52,
                  child: RippleIcon(
                    playing ? RippleIcons.pause : RippleIcons.play,
                    size: 26,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 18),
              _Tap(
                onTap: handler.skipToNext,
                child: RippleIcon(
                  RippleIcons.next,
                  size: 26,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: 52,
                child: Text(
                  '-${formatDuration(dur - pos)}',
                  textAlign: TextAlign.right,
                  style: time,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(width: 44, height: 44, child: Center(child: child)),
  );
}
