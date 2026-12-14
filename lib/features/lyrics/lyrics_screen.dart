import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/slide_up_route.dart';
import '../../core/database/database_provider.dart';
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
    if (item == null) return const Scaffold();

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: SafeArea(
          child: Column(
            children: [
              _TopBar(item: item),
              Expanded(
                child: id == null
                    ? const _Message('No lyrics for this song')
                    : _LyricsBody(key: ValueKey(id), songId: id),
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
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        children: [
          ArtworkImage(
            songId: item.extras?['songId'] as int?,
            seed: item.title,
            size: 48,
            radius: 10,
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
          loading: () =>
              const Center(child: CircularProgressIndicator.adaptive()),
          error: (_, _) => const _Message('Couldn\'t load lyrics'),
          data: (lyrics) {
            if (lyrics != null) return _LyricsView(lyrics: lyrics);
            // Nothing found: offer file access in case there are .lrc/.ttml files
            return access ? _NoLyrics(songId: songId) : const _AccessCard();
          },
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
              GestureDetector(
                onTap: () => ref.read(fileAccessProvider.notifier).request(),
                child: Glass(
                  strong: true,
                  radius: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 11,
                  ),
                  child: Text(
                    'Allow access',
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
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
                    active: i == index,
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
    required this.active,
    required this.position,
    required this.onTap,
  });

  final LyricLine line;
  final bool synced;
  final bool active;
  final Duration position;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.headlineSmall?.copyWith(
      fontSize: 26,
      fontWeight: FontWeight.w700,
      height: 1.3,
      color: c.textPrimary,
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
                      : c.textPrimary.withValues(alpha: 0.35),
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
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: AnimatedOpacity(
          opacity: !synced || active ? 1 : 0.35,
          duration: const Duration(milliseconds: 300),
          child: AnimatedScale(
            scale: !synced || active ? 1 : 0.96,
            alignment: Alignment.centerLeft,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            child: text,
          ),
        ),
      ),
    );
  }
}
