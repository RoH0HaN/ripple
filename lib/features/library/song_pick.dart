import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/database_provider.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../player/player_providers.dart';
import '../together/jam_providers.dart';
import '../together/session_providers.dart';
import 'data/song.dart';
import 'library_providers.dart';
import 'song_options_sheet.dart';

/// The songs you're selecting, by id, in the order you tapped them.
/// null = you're not selecting. Each screen with songs has its own.
class SongPick extends ValueNotifier<Set<int>?> {
  SongPick() : super(null);

  bool get on => value != null;

  /// When selecting began or ended: the rows on screen then slide over for
  /// their ticks, but rows that scroll in later don't.
  DateTime _changed = DateTime(2000);
  bool get justChanged =>
      DateTime.now().difference(_changed) < const Duration(milliseconds: 350);

  void start(int id) {
    _changed = DateTime.now();
    value = {id};
  }

  void stop() {
    if (!on) return;
    _changed = DateTime.now();
    value = null;
  }

  void toggle(int id) {
    final now = value;
    if (now == null) return;
    value = now.contains(id) ? ({...now}..remove(id)) : {...now, id};
  }

  /// Are all of these selected?
  bool hasAll(Iterable<int> ids) =>
      ids.isNotEmpty && (value?.containsAll(ids) ?? false);

  /// Adds all of these, or takes them out if they were all in. Songs from
  /// another search stay selected.
  void toggleAll(Iterable<int> ids) {
    final now = value;
    if (now == null) return;
    value = hasAll(ids) ? ({...now}..removeAll(ids)) : {...now, ...ids};
  }
}

/// For the song lists of the library itself.
final libraryPickProvider = Provider<SongPick>((ref) {
  final pick = SongPick();
  ref.onDispose(pick.dispose);
  return pick;
});

/// The round tick in front of a song while you're selecting. [picked]: null
/// = not selecting (it's on its way out).
class PickTick extends StatelessWidget {
  const PickTick({super.key, required this.picked, required this.slide});
  final bool? picked;
  final bool slide; // comes in from nothing, instead of just being there

  static const _width = 36.0; // with the space beside it

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final end = picked == null ? 0.0 : 1.0;
    final on = picked ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: slide ? 1 - end : end, end: end),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, t, tick) => ClipRect(
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: t.clamp(0.0, 1.0),
          child: tick,
        ),
      ),
      child: SizedBox(
        width: _width,
        child: Align(
          alignment: Alignment.centerLeft,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? c.accent : c.accent.withValues(alpha: 0),
              border: Border.all(
                width: 1.6,
                color: on ? c.accent : c.textPrimary.withValues(alpha: 0.45),
              ),
            ),
            child: on
                ? Icon(RippleIcons.check, size: 16, color: c.background)
                : null,
          ),
        ),
      ),
    );
  }
}

/// What makes room for the [PickPanel]: it slides down out of the screen
/// while you're selecting.
class PickAway extends StatelessWidget {
  const PickAway({super.key, required this.pick, required this.child});
  final SongPick pick;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: pick,
    child: child,
    builder: (context, ids, child) => IgnorePointer(
      ignoring: ids != null,
      child: AnimatedSlide(
        offset: ids == null ? Offset.zero : const Offset(0, 2.2),
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        child: ExcludeSemantics(excluding: ids != null, child: child!),
      ),
    ),
  );
}

/// The bar at the bottom while you're selecting: how many, All, Cancel, and
/// what to do with them.
class PickPanel extends ConsumerStatefulWidget {
  const PickPanel({
    super.key,
    required this.pick,
    required this.listed,
    this.onRemove,
  });

  static const height = 124.0;

  final SongPick pick;

  /// The songs in the list now, for "All".
  final List<Song> Function(WidgetRef ref) listed;

  /// Playlists: takes these songs out of it.
  final Future<void> Function(Set<int> songIds)? onRemove;

  @override
  ConsumerState<PickPanel> createState() => _PickPanelState();
}

