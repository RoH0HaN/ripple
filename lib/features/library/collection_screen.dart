import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/format.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/utils/alphabet.dart'
    show foldText, indexLetters, letterOf, runsAToZ, sortKey;
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/search_field.dart';
import '../home/home_shell.dart' show ShellMetrics;
import '../player/glow_providers.dart';
import '../player/mini_player.dart';
import '../player/player_providers.dart';
import 'data/song.dart';
import 'library_screen.dart';
import 'scroll_handle.dart';
import 'song_pick.dart';
import 'song_options_sheet.dart';

/// Album / artist / folder / playlist page: big cover, Play + Shuffle,
/// track list, and a search that looks inside it.
class CollectionScreen extends ConsumerStatefulWidget {
  const CollectionScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.songs,
    this.round = false,
    this.topAction,
    this.extraActions,
    this.coverSongId,
    this.numbered = false,
    this.cover,
    this.below,
    this.onRemove,
  });

  /// Draws the big cover at a size (null = the cover of [coverSongId]).
  final Widget Function(double size)? cover;

  /// Playlists: takes the songs you selected out of it.
  final Future<void> Function(Set<int> songIds)? onRemove;

  /// Shown under Play and Shuffle.
  final Widget? below;

  final int? coverSongId;
  final String title;
  final String subtitle;
  final List<Song> songs;
  final bool round;

  /// Albums: numbered rows without covers (design).
  final bool numbered;

  /// Optional button top-right (playlists use it for ⋯).
  final Widget? topAction;

  /// Extra long-press actions for the song at an index (e.g. "Remove from playlist").
  final List<SheetAction> Function(int index)? extraActions;

  static Route<void> route({
    required String title,
    required String subtitle,
    required List<Song> songs,
    int? coverSongId,
    bool round = false,
    bool numbered = false,
  }) => CupertinoPageRoute(
    builder: (_) => CollectionScreen(
      coverSongId: coverSongId,
      title: title,
      subtitle: subtitle,
      songs: songs,
      round: round,
      numbered: numbered,
    ),
  );

  @override
  ConsumerState<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends ConsumerState<CollectionScreen> {
  final _scroll = ScrollController();
  final _query = TextEditingController();
  bool _searching = false;

  final _pick = SongPick();
  bool _picking = false;

  final _listKey = GlobalKey(); // the songs, under the cover and buttons

  /// How far down the page you are, for the scroll handle.
  final _spot = ValueNotifier<ScrollSpot>((at: 0, show: false));

  // Is this list A–Z? Worked out once per list, when you hold the handle.
  List<Song>? _checked;
  bool _aToZ = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_findSpot);
    _pick.addListener(_onPick);
  }

  void _onPick() {
    if (_pick.on != _picking) setState(() => _picking = _pick.on);
  }

  void _findSpot() {
    if (!mounted) return;
    final spot = spotOf(_scroll);
    if (spot != null) _spot.value = spot;
  }

  void _dragTo(double at) {
    if (_scroll.positions.length != 1) return;
    _scroll.jumpTo(at * _scroll.position.maxScrollExtent);
  }

  /// For the bubble beside the handle: the letter of the first song on
  /// screen, or its place in lists with an order of their own (playlists).
  HandleLabel _whereAmI(List<int> shown) {
    final list = _listKey.currentContext?.findRenderObject();
    if (shown.isEmpty ||
        _scroll.positions.length != 1 ||
        list is! RenderSliver ||
        !list.attached) {
      return (text: '', tick: false);
    }
    final songs = widget.songs;
    if (!identical(_checked, songs)) {
      _checked = songs;
      _aToZ = runsAToZ(songs.map((s) => s.title));
    }
    final past =
        _scroll.position.pixels +
        MediaQuery.paddingOf(context).top +
        8 -
        list.constraints.precedingScrollExtent;
    final row = (past / _rowHeight + 0.5).floor().clamp(0, shown.length - 1);
    if (!_aToZ) return (text: '${row + 1} of ${shown.length}', tick: false);
    final title = songs[shown[row]].title;
    return (text: indexLetters[letterOf(sortKey(title))], tick: true);
  }

  double get _rowHeight => widget.numbered ? numberedRowHeight : songRowHeight;

  @override
  void dispose() {
    _scroll.dispose();
    _spot.dispose();
    _pick.dispose();
    _query.dispose();
    super.dispose();
  }

  void _search(bool on) {
    setState(() => _searching = on);
    if (on) {
      // Results sit right under the field.
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else {
      _query.clear();
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  /// The songs to show, by their place in the whole list.
  List<int> _shown(List<Song> songs) {
    final q = _searching ? foldText(_query.text).trim() : '';
    return [
      for (final (i, s) in songs.indexed)
        if (q.isEmpty ||
            foldText(s.title).contains(q) ||
            foldText(s.artist).contains(q) ||
            foldText(s.album).contains(q))
          i,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final songs = widget.songs;
    final title = widget.title;
    final numbered = widget.numbered;
    final extraActions = widget.extraActions;
    final handler = ref.read(audioHandlerProvider);
    final top = MediaQuery.paddingOf(context).top;
    final shown = _shown(songs);
    final query = _searching ? _query.text.trim() : '';
    final handle = shown.length >= ScrollHandle.fromSongs;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return PopScope(
      // Back stops selecting first, then closes the search.
      canPop: !_searching && !_picking,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_picking) {
          _pick.stop();
        } else if (_searching) {
          _search(false);
        }
      },
      child: Scaffold(
        body: GlowBackground(
          glows: ref.watch(
            coverGlowsProvider((
              id: widget.coverSongId ?? (songs.isEmpty ? null : songs.first.id),
              title: title,
            )),
          ),
          child: WithMiniPlayer(
            pick: _pick,
            panel: PickPanel(
              pick: _pick,
              listed: (_) => [for (final i in shown) songs[i]],
              onRemove: widget.onRemove,
            ),
            // No SafeArea: the page scrolls under the status bar and fades
            // there.
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Fires when the page's size changes without scrolling.
                NotificationListener<ScrollMetricsNotification>(
                  onNotification: (n) {
                    if (n.metrics.axis == Axis.vertical) _findSpot();
                    return false;
                  },
                  child: CustomScrollView(
                    controller: _scroll,
                    primary: false,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(20, top + 8, 20, 12),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            children: [
                              _topBar(c, songs),
                              // The cover and buttons fold away for the search.
                              AnimatedCrossFade(
                                duration: const Duration(milliseconds: 280),
                                sizeCurve: Curves.easeOutCubic,
                                crossFadeState: _searching
                                    ? CrossFadeState.showSecond
                                    : CrossFadeState.showFirst,
                                firstChild: _hero(context),
                                secondChild: Padding(
                                  padding: const EdgeInsets.only(
                                    top: 14,
                                    left: 4,
                                  ),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: Text(
                                      query.isEmpty
                                          ? 'In $title'
                                          : '${shown.length} of ${songCount(songs.length)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: c.textPrimary.withValues(
                                          alpha: 0.7,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (query.isNotEmpty && shown.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
                            child: Column(
                              children: [
                                RippleIcon(
                                  RippleIcons.search,
                                  size: 34,
                                  color: c.textPrimary.withValues(alpha: 0.35),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Nothing for "$query" in here',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      SliverPadding(
                        key: _listKey,
                        // The handle gets a little room beside the song times.
                        padding: EdgeInsets.fromLTRB(
                          20,
                          4,
                          handle ? ScrollHandle.width : 20,
                          bottom + (_picking ? PickPanel.height + 40 : 120),
                        ),
                        sliver: SliverFixedExtentList.builder(
                          // No measuring: a jump far down a long list is instant.
                          itemExtent: _rowHeight,
                          itemCount: shown.length,
                          itemBuilder: (context, row) {
                            final i = shown[row]; // its place in the whole list
                            final tile = SongTile(
                              song: songs[i],
                              number: numbered ? i + 1 : null,
                              highlight: query,
                              pick: _pick,
                              // Plays on through the whole list from there, also
                              // when you found it by searching.
                              onTap: () => handler.playSongs(songs, i),
                              onLongPress: () => showSongOptions(
                                context,
                                ref,
                                songs[i],
                                extra: extraActions?.call(i) ?? const [],
                                onSelect: () => _pick.start(songs[i].id),
                              ),
                            );
                            if (!numbered) return tile;
                            // Album rows have a thin line between them (design).
                            return DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: c.textPrimary.withValues(
                                      alpha: 0.08,
                                    ),
                                  ),
                                ),
                              ),
                              child: tile,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                if (handle)
                  Positioned(
                    top: top + 12,
                    right: 0,
                    width: ScrollHandle.width,
                    // Clear of the mini-player, or the bar for selecting.
                    bottom:
                        bottom +
                        28 +
                        (_picking
                            ? PickPanel.height
                            : ShellMetrics.miniPlayerHeight),
                    child: RepaintBoundary(
                      child: ScrollHandle(
                        spot: _spot,
                        onDrag: _dragTo,
                        label: () => _whereAmI(shown),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Back, search and ⋯; the search button opens out into the field.
  Widget _topBar(RippleColors c, List<Song> songs) {
    Widget round(RippleIconData icon, VoidCallback onTap, String label) =>
        GlassTapButton(
          onTap: onTap,
          width: 44,
          height: 44,
          semanticLabel: label,
          child: Center(
            child: RippleIcon(icon, size: 20, color: c.textPrimary),
          ),
        );

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: child.key == const ValueKey('field')
            ? ScaleTransition(
                scale: Tween(begin: 0.8, end: 1.0).animate(a),
                alignment: Alignment.centerRight, // out of the button
                child: child,
              )
            : child,
      ),
      child: _searching
          ? Row(
              key: const ValueKey('field'),
              children: [
                Expanded(
                  child: RippleSearchField(
                    controller: _query,
                    onChanged: (_) => setState(() {}),
                    hint: 'Search ${songCount(songs.length)}',
                    autofocus: true,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _search(false),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: c.accent,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : Row(
              key: const ValueKey('buttons'),
              children: [
                round(
                  RippleIcons.back,
                  () => Navigator.of(context).pop(),
                  'Back',
                ),
                const Spacer(),
                if (songs.length > 5)
                  round(RippleIcons.search, () => _search(true), 'Search'),
                if (widget.topAction != null) ...[
                  const SizedBox(width: 10),
                  widget.topAction!,
                ],
              ],
            ),
    );
  }

  /// The big cover, title, and Play / Shuffle.
  Widget _hero(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final handler = ref.read(audioHandlerProvider);
    final songs = widget.songs;
    final size = math.min(MediaQuery.sizeOf(context).width * 0.56, 220.0);
    final radius = widget.round ? size / 2 : 28.0;
    return SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          const SizedBox(height: 14),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 50,
                  offset: Offset(0, 26),
                ),
              ],
            ),
            child:
                widget.cover?.call(size) ??
                ArtworkImage(
                  songId: widget.coverSongId,
                  seed: widget.title,
                  size: size,
                  radius: radius,
                ),
          ),
          const SizedBox(height: 20),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            widget.subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: c.textPrimary.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: CollectionPill(
                  icon: RippleIcons.play,
                  label: 'Play',
                  solid: true,
                  onTap: () => handler.playSongs(songs, 0, whole: true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: CollectionPill(
                  icon: RippleIcons.shuffle,
                  label: 'Shuffle',
                  onTap: () => handler.playShuffled(songs),
                ),
              ),
            ],
          ),
          ?widget.below,
        ],
      ),
    );
  }
}

/// Play / Shuffle and the like: a wide round button.
class CollectionPill extends StatelessWidget {
  const CollectionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.solid = false,
  });
  final RippleIconData icon;
  final String label;
  final VoidCallback onTap;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.titleMedium;
    final content = SizedBox(
      height: 50,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          RippleIcon(icon, size: 22, color: solid ? c.onSolid : c.textPrimary),
          const SizedBox(width: 6),
          Text(
            label,
            style: style?.copyWith(color: solid ? c.onSolid : c.textPrimary),
          ),
        ],
      ),
    );

    return GestureDetector(
      onTap: onTap,
      child: solid
          ? DecoratedBox(
              decoration: ShapeDecoration(
                color: c.solid,
                shape: const StadiumBorder(),
              ),
              child: content,
            )
          : Glass(radius: 25, child: content),
    );
  }
}
