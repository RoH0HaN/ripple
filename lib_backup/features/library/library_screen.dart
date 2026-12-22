import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassProgressIndicator;

import '../../core/widgets/dialogs.dart';
import '../../core/database/app_database.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/surfaces.dart';
import '../home/home_shell.dart';
import '../player/player_providers.dart';
import 'collection_screen.dart';
import 'data/song.dart';
import 'library_providers.dart';
import 'playlist_screen.dart';
import 'song_options_sheet.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key, this.onOpenTogether});

  /// The round button next to the title (switches to the Together tab).
  final VoidCallback? onOpenTogether;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider);
    ref.watch(sessionRestoreProvider); // put last session back once songs load
    final top = MediaQuery.paddingOf(context).top;

    return songs.when(
      // skipLoadingOnRefresh (default) keeps the list on screen during a rescan,
      // so the scroll position is never thrown away.
      loading: () => const Center(
        child: GlassProgressIndicator.circular(size: 28, strokeWidth: 3),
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
      data: (_) => CustomScrollView(
        // Each tab owns its scroll position (tabs live side by side in an
        // IndexedStack and must not share Android's primary controller).
        primary: false,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(20, top + 12, 20, 6),
            sliver: SliverToBoxAdapter(
              child: _Header(onOpenTogether: onOpenTogether),
            ),
          ),
          const _TabContent(),
          // Room for the mini-player + tab bar
          SliverToBoxAdapter(
            child: SizedBox(height: ShellMetrics.listEndPadding(context)),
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

  void _set(String q) {
    ref.read(searchQueryProvider.notifier).set(q);
    setState(() {}); // show/hide the clear button
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    // iOS search field: a flat rounded field (iOS draws these plain, not
    // as glass), with a clear (x) button while there's text. Flat = it
    // costs nothing while the header scrolls.
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: c.glass,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.glassEdge),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          RippleIcon(
            RippleIcons.search,
            size: 18,
            color: c.textPrimary.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _controller,
              onChanged: _set,
              style: t.bodyLarge,
              cursorColor: c.accent,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Songs, artists, folders',
                hintStyle: t.bodyLarge?.copyWith(
                  color: c.textPrimary.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
          if (_controller.text.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _controller.clear();
                _set('');
              },
              child: SizedBox(
                width: 40,
                height: 44,
                child: Center(
                  child: RippleIcon(
                    RippleIcons.close,
                    size: 16,
                    color: c.textSecondary,
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: 14),
        ],
      ),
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
  const _TabContent();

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
                itemExtent:
                    60, // every song row is 60 px: no measuring while scrolling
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
                itemExtent:
                    60, // every song row is 60 px: no measuring while scrolling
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

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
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
  });
  final Song song;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Album pages show the track number instead of the cover.
  final int? number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final playing = ref.watch(
      currentItemProvider.select((a) => a.value?.extras?['songId'] == song.id),
    );
    final dim = c.textPrimary;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress == null
          ? null
          : () {
              rememberPressed(context); // the menu grows out of this row
              onLongPress!();
            },
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: number == null ? 60 : 54,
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
                  Text(
                    song.title,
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
                    Text(
                      song.artist,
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
