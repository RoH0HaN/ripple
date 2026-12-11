import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/default_cover.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../player/mini_player.dart';
import '../player/player_providers.dart';
import 'collection_screen.dart';
import 'data/song.dart';
import 'library_providers.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider);

    return Scaffold(
      body: GlowBackground(
        child: WithMiniPlayer(
          child: SafeArea(
            bottom: false,
            child: songs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Could not read your music:\n$e',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              data: (_) => RefreshIndicator(
                onRefresh: () => ref.refresh(songsProvider.future),
                child: const CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(20, 16, 20, 16),
                      sliver: SliverToBoxAdapter(child: _Header()),
                    ),
                    _TabContent(),
                    SliverToBoxAdapter(child: SizedBox(height: 120)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- Header: title, count, search, tabs ----------------

class _Header extends ConsumerWidget {
  const _Header();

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
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Library', style: t.headlineLarge),
        const SizedBox(height: 14),
        const _SearchField(),
        const SizedBox(height: 14),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: LibraryTab.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final item = LibraryTab.values[i];
              final selected = item == tab;
              return GestureDetector(
                onTap: () => ref.read(libraryTabProvider.notifier).select(item),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? c.solid : c.glass,
                    borderRadius: BorderRadius.circular(19),
                    border: Border.all(color: c.glassEdge),
                  ),
                  child: Text(
                    item.label,
                    style: t.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected ? c.onSolid : c.textPrimary,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '$count ${tab.label.toLowerCase()}',
          style: t.bodyMedium?.copyWith(color: c.textSecondary),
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
    return Glass(
      radius: 22,
      child: SizedBox(
        height: 46,
        child: Row(
          children: [
            const SizedBox(width: 14),
            Icon(Icons.search_rounded, size: 20, color: c.textSecondary),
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
                  hintStyle: t.bodyLarge?.copyWith(color: c.textSecondary),
                ),
              ),
            ),
            if (_controller.text.isNotEmpty)
              IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
                onPressed: () {
                  _controller.clear();
                  _set('');
                },
              )
            else
              const SizedBox(width: 14),
          ],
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

    Widget empty() => const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(child: Text('Nothing found')),
      ),
    );

    final Widget sliver;
    switch (tab) {
      case LibraryTab.songs:
        final songs = ref.watch(filteredSongsProvider);
        sliver = songs.isEmpty
            ? empty()
            : SliverList.builder(
                itemCount: songs.length,
                itemBuilder: (_, i) => SongTile(
                  song: songs[i],
                  onTap: () => handler.playSongs(songs, i),
                ),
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
                    title: a.title,
                    subtitle: '${a.artist} · ${a.songs.length}',
                    onTap: () => Navigator.of(context).push(
                      CollectionScreen.route(
                        title: a.title,
                        subtitle: '${a.artist} · ${a.songs.length} songs',
                        songs: a.songs,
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
                    leading: DefaultCover(seed: a.name, size: 52, radius: 26),
                    title: a.name,
                    subtitle: '${a.songs.length} songs',
                    onTap: () => Navigator.of(context).push(
                      CollectionScreen.route(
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
                        child: Icon(Icons.folder_rounded, color: c.accent),
                      ),
                    ),
                    title: f.name,
                    subtitle: '${f.songs.length} songs · ${f.path}',
                    onTap: () => Navigator.of(context).push(
                      CollectionScreen.route(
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
  });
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
            DefaultCover(seed: title, size: box.maxWidth, radius: 20),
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
            Icon(Icons.chevron_right_rounded, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}

// ---------------- One song row (unchanged) ----------------

class SongTile extends StatelessWidget {
  const SongTile({super.key, required this.song, this.onTap});
  final Song song;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            DefaultCover(seed: song.title),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatDuration(song.duration),
              style: t.bodyMedium?.copyWith(
                color: c.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
