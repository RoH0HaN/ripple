import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../player/player_providers.dart';
import 'collection_screen.dart';
import 'data/collections.dart';
import 'data/song.dart';
import 'library_providers.dart';

/// One row in an action sheet.
typedef SheetAction = ({
  RippleIconData icon,
  String label,
  VoidCallback onTap,
  bool destructive,
});

SheetAction sheetAction(
  RippleIconData icon,
  String label,
  VoidCallback onTap, {
  bool destructive = false,
}) => (icon: icon, label: label, onTap: onTap, destructive: destructive);

/// A glass sheet that slides up with a list of actions.
/// The sheet closes first, THEN the chosen action runs, so actions can safely
/// open dialogs, other sheets or screens.
Future<void> showActionSheet(
  BuildContext context, {
  Widget? header,
  required List<SheetAction> actions,
}) async {
  final chosen = await showModalBottomSheet<SheetAction>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _ActionSheet(header: header, actions: actions),
  );
  chosen?.onTap();
}

// ---------------- Song options ----------------

Future<void> showSongOptions(
  BuildContext context,
  WidgetRef ref,
  Song song, {
  List<SheetAction> extra = const [],
}) {
  final handler = ref.read(audioHandlerProvider);
  final db = ref.read(databaseProvider);
  final isFav = (ref.read(favouriteIdsProvider).value ?? const []).contains(
    song.id,
  );
  final album = ref
      .read(albumsProvider)
      .where((a) => a.id == song.albumId)
      .firstOrNull;
  final firstArtist = song.artist.split(artistSplit).first.trim();
  final artist = ref
      .read(artistsProvider)
      .where((a) => a.name == firstArtist)
      .firstOrNull;
  final navigator = Navigator.of(context);

  return showActionSheet(
    context,
    header: _SongHeader(song: song),
    actions: [
      sheetAction(RippleIcons.upNext, 'Play next', () {
        handler.playNext(song);
        showToast(context, 'Playing next', icon: RippleIcons.upNext);
      }),
      sheetAction(RippleIcons.add, 'Add to queue', () {
        handler.addToQueue(song);
        showToast(context, 'Added to queue', icon: RippleIcons.add);
      }),
      sheetAction(
        RippleIcons.playlistAdd,
        'Add to playlist…',
        () => showAddToPlaylist(context, ref, song),
      ),
      sheetAction(
        isFav ? RippleIcons.heartFilled : RippleIcons.heart,
        isFav ? 'Remove from favourites' : 'Add to favourites',
        () => db.toggleFavourite(song.id),
      ),
      if (album != null)
        sheetAction(
          RippleIcons.album,
          'Go to album',
          () => navigator.push(
            CollectionScreen.route(
              coverSongId: album.songs.first.id,
              title: album.title,
              subtitle: '${album.artist} · ${album.songs.length} songs',
              songs: album.songs,
              numbered: true,
            ),
          ),
        ),
      if (artist != null)
        sheetAction(
          RippleIcons.artist,
          'Go to artist',
          () => navigator.push(
            CollectionScreen.route(
              coverSongId: artist.songs.first.id,
              title: artist.name,
              subtitle: 'Artist · ${artist.songs.length} songs',
              songs: artist.songs,
              round: true,
            ),
          ),
        ),
      ...extra,
    ],
  );
}

// ---------------- Playlists ----------------

Future<void> showAddToPlaylist(BuildContext context, WidgetRef ref, Song song) {
  final db = ref.read(databaseProvider);
  final playlists = ref.read(playlistsProvider).value ?? const <Playlist>[];
  return showActionSheet(
    context,
    header: Text(
      'Add to playlist',
      style: Theme.of(context).textTheme.titleMedium,
    ),
    actions: [
      sheetAction(
        RippleIcons.add,
        'New playlist…',
        () => createPlaylistFlow(context, ref, addSong: song),
      ),
      for (final p in playlists)
        sheetAction(RippleIcons.lyrics, p.name, () async {
          final added = await db.addToPlaylist(p.id, song.id);
          if (context.mounted) {
            showToast(
              context,
              added ? 'Added to ${p.name}' : 'Already in ${p.name}',
              icon: added ? RippleIcons.check : RippleIcons.playlistAdd,
            );
          }
        }),
    ],
  );
}

/// Ask for a name, create the playlist, optionally add a first song.
Future<void> createPlaylistFlow(
  BuildContext context,
  WidgetRef ref, {
  Song? addSong,
}) async {
  final name = await askName(context, title: 'New playlist', action: 'Create');
  if (name == null || name.isEmpty) return;
  final db = ref.read(databaseProvider);
  final id = await db.createPlaylist(name);
  if (addSong != null) await db.addToPlaylist(id, addSong.id);
  if (context.mounted) {
    showToast(context, addSong != null ? 'Added to $name' : 'Created $name');
  }
}

// ---------------- Sheet UI ----------------

class _SongHeader extends StatelessWidget {
  const _SongHeader({required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        ArtworkImage(songId: song.id, seed: song.title, size: 50, radius: 13),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              Text(
                '${song.artist} · ${formatDuration(song.duration)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActionSheet extends StatelessWidget {
  const _ActionSheet({this.header, required this.actions});
  final Widget? header;
  final List<SheetAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        10,
        0,
        10,
        MediaQuery.paddingOf(context).bottom + 10,
      ),
      child: Glass(
        strong: true,
        radius: 34,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: c.textSecondary.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            if (header != null) ...[
              const SizedBox(height: 12),
              header!,
              const SizedBox(height: 10),
              Divider(height: 1, color: c.divider),
            ],
            const SizedBox(height: 4),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final a in actions)
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(context, a),
                        child: SizedBox(
                          height: 50,
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: c.divider,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                alignment: Alignment.center,
                                child: RippleIcon(
                                  a.icon,
                                  size: 19,
                                  color: a.destructive
                                      ? c.danger
                                      : c.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  a.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.bodyLarge?.copyWith(
                                    fontSize: 16,
                                    color: a.destructive
                                        ? c.danger
                                        : c.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
