import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/ripple_icons.dart';
import '../player/player_providers.dart';
import 'collection_screen.dart';
import 'data/collections.dart';
import 'data/song.dart';
import 'library_providers.dart';
import '../together/jam_providers.dart';
import '../together/pairing_providers.dart';
import '../together/remote_listening.dart';
import '../together/session_providers.dart';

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

/// iOS-style action sheet: a short rounded card that rises from the
/// bottom, exactly as tall as its content. Swipe it down or tap outside to
/// close. Built on Flutter's own bottom sheet with a solid, frosted-looking
/// panel (no live glass shader), so it opens and closes smoothly.
/// The sheet closes first, THEN the chosen action runs, so actions can
/// safely open dialogs, other sheets or screens.
Future<void> showActionSheet(
  BuildContext context, {
  Widget? header,
  String? title,
  String? message,
  Rect? from, // kept for callers; the sheet always rises from the bottom
  required List<SheetAction> actions,
}) async {
  HapticFeedback.mediumImpact();
  final chosen = await showModalBottomSheet<SheetAction>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 320),
      reverseDuration: Duration(milliseconds: 220),
    ),
    builder: (_) => _SheetPanel(
      child: _ActionSheet(
        header: header ?? (title == null ? null : _TitleHeader(title, message)),
        actions: actions,
      ),
    ),
  );
  chosen?.onTap();
}