class _PickPanelState extends ConsumerState<PickPanel>
    with SingleTickerProviderStateMixin {
  late final _up = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    reverseDuration: const Duration(milliseconds: 240),
  );
  late final _curve = CurvedAnimation(
    parent: _up,
    curve: Curves.easeOutQuint,
    reverseCurve: Curves.easeInCubic,
  );
  Set<int> _ids = const {}; // still shown while it slides away
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.pick.addListener(_changed);
    _up.addStatusListener((status) {
      if (status.isDismissed && mounted) setState(() {}); // gone: not drawn
    });
  }

  @override
  void dispose() {
    widget.pick.removeListener(_changed);
    _curve.dispose();
    _up.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final ids = widget.pick.value;
    setState(() => _ids = ids ?? _ids);
    if (ids == null) {
      _up.reverse();
    } else {
      _up.forward();
    }
  }

  /// One at a time, and never an unhandled error.
  Future<void> _run(Future<void> Function(List<Song> songs) job) async {
    if (_busy) return;
    final byId = ref.read(songsByIdProvider);
    final songs = [for (final id in _ids) ?byId[id]];
    if (songs.isEmpty) return;
    _busy = true;
    try {
      await job(songs);
    } catch (e) {
      debugPrint('Select: $e');
      if (mounted) {
        showToast(context, 'That didn\'t work', icon: RippleIcons.error);
      }
    } finally {
      _busy = false;
    }
  }

  void _done(String message, RippleIconData icon) {
    widget.pick.stop();
    if (mounted) showToast(context, message, icon: icon);
  }

  Future<void> _toPlaylist(List<Song> songs) =>
      showAddSongsToPlaylist(context, ref, songs, onAdded: widget.pick.stop);

  Future<void> _favourite(List<Song> songs, {required bool remove}) async {
    final ids = [for (final s in songs) s.id];
    final db = ref.read(databaseProvider);
    if (!remove) {
      await db.addFavourites(ids);
      _done('Added ${songCount(ids.length)} to favourites', RippleIcons.heart);
      return;
    }
    if (ids.length > 1) {
      final ok = await confirm(
        context,
        title: 'Remove ${ids.length} favourites?',
        message: 'The songs stay on your phone.',
        action: 'Remove',
      );
      if (!ok) return;
    }
    await db.removeFavourites(ids);
    _done('Removed from favourites', RippleIcons.heart);
  }

  Future<void> _playNext(List<Song> songs) async {
    await ref.read(audioHandlerProvider).playAllNext(songs);
    _done('Playing ${songCount(songs.length)} next', RippleIcons.upNext);
  }

  Future<void> _queue(List<Song> songs) async {
    await ref.read(audioHandlerProvider).addAllToQueue(songs);
    _done('Added ${songCount(songs.length)} to the queue', RippleIcons.add);
  }

  Future<void> _remove(List<Song> songs) async {
    final n = songs.length;
    if (n > 1) {
      final ok = await confirm(
        context,
        title: 'Remove $n songs from this playlist?',
        message: 'They stay on your phone.',
        action: 'Remove',
      );
      if (!ok) return;
    }
    await widget.onRemove!({for (final s in songs) s.id});
    _done('Removed ${songCount(n)}', RippleIcons.remove);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.pick.on && _up.isDismissed) return const SizedBox.shrink();
    final c = context.colors;
    final listed = [for (final s in widget.listed(ref)) s.id];
    final allIn = widget.pick.hasAll(listed);
    final favourites = {...?ref.watch(favouriteIdsProvider).value};
    final loved = _ids.isNotEmpty && favourites.containsAll(_ids);
    // Songs for a shared queue go one by one, from a song's own menu.
    final shared =
        ref.watch(togetherProvider) != null || ref.watch(jamProvider) != null;
    final any = _ids.isNotEmpty;

    Widget action(
      RippleIconData icon,
      String label,
      Future<void> Function(List<Song> songs) job, {
      bool destructive = false,
    }) => Expanded(
      child: _PanelButton(
        onTap: any ? () => _run(job) : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: destructive ? c.danger : c.textPrimary),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: destructive ? c.danger : c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    Widget word(String text, VoidCallback onTap) => _PanelButton(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: c.accent,
            ),
          ),
        ),
      ),
    );

    return IgnorePointer(
      ignoring: !widget.pick.on,
      child: AnimatedBuilder(
        animation: _curve,
        // (Moved, never faded: a fade switches the glass blur off.)
        builder: (context, child) => FractionalTranslation(
          translation: Offset(0, (1 - _curve.value) * 1.6),
          child: child,
        ),
        child: Glass(
          strong: true,
          radius: 32,
          child: SizedBox(
            height: PickPanel.height,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Column(
                children: [
                  SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              any ? '${_ids.length} selected' : 'Select songs',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (listed.isNotEmpty)
                          word(allIn ? 'None' : 'All', () {
                            HapticFeedback.selectionClick();
                            widget.pick.toggleAll(listed);
                          }),
                        word('Cancel', widget.pick.stop),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        action(
                          RippleIcons.playlistAdd,
                          'Playlist',
                          _toPlaylist,
                        ),
                        action(
                          loved ? RippleIcons.heartFilled : RippleIcons.heart,
                          loved ? 'Unfavourite' : 'Favourite',
                          (songs) => _favourite(songs, remove: loved),
                        ),
                        if (!shared) ...[
                          action(RippleIcons.upNext, 'Play next', _playNext),
                          action(RippleIcons.add, 'Queue', _queue),
                        ],
                        if (widget.onRemove != null)
                          action(
                            RippleIcons.remove,
                            'Remove',
                            _remove,
                            destructive: true,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dims under your finger; pale when there's nothing to do ([onTap] null).
class _PanelButton extends StatefulWidget {
  const _PanelButton({required this.onTap, required this.child});
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_PanelButton> createState() => _PanelButtonState();
}

class _PanelButtonState extends State<_PanelButton> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: widget.onTap != null,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedOpacity(
        opacity: widget.onTap == null ? 0.35 : (_down ? 0.5 : 1),
        duration: const Duration(milliseconds: 120),
        child: widget.child,
      ),
    ),
  );
}
