import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/format.dart';
import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import 'collection_screen.dart';
import 'library_providers.dart';
import 'song_options_sheet.dart';

/// A playlist: live from the database, shown with the collection layout.
class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen({super.key, required this.playlistId});
  final int playlistId;

  static Route<void> route(int id) =>
      CupertinoPageRoute(builder: (_) => PlaylistScreen(playlistId: id));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlist = (ref.watch(playlistsProvider).value ?? const <Playlist>[])
        .where((p) => p.id == playlistId)
        .firstOrNull;
    if (playlist == null) return const Scaffold(); // just deleted

    final entries =
        ref.watch(playlistEntriesProvider(playlistId)).value ??
        const <PlaylistEntry>[];
    final byId = ref.watch(songsByIdProvider);
    // Skip songs that have been deleted from the phone since.
    final rows = [
      for (final e in entries)
        if (byId[e.songId] case final song?) (entry: e, song: song),
    ];

    // Still saved, but the file isn't there now: deleted, hidden, or on a
    // memory card that's out. It comes back by itself.
    final missing = byId.isEmpty ? 0 : entries.length - rows.length;

    return CollectionScreen(
      coverSongId: rows.isEmpty ? null : rows.first.song.id,
      title: playlist.name,
      subtitle:
          'Playlist · ${songCount(rows.length)}'
          '${missing > 0 ? ' · $missing not found' : ''}',
      songs: [for (final r in rows) r.song],
      topAction: GestureDetector(
        onTap: () => _showMenu(context, ref, playlist),
        child: Glass(
          radius: 22,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: RippleIcon(
                RippleIcons.more,
                size: 20,
                color: context.colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
      onRemove: (songIds) => ref.read(databaseProvider).removePlaylistEntries([
        for (final r in rows)
          if (songIds.contains(r.song.id)) r.entry.id,
      ]),
      extraActions: (i) => [
        sheetAction(
          RippleIcons.remove,
          'Remove from this playlist',
          () =>
              ref.read(databaseProvider).removePlaylistEntry(rows[i].entry.id),
          destructive: true,
        ),
      ],
    );
  }

  void _showMenu(BuildContext context, WidgetRef ref, Playlist playlist) {
    final db = ref.read(databaseProvider);
    showActionSheet(
      context,
      title: playlist.name,
      header: Text(
        playlist.name,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      actions: [
        sheetAction(RippleIcons.edit, 'Rename', () async {
          final name = await askName(
            context,
            title: 'Rename playlist',
            initial: playlist.name,
          );
          if (name != null && name.isNotEmpty) {
            await db.renamePlaylist(playlist.id, name);
          }
        }),
        sheetAction(RippleIcons.delete, 'Delete playlist', () async {
          final ok = await confirm(
            context,
            title: 'Delete "${playlist.name}"?',
            message: 'The songs stay on your phone.',
          );
          if (!ok) return;
          if (context.mounted) Navigator.of(context).pop();
          await db.deletePlaylist(playlist.id);
        }, destructive: true),
      ],
    );
  }
}
