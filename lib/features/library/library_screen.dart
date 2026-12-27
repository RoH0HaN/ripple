import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/dialogs.dart';
import '../../core/database/app_database.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_logo.dart';
import '../../core/widgets/ripple_waves.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/press_row.dart';
import '../../core/widgets/search_field.dart';
import '../../core/widgets/surfaces.dart';
import '../home/home_shell.dart';
import '../mix/mix_widgets.dart';
import '../player/player_providers.dart';
import '../../core/utils/alphabet.dart';
import 'alphabet_bar.dart';
import 'collection_screen.dart';
import 'data/song.dart';
import 'library_providers.dart';
import 'playlist_screen.dart';
import 'song_options_sheet.dart';

/// Every song row with a cover has this height (also used to jump to a
/// letter without measuring anything).
const _songRowHeight = 60.0;

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.onOpenTogether});

  /// The round button next to the title (switches to the Together tab).
  final VoidCallback? onOpenTogether;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _scroll = ScrollController();
  final _listKey = GlobalKey(); // the tab's content, under the header

  /// Where the A–Z bar starts: at the first song while the header is on
  /// screen, then just under the status bar. null = not known yet.
  final _barTop = ValueNotifier<double?>(null);
  bool _holdingBar = false;

  /// The letter of the first song on screen, for the A–Z bar.
  final _letter = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _barTop.dispose();
    _letter.dispose();
    super.dispose();
  }

  double get _screenTop => MediaQuery.paddingOf(context).top + 12;

  /// How far down the page the list starts (the header's full height).
  double? get _listStart {
    final list = _listKey.currentContext?.findRenderObject();
    if (list is! RenderSliver || !list.attached) return null;
    return list.constraints.precedingScrollExtent;
  }

  void _onScroll() {
    _placeBar();
    _findLetter();
  }

  void _findLetter() {
    // While you slide along the bar, it's the letter under your finger.
    if (!mounted || _holdingBar || _scroll.positions.length != 1) return;
    final start = _listStart;
    final letters = ref.read(songLettersProvider);
    if (start == null || letters == null) return;
    final past = _scroll.position.pixels + _screenTop - start;
    // Half a row of slack: a row counts as gone when half of it is.
    _letter.value = letterAt(letters, (past / _songRowHeight + 0.5).floor());
  }

  void _placeBar() {
    // It stays still under a finger, or its letters would slide away.
    if (!mounted || _holdingBar || _scroll.positions.length != 1) return;
    final start = _listStart;
    if (start == null) return;
    _barTop.value = math.max(_screenTop, start - _scroll.position.pixels);
  }

  void _pickLetter(int letter, List<int> starts) {
    // The dot stays on the letter you picked, also near the end of the
    // list, where that song can't reach the top of the screen.
    _letter.value = letterAt(starts, starts[letter]);
    _jumpToSong(starts[letter]);
  }

  void _jumpToSong(int index) {
    if (_scroll.positions.length != 1) return;
    final start = _listStart;
    if (start == null) return;
    final to = start + index * _songRowHeight - _screenTop;
    _scroll.jumpTo(to.clamp(0.0, _scroll.position.maxScrollExtent));
  }

  void _holdBar(bool holding) {
    _holdingBar = holding;
    if (!holding) _placeBar();
  }

  @override
  Widget build(BuildContext context) {
    final songs = ref.watch(songsProvider);
    final letters = ref.watch(libraryTabProvider) == LibraryTab.songs
        ? ref.watch(songLettersProvider)
        : null;
    ref.watch(sessionRestoreProvider); // put last session back once songs load
    final top = MediaQuery.paddingOf(context).top;

    return songs.when(
      // skipLoadingOnRefresh (default) keeps the list on screen during a rescan,
      // so the scroll position is never thrown away.
      loading: () => const Center(
        child: RippleWaves(
          from: 34,
          reach: 130,
          period: Duration(seconds: 3),
          child: RippleLogo(size: 76),
        ),
      ),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Could not read your music:\n$e',
            textAlign: TextAlign.center,
          ),
        ),
      ),
      // No SafeArea and no pull-to-refresh: the list scrolls under the
      // status bar (the shell fades it there), like the design.
      // Rescanning lives in Settings.
      data: (_) => Stack(
        fit: StackFit.expand,
        children: [
          // Fires when the page's size changes without scrolling (the first
          // layout, the "Continue listening" card appearing).
          NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) {
              if (n.metrics.axis == Axis.vertical) _onScroll();
              return false;
            },
            child: CustomScrollView(
              // Each tab owns its scroll position (tabs live side by side in
              // an IndexedStack and must not share Android's primary
              // controller).
              controller: _scroll,
              primary: false,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(20, top + 12, 20, 6),
                  sliver: SliverToBoxAdapter(
                    child: _Header(onOpenTogether: widget.onOpenTogether),
                  ),
                ),
                _TabContent(key: _listKey),
                // Room for the mini-player + tab bar
                SliverToBoxAdapter(
                  child: SizedBox(height: ShellMetrics.listEndPadding(context)),
                ),
              ],
            ),
          ),
          if (letters != null)
            ValueListenableBuilder(
              valueListenable: _barTop,
              builder: (context, barTop, bar) => barTop == null
                  ? const SizedBox.shrink()
                  : Positioned(
                      top: barTop,
                      right: 0,
                      width: AlphabetBar.width,
                      // Clear of the mini-player and tab bar.
                      bottom:
                          ShellMetrics.miniPlayerBottom(context) +
                          ShellMetrics.miniPlayerHeight +
                          12,
                      child: bar!,
                    ),
              child: RepaintBoundary(
                child: AlphabetBar(
                  current: _letter,
                  onHold: _holdBar,
                  onLetter: (i) => _pickLetter(i, letters),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- Header: title, count, search, tabs ----------------

class _Header extends ConsumerWidget {
  const _Header({this.onOpenTogether});
  final VoidCallback? onOpenTogether;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final tab = ref.watch(libraryTabProvider);
    final count = switch (tab) {
      LibraryTab.songs => ref.watch(filteredSongsProvider).length,
      LibraryTab.albums => ref.watch(filteredAlbumsProvider).length,
      LibraryTab.artists => ref.watch(filteredArtistsProvider).length,
      LibraryTab.folders => ref.watch(filteredFoldersProvider).length,
      LibraryTab.favourites => ref.watch(favouriteSongsProvider).length,
      LibraryTab.playlists => ref.watch(playlistsProvider).value?.length ?? 0,
    };

    final unit = switch (tab) {
      LibraryTab.songs ||
      LibraryTab.favourites => count == 1 ? 'song' : 'songs',
      LibraryTab.playlists => count == 1 ? 'playlist' : 'playlists',
      LibraryTab.albums => count == 1 ? 'album' : 'albums',
      LibraryTab.artists => count == 1 ? 'artist' : 'artists',
      LibraryTab.folders => count == 1 ? 'folder' : 'folders',
    };

    // Design: title row · search · chips · continue card · "Songs  762 songs",
    // 16 px apart.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Library', style: t.headlineLarge)),
            GlassTapButton(
              onTap: onOpenTogether ?? () {},
              width: 44,
              height: 44,
              child: Center(
                child: RippleIcon(
                  RippleIcons.together,
                  size: 22,
                  color: c.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const _SearchField(),
        const SizedBox(height: 12),
        SizedBox(
          height: 40, // a little room for the press bounce
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: LibraryTab.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final item = LibraryTab.values[i];
              return FilterChipPill(
                label: item.label,
                selected: item == tab,
                onTap: () => ref.read(libraryTabProvider.notifier).select(item),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        const _ContinueCard(),
        if (tab == LibraryTab.songs || tab == LibraryTab.playlists)
          MixCard(showLearning: tab == LibraryTab.playlists),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  tab.label,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              Text(
                '$count $unit',
                style: TextStyle(
                  fontSize: 13,
                  color: c.textPrimary.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SearchField extends ConsumerStatefulWidget {
  const _SearchField();

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Cleared from outside (the back button): empty the field too.
    ref.listen(searchQueryProvider, (_, q) {
      if (q.isEmpty && _controller.text.isNotEmpty) _controller.clear();
    });
    return RippleSearchField(
      controller: _controller,
      onChanged: (q) => ref.read(searchQueryProvider.notifier).set(q),
      hint: 'Songs, artists, folders',
    );
  }
}

/// "Continue listening": the long file you were last in.
class _ContinueCard extends ConsumerWidget {
  const _ContinueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resume = ref.watch(continueListeningProvider).value;
    final searching = ref.watch(searchQueryProvider).isNotEmpty;
    if (resume == null || searching) return const SizedBox.shrink();

    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final song = resume.song;
    final total = song.duration.inMilliseconds;
    final progress = total == 0 ? 0.0 : resume.position.inMilliseconds / total;
    final left = song.duration - resume.position;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: () => ref.read(audioHandlerProvider).playSongs([song], 0),
        child: Glass(
          radius: 24,
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              ArtworkImage(
                songId: song.id,
                seed: song.title,
                size: 58,
                radius: 16,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CONTINUE LISTENING',
                      style: t.labelSmall?.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: progress.clamp(0.0, 1.0),
                              minHeight: 4,
                              color: c.accent,
                              backgroundColor: c.divider,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${formatDuration(left)} left',
                          style: t.bodyMedium?.copyWith(
                            color: c.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // Flat, not glass: glass inside glass flickers on Android.
              Inset(
                tone: InsetTone.raised,
                radius: 22,
                width: 44,
                height: 44,
                child: RippleIcon(
                  RippleIcons.play,
                  size: 18,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- Content for the selected tab ----------------

class _TabContent extends ConsumerWidget {
  const _TabContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(libraryTabProvider);
    final handler = ref.read(audioHandlerProvider);

    Widget empty([String message = 'Nothing found']) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Center(child: Text(message, textAlign: TextAlign.center)),
      ),
    );

    final Widget sliver;
    switch (tab) {
      case LibraryTab.songs:
        final songs = ref.watch(filteredSongsProvider);
        sliver = songs.isEmpty
            ? empty()
            : SliverFixedExtentList.builder(
                itemExtent: _songRowHeight, // no measuring while scrolling
                addAutomaticKeepAlives: false, // nothing to keep: lighter
                itemCount: songs.length,
                itemBuilder: (_, i) => SongTile(
                  song: songs[i],
                  onTap: () => handler.playSongs(songs, i),
                  onLongPress: () => showSongOptions(context, ref, songs[i]),
                ),
              );

      case LibraryTab.favourites:
        final favs = ref.watch(favouriteSongsProvider);
        sliver = favs.isEmpty
            ? empty('No favourites yet.\nTap ♥ on Now Playing to add one.')
            : SliverFixedExtentList.builder(
                itemExtent: _songRowHeight, // no measuring while scrolling
                addAutomaticKeepAlives: false, // nothing to keep: lighter
                itemCount: favs.length,
                itemBuilder: (_, i) => SongTile(
                  song: favs[i],
                  onTap: () => handler.playSongs(favs, i),
                  onLongPress: () => showSongOptions(context, ref, favs[i]),
                ),
              );

      case LibraryTab.playlists:
        final playlists =
            ref.watch(playlistsProvider).value ?? const <Playlist>[];
        final counts =
            ref.watch(playlistCountsProvider).value ?? const <int, int>{};
        sliver = SliverList.builder(
          itemCount: playlists.length + 1,
          itemBuilder: (context, i) {
            final c = context.colors;
            if (i == 0) {
              return _RowTile(
                leading: Glass(
                  radius: 14,
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Center(
                      child: RippleIcon(RippleIcons.add, color: c.accent),
                    ),
                  ),
                ),
                title: 'New playlist',
                subtitle: 'Collect songs you love together',
                onTap: () => createPlaylistFlow(context, ref),
              );
            }
            final p = playlists[i - 1];
            return _RowTile(
              leading: DefaultCover(seed: p.name, size: 52, radius: 14),
              title: p.name,
              subtitle: '${counts[p.id] ?? 0} songs',
              onTap: () =>
                  Navigator.of(context).push(PlaylistScreen.route(p.id)),
            );
          },
        );

      case LibraryTab.albums:
        final albums = ref.watch(filteredAlbumsProvider);
        sliver = albums.isEmpty
            ? empty()
            : SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.78,
                ),
                itemCount: albums.length,
                itemBuilder: (context, i) {
                  final a = albums[i];
                  return _AlbumCard(
                    coverSongId: a.songs.first.id,
                    title: a.title,
                    subtitle: '${a.artist} · ${a.songs.length}',
                    onTap: () => Navigator.of(context).push(
                      CollectionScreen.route(
                        coverSongId: a.songs.first.id,
                        title: a.title,
                        subtitle: '${a.artist} · ${a.songs.length} songs',
                        songs: a.songs,
                        numbered: true,
                      ),
                    ),
                  );
                },
              );

      case LibraryTab.artists:
        final artists = ref.watch(filteredArtistsProvider);
        sliver = artists.isEmpty
            ? empty()
            : SliverList.builder(
                itemCount: artists.length,
                itemBuilder: (context, i) {
                  final a = artists[i];
                  return _RowTile(
                    leading: ArtworkImage(
                      songId: a.songs.first.id,
                      seed: a.name,
                      size: 52,
                      radius: 26,
                    ),
                    title: a.name,
                    subtitle: '${a.songs.length} songs',
                    onTap: () => Navigator.of(context).push(
                      CollectionScreen.route(
                        coverSongId: a.songs.first.id,
                        title: a.name,
                        subtitle: 'Artist · ${a.songs.length} songs',
                        songs: a.songs,
                        round: true,
                      ),
                    ),
                  );
                },
              );

      case LibraryTab.folders:
        final folders = ref.watch(filteredFoldersProvider);
        sliver = folders.isEmpty
            ? empty()
            : SliverList.builder(
                itemCount: folders.length,
                itemBuilder: (context, i) {
                  final f = folders[i];
                  final c = context.colors;
                  return _RowTile(
                    leading: Glass(
                      radius: 14,
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: RippleIcon(RippleIcons.folder, color: c.accent),
                      ),
                    ),
                    title: f.name,
                    subtitle: '${f.songs.length} songs · ${f.path}',
                    onTap: () => Navigator.of(context).push(
                      CollectionScreen.route(
                        coverSongId: f.songs.first.id,
                        title: f.name,
                        subtitle: 'Folder · ${f.songs.length} songs',
                        songs: f.songs,
                      ),
                    ),
                  );
                },
              );
    }

    // The A–Z bar gets a little room of its own beside the song times.
    final bar =
        tab == LibraryTab.songs && ref.watch(songLettersProvider) != null;
    return SliverPadding(
      padding: EdgeInsets.only(left: 20, right: bar ? 28 : 20),
      sliver: sliver,
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.coverSongId,
  });
  final int? coverSongId;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return GestureDetector(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ArtworkImage(
              songId: coverSongId,
              seed: title,
              size: box.maxWidth,
              radius: 20,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 68,
        child: Row(
          children: [
            leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            RippleIcon(RippleIcons.chevronRight, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}

// ---------------- One song row ----------------

/// Design: 60 high, 46 px cover, title 15/600, artist 13 at 68%,
/// time 13 at 62%. The song that's playing has its title in the accent colour.
class SongTile extends ConsumerWidget {
  const SongTile({
    super.key,
    required this.song,
    this.onTap,
    this.onLongPress,
    this.number,
    this.highlight = '',
  });
  final Song song;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Album pages show the track number instead of the cover.
  final int? number;

  /// The search that found it: shown in the accent colour in the texts.
  final String highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final playing = ref.watch(
      currentItemProvider.select((a) => a.value?.extras?['songId'] == song.id),
    );
    final dim = c.textPrimary;

    return PressRow(
      onTap: onTap,
      onLongPress: onLongPress == null
          ? null
          : () {
              rememberPressed(context); // the menu grows out of this row
              onLongPress!();
            },
      child: SizedBox(
        height: number == null ? _songRowHeight : 54,
        child: Row(
          children: [
            if (number == null) ...[
              ArtworkImage(songId: song.id, seed: song.title, size: 46),
              const SizedBox(width: 12),
            ] else ...[
              SizedBox(
                width: 20,
                child: Text(
                  '$number',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 14,
                    color: dim.withValues(alpha: 0.62),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    _marked(song.title, highlight, c.accent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: playing ? c.accent : c.textPrimary,
                    ),
                  ),
                  if (number == null) ...[
                    const SizedBox(height: 2),
                    Text.rich(
                      _marked(song.artist, highlight, c.accent),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: dim.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatDuration(song.duration),
              style: TextStyle(
                fontSize: 13,
                color: dim.withValues(alpha: 0.62),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [text] with the part that matches [query] in [color].
TextSpan _marked(String text, String query, Color color) {
  final low = text.toLowerCase();
  final at = query.isEmpty || low.length != text.length
      ? -1
      : low.indexOf(query.toLowerCase());
  if (at < 0) return TextSpan(text: text);
  final end = at + query.length;
  return TextSpan(
    children: [
      TextSpan(text: text.substring(0, at)),
      TextSpan(
        text: text.substring(at, end),
        style: TextStyle(color: color),
      ),
      TextSpan(text: text.substring(end)),
    ],
  );
}
