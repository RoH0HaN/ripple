import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassModalSheet, GlassSheetDetent;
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

/// iOS 26 sheet (the library's GlassModalSheet, like the Mail "New
/// Message" sheet): a short liquid glass card that rises from the bottom,
/// exactly as tall as its content. Swipe it down or tap outside to close.
/// With [from] (a button's rect) it grows out of that button instead.
/// The sheet closes first, THEN the chosen action runs, so actions can
/// safely open dialogs, other sheets or screens.
Future<void> showActionSheet(
  BuildContext context, {
  Widget? header,
  String? title,
  String? message,
  Rect? from,
  required List<SheetAction> actions,
}) async {
  HapticFeedback.mediumImpact();
  final chosen = await GlassModalSheet.show<SheetAction>(
    context: context,
    useRootNavigator: true,
    detents: const {GlassSheetDetent.fitted},
    morphFromRect: from,
    settings: frostedGlass(context, strong: true),
    builder: (sheet) => _ActionSheet(
      header: header ?? (title == null ? null : _TitleHeader(title, message)),
      actions: actions,
    ),
  );
  chosen?.onTap();
}

// ---------------- Song options ----------------

Future<void> showSongOptions(
  BuildContext context,
  WidgetRef ref,
  Song song, {
  List<SheetAction> extra = const [],
  Rect? from,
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
    title: song.title,
    message: '${song.artist} · ${formatDuration(song.duration)}',
    from:
        from, // the ••• button grows the sheet; a long-pressed row slides it up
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
    title: 'Add to playlist',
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

class _TitleHeader extends StatelessWidget {
  const _TitleHeader(this.title, this.message);
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: t.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (message != null)
          Text(
            message!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodyMedium?.copyWith(color: context.colors.textSecondary),
          ),
      ],
    );
  }
}

/// What's inside the sheet: a header, then the actions as an iOS grouped
/// list (one rounded block, thin lines between rows).
class _ActionSheet extends StatelessWidget {
  const _ActionSheet({this.header, required this.actions});
  final Widget? header;
  final List<SheetAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final group = dark ? const Color(0x14FFFFFF) : const Color(0x80FFFFFF);
    final line = c.textPrimary.withValues(alpha: 0.08);
    return Padding(
      // Top: room for the sheet's drag handle.
      padding: EdgeInsets.fromLTRB(
        16,
        26,
        16,
        MediaQuery.paddingOf(context).bottom + 14,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: header!,
            ),
          Flexible(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: ColoredBox(
                color: group,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 54),
                            child: Container(height: 0.6, color: line),
                          ),
                        _ActionRow(
                          action: actions[i],
                          onTap: () => Navigator.pop(context, actions[i]),
                          textStyle: t.bodyLarge,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatefulWidget {
  const _ActionRow({
    required this.action,
    required this.onTap,
    required this.textStyle,
  });
  final SheetAction action;
  final VoidCallback onTap;
  final TextStyle? textStyle;

  @override
  State<_ActionRow> createState() => _ActionRowState();
}

class _ActionRowState extends State<_ActionRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = widget.action;
    final color = a.destructive ? c.danger : c.textPrimary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      // iOS rows just light up while pressed.
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        color: _down
            ? c.textPrimary.withValues(alpha: 0.08)
            : Colors.transparent,
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Icon(
                a.icon,
                size: 21,
                color: a.destructive ? c.danger : c.accent,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: widget.textStyle?.copyWith(fontSize: 16, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