/// The floating card the sheet's content sits on: inset from the screen
/// edges with big round corners (iOS 26), a drag handle on top, and at
/// most 80 % of the screen tall (longer lists scroll inside).
class _SheetPanel extends StatelessWidget {
  const _SheetPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottom = MediaQuery.paddingOf(context).bottom;
    // Solid colour mixed from the theme: looks like frosted glass over the
    // dimmed screen, costs nothing to draw.
    final panel = dark
        ? Color.alphaBlend(const Color(0x1FFFFFFF), c.background)
        : Color.alphaBlend(const Color(0xE6FFFFFF), c.background);
    return Padding(
      padding: EdgeInsets.fromLTRB(8, 0, 8, bottom > 0 ? bottom : 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(34),
            border: Border.all(color: c.glassEdge),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 30,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(
                  color: c.textPrimary.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- Song options ----------------

Future<void> showSongOptions(
  BuildContext context,
  WidgetRef ref,
  Song song, {
  List<SheetAction> extra = const [],
  Rect? from,
  VoidCallback? onSelect, // begins selecting, in a list that can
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
  // In someone else's Jam: songs go to the host's queue, never to yours.
  final remote = remoteListeningOf(ref.read(jamProvider));
  final remoteSync = remote?.sync;
  // Listen Together partner: songs go to the host's Up Next (once the
  // host's Ripple can take them).
  final together = ref.read(togetherProvider);
  final partnerSync = together != null && !together.link.isHost
      ? together.sync
      : null;
  final addToPartner = remote == null && (partnerSync?.canAdd ?? false);
  final hostFirst =
      (ref.read(pairingProvider).value?.partner.name ?? 'your partner')
          .split(' ')
          .first;

  return showActionSheet(
    context,
    header: _SongHeader(song: song),
    title: song.title,
    message: '${song.artist} · ${formatDuration(song.duration)}',
    from:
        from, // the ••• button grows the sheet; a long-pressed row slides it up
    actions: [
      if (remote != null)
        sheetAction(RippleIcons.jam, 'Add to Jam', () async {
          if (!remote.connected || remoteSync == null) {
            showToast(context, 'Still connecting to ${remote.host}…');
            return;
          }
          showToast(
            context,
            'Sending "${song.title}" to ${remote.host}…',
            icon: RippleIcons.jam,
          );
          final ok = await remoteSync.addToHostQueue(song);
          if (!ok && context.mounted) {
            showToast(context, 'Couldn\'t add it. Are you still connected?');
          }
        }),
      if (addToPartner)
        sheetAction(RippleIcons.upNext, 'Add to Up Next', () async {
          showToast(
            context,
            'Sending "${song.title}" to $hostFirst…',
            icon: RippleIcons.upNext,
          );
          final ok = await partnerSync!.addToHostQueue(song);
          if (!ok && context.mounted) {
            showToast(context, 'Couldn\'t add it. Are you still connected?');
          }
        }),
      if (remote == null && !addToPartner) ...[
        sheetAction(RippleIcons.upNext, 'Play next', () {
          handler.playNext(song);
          showToast(context, 'Playing next', icon: RippleIcons.upNext);
        }),
        sheetAction(RippleIcons.add, 'Add to queue', () {
          handler.addToQueue(song);
          showToast(context, 'Added to queue', icon: RippleIcons.add);
        }),
      ],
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
      if (onSelect != null)
        sheetAction(RippleIcons.select, 'Select songs', onSelect),
      if (album != null)
        sheetAction(
          RippleIcons.album,
          'Go to album',
          () => navigator.push(
            CollectionScreen.route(
              coverSongId: album.songs.first.id,
              title: album.title,
              subtitle: '${album.artist} · ${songCount(album.songs.length)}',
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
              subtitle: 'Artist · ${songCount(artist.songs.length)}',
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

Future<void> showAddToPlaylist(
  BuildContext context,
  WidgetRef ref,
  Song song,
) => showAddSongsToPlaylist(context, ref, [song]);

/// Asks for the playlist, and adds [songs] to it. [onAdded] runs once
/// that's done (not when you close the sheet).
Future<void> showAddSongsToPlaylist(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs, {
  VoidCallback? onAdded,
}) {
  final db = ref.read(databaseProvider);
  final playlists = ref.read(playlistsProvider).value ?? const <Playlist>[];
  final n = songs.length;
  final title = n == 1 ? 'Add to playlist' : 'Add $n songs to a playlist';
  return showActionSheet(
    context,
    title: title,
    header: Text(title, style: Theme.of(context).textTheme.titleMedium),
    actions: [
      sheetAction(
        RippleIcons.add,
        'New playlist…',
        () => createPlaylistFlow(
          context,
          ref,
          addSongs: songs,
          onCreated: onAdded,
        ),
      ),
      for (final p in playlists)
        sheetAction(RippleIcons.lyrics, p.name, () async {
          final added = await db.addAllToPlaylist(p.id, [
            for (final s in songs) s.id,
          ]);
          onAdded?.call();
          if (context.mounted) {
            showToast(
              context,
              addedMessage(p.name, added, n),
              icon: added > 0 ? RippleIcons.check : RippleIcons.playlistAdd,
            );
          }
        }),
    ],
  );
}

/// "Added 3 songs to Rainy days, 2 were already there"
String addedMessage(String playlist, int added, int of) {
  final already = of - added;
  if (of == 1) {
    return added == 1 ? 'Added to $playlist' : 'Already in $playlist';
  }
  if (added == 0) return 'All $of are already in $playlist';
  final done = 'Added ${songCount(added)} to $playlist';
  if (already == 0) return done;
  return '$done, $already ${already == 1 ? 'was' : 'were'} already there';
}

/// Ask for a name, create the playlist, optionally with its first songs.
Future<void> createPlaylistFlow(
  BuildContext context,
  WidgetRef ref, {
  List<Song> addSongs = const [],
  VoidCallback? onCreated,
}) async {
  final db = ref.read(databaseProvider);
  final name = await askName(context, title: 'New playlist', action: 'Create');
  if (name == null || name.isEmpty) return;
  await db.createPlaylistWith(name, [for (final s in addSongs) s.id]);
  onCreated?.call();
  if (context.mounted) {
    showToast(context, switch (addSongs.length) {
      0 => 'Created $name',
      1 => 'Added to $name',
      final n => 'Created $name with $n songs',
    });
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
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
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
