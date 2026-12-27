import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, MethodChannel, SystemNavigator;
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../player/equalizer.dart';
import '../../core/notifications/invite_notifications.dart';
import '../../core/database/database_provider.dart';
import '../../core/push/push.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/update/update_screen.dart';
import '../../core/update/updater.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_waves.dart';
import '../../core/widgets/surfaces.dart';
import '../library/data/media_store_source.dart';
import '../library/data/song.dart';
import '../library/library_providers.dart';
import '../library/library_screen.dart';
import '../library/song_keeper.dart';
import '../library/song_pick.dart';
import '../mix/habits.dart';
import '../player/glow_providers.dart';
import '../player/mini_player.dart';
import '../player/player_providers.dart';
import '../premium/premium_api.dart';
import '../settings/settings_provider.dart';
import '../settings/settings_screen.dart';
import '../auth/auth_providers.dart';
import '../together/data/ice_servers.dart' show prepareRelay;
import '../together/data/peer_link.dart' show LinkStatus;
import '../together/jam_providers.dart';
import '../together/pairing_providers.dart';
import '../together/session_providers.dart';
import '../together/together_screen.dart';
import '../together/session_ui.dart';

/// Where the floating bars sit, measured from the bottom of the screen.
/// Pages use these to leave room at the end of their lists.
class ShellMetrics {
  ShellMetrics._();
  static const tabBarHeight = 62.0;
  static const miniPlayerHeight = 54.0;
  static const gap = 14.0;

  static double tabBarBottom(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + 12;

  static double miniPlayerBottom(BuildContext context) =>
      tabBarBottom(context) + tabBarHeight + gap;

  /// Empty space a list needs at its end so the last row clears both bars.
  static double listEndPadding(BuildContext context) =>
      miniPlayerBottom(context) + miniPlayerHeight + 24;
}

/// The main screen: three tabs (Library, Together, Settings),
/// the floating mini-player and the glass tab bar.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _tab = 0;
  Object? _notifiedFor; // the invite we already showed a notification for
  bool _toldUpdate = false; // the "update available" toast, once per launch
  bool _asking = false; // "Add to the Jam?" is open
  bool _joining = false; // answering an invite: nothing may get in the way
  bool _updateOpen = false; // the update screen is open
  DateTime _checkedUpdates = DateTime.now();
  late final AppLifecycleListener _lifecycle;

  /// iOS 26: scrolling down shrinks the tab bar to the selected tab's
  /// circle (the mini-player slides in next to it); scrolling up or
  /// tapping the circle brings it back.
  final _minimize = GlassTabBarMinimizeController(
    behavior: GlassBarMinimizeBehavior.onScrollDown,
  );

  void _select(int i) {
    if (i != _tab) HapticFeedback.selectionClick();
    // Opening Settings: show up-to-date Premium (it can change on the
    // partner's side, or run out).
    if (i == 2 && i != _tab) ref.invalidate(premiumStatusProvider);
    if (i == 1) _prepareTogether();
    if (i != 0) _pick.stop(); // the bar for selecting belongs to the library
    setState(() => _tab = i);
    _minimize.expand(); // you just tapped a tab: show them all
  }

  /// Linked with someone, and long-distance mode is on: get what connecting
  /// needs ready, so Start and Join are quicker.
  void _prepareTogether() {
    if (ref.read(pairingProvider).value == null) return;
    if (ref.read(settingsProvider).longDistance) prepareRelay();
  }

  DateTime _checkedSongs = DateTime.now();

  /// Back in Ripple: were songs added or removed meanwhile? Asks Android's
  /// own list in the background, and only touches the library when something
  /// really changed. (A fresh start reads it anyway.)
  Future<void> _lookForNewSongs() async {
    final now = DateTime.now();
    if (now.difference(_checkedSongs) < const Duration(seconds: 10)) return;
    // Not loaded yet, or not allowed to read the music.
    final before = ref.read(songsProvider).value;
    if (before == null ||
        ref.read(mediaAccessProvider).value != MediaAccess.granted) {
      return;
    }
    _checkedSongs = now;
    try {
      final hideShort = ref.read(settingsProvider).hideShortAudio;
      final found = await MediaStoreSource.querySongs(
        minDuration: hideShort ? const Duration(seconds: 30) : Duration.zero,
      );
      if (!mounted) return;
      // Changed while asking (a rescan, or the short audio switch): that's
      // newer than this.
      if (!identical(ref.read(songsProvider).value, before) ||
          ref.read(songsProvider).isLoading ||
          sameSongs(found, before)) {
        return;
      }
      debugPrint(
        'Library: changed while away (${before.length} → ${found.length})',
      );
      ref.invalidate(songsProvider);
    } catch (e) {
      debugPrint('Library: looking for new songs failed: $e');
    }
  }

  DateTime? _backAt; // back was pressed once on the Library

  /// Back, with nothing open on top: first the Library (selecting stops and
  /// its search closes first), and there a second press within 3 seconds
  /// leaves. Leaving is like the Home button: the music, a session or a Jam
  /// carry on, and Ripple is just as you left it when you come back.
  void _back() {
    if (_tab != 0) {
      _select(0);
      return;
    }
    if (_pick.on) {
      _pick.stop();
      return;
    }
    if (ref.read(searchQueryProvider).isNotEmpty) {
      ref.read(searchQueryProvider.notifier).set('');
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    final now = DateTime.now();
    final last = _backAt;
    if (last == null || now.difference(last) > const Duration(seconds: 3)) {
      _backAt = now;
      showToast(
        context,
        'Press back again to leave Ripple',
        icon: RippleIcons.back,
      );
      return;
    }
    _backAt = null;
    _stepAside();
  }

  static const _android = MethodChannel('ripple/media');

  Future<void> _stepAside() async {
    try {
      if (await _android.invokeMethod<bool>('toBackground') ?? false) return;
    } catch (e) {
      debugPrint('Home: stepping aside failed: $e');
    }
    await SystemNavigator.pop(); // the usual way out
  }

  /// Listening along, and the music was stopped on this phone only.
  void _onStoppedHere() {
    if (!mounted || !_player.stoppedHere.value) return;
    showToast(
      context,
      'Paused on this phone. Press play to join back in.',
      icon: RippleIcons.pause,
    );
  }

  late final _player = ref.read(audioHandlerProvider);
  late final _pick = ref.read(libraryPickProvider);

  @override
  void initState() {
    super.initState();
    _player.stoppedHere.addListener(_onStoppedHere);
    InviteNotifications.onAction = _onInviteAction;
    // "Riya joined the Jam", "Riya added …"
    SessionUi.toast = (text) {
      if (mounted) showToast(context, text, icon: RippleIcons.jam);
    };
    SessionUi.ask = (title, message, action) async {
      // One question at a time (a quick second tap on a song).
      if (!mounted || _asking) return false;
      _asking = true;
      try {
        return await confirm(
          context,
          title: title,
          message: message,
          action: action,
          destructive: false,
        );
      } finally {
        _asking = false;
      }
    };
    // A music app stays open for days, so opening it again looks for an
    // update too, at most every 6 hours.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _lookForNewSongs();
        final now = DateTime.now();
        if (now.difference(_checkedUpdates) < const Duration(hours: 6)) return;
        if (ref.read(updaterProvider).busy) return;
        _checkedUpdates = now;
        ref.invalidate(updateCheckProvider);
      },
    );
    // Put back the saved equalizer as soon as the app starts.
    ref.read(equalizerProvider);
    // Starts noticing what you like, for your mix (it only watches).
    ref.read(habitsProvider);
    // Keeps playlists and favourites with the right songs.
    final keeper = ref.read(songKeeperProvider);
    ref.listenManual(songsProvider, (_, next) {
      if (next.hasValue && !next.isLoading && !next.hasError) keeper.check();
    }, fireImmediately: true);
    ref.listenManual(favouriteIdsProvider, (_, _) => keeper.changed());
    // Albums, artists and so on have no songs to select.
    ref.listenManual(libraryTabProvider, (_, tab) {
      if (tab != LibraryTab.songs && tab != LibraryTab.favourites) {
        _pick.stop();
      }
    });
    ref.listenManual(playlistSongsProvider, (_, _) => keeper.changed());
    // Signed in (now or at start-up): let the Worker know where to send invites.
    ref.listenManual(authUserProvider, (_, next) {
      final user = next.value;
      if (user != null) Push.register(user.uid);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    InviteNotifications.onAction = null;
    _player.stoppedHere.removeListener(_onStoppedHere);
    _lifecycle.dispose();
    _minimize.dispose();
    super.dispose();
  }

  /// A button on the invite notification was tapped.
  Future<void> _onInviteAction(String action) async {
    if (action == InviteNotifications.decline || !mounted) return;
    // Back to the home screen (close Now Playing etc.) on the Together tab.
    Navigator.of(context).popUntil((route) => route.isFirst);
    _select(1);
    if (action != InviteNotifications.join) return;
    _joining = true;
    try {
      await _joinPartner();
    } finally {
      _joining = false;
    }
  }

  Future<void> _joinPartner() async {
    // Ripple may have just been started by this tap: sign-in and the link
    // are still loading. Wait for them (up to 8 s) before joining.
    for (var i = 0; i < 40 && ref.read(pairingProvider).value == null; i++) {
      await Future.delayed(const Duration(milliseconds: 200));
      if (!mounted) return;
    }
    try {
      await ref.read(togetherProvider.notifier).join();
    } catch (e) {
      debugPrint('Together: $e');
      if (mounted) showToast(context, 'Couldn\'t join. Check your internet.');
    }
  }

  /// Watches the shared session: when the partner starts one, show the
  /// invite notification; when it's answered or ended, remove it.
  void _watchInvites() {
    ref.listen(sessionDocProvider, (_, next) {
      final doc = next.value;
      final me = ref.read(authUserProvider).value?.uid;
      final created = doc?['createdAt'];
      // An invite older than 10 minutes was abandoned (the partner left
      // without ending it), so don't ring for it.
      final fresh =
          created is! Timestamp ||
          DateTime.now().difference(created.toDate()) <
              const Duration(minutes: 10);
      final invite =
          doc != null &&
          fresh &&
          doc['offer'] != null &&
          doc['answer'] == null &&
          doc['host'] != me;

      if (!invite) {
        if (_notifiedFor != null) {
          _notifiedFor = null;
          InviteNotifications.clear();
        }
        return;
      }
      // Already joining from this phone? No invite needed.
      // (Not when that session broke: then it's a new one, to be asked for,
      // unless this phone joins it by itself.)
      final session = ref.read(togetherProvider);
      if (session != null &&
          (session.link.status.value != LinkStatus.failed ||
              session.link.rejoins)) {
        return;
      }

      final key =
          doc['createdAt'] ?? doc['offer']; // one notification per session
      if (key == _notifiedFor) return;
      _notifiedFor = key;
      _prepareTogether();
      final name =
          ref.read(pairingProvider).value?.partner.name.split(' ').first ??
          'Your partner';
      InviteNotifications.showInvite(name);
    });
  }

  /// Checks GitHub for a newer Ripple when the app opens.
  void _watchUpdates() {
    ref.listen(updateCheckProvider, (_, next) {
      // (While checking again, `value` is still the previous answer.)
      if (next.isLoading || next.hasError || !next.hasValue) return;
      final update = next.value;
      ref.read(updaterProvider.notifier).look(update);
      if (update != null) _offerUpdate(update);
    });
  }

  static const _postponedKey = 'update.postponed';

  /// Opens the update screen. A small message instead when you said "Later"
  /// less than a day ago, or when you're in the middle of something: an
  /// invite, a session, or another screen.
  Future<void> _offerUpdate(AppUpdate update) async {
    if (_updateOpen) return;
    final db = ref.read(databaseProvider);
    String? postponed;
    try {
      postponed = await db.readValue(_postponedKey);
    } catch (_) {} // then it just asks
    if (!mounted || _updateOpen) return;

    final busy =
        _joining ||
        ref.read(togetherProvider) != null ||
        ref.read(jamProvider) != null ||
        ref.read(updaterProvider).busy ||
        Navigator.of(context).canPop();
    if (busy || !mayOfferUpdate(update.version, postponed, DateTime.now())) {
      if (_toldUpdate) return;
      _toldUpdate = true;
      showToast(
        context,
        'Ripple ${update.version} is available. Update in Settings.',
        icon: RippleIcons.refresh,
      );
      return;
    }

    _updateOpen = true;
    try {
      await Navigator.of(context).push(UpdateScreen.route(update));
    } finally {
      _updateOpen = false;
    }
    // Closed, whichever way: don't open it again for a day.
    await db.writeValue(
      _postponedKey,
      '${update.version}|${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  @override
  Widget build(BuildContext context) {
    _watchInvites();
    _watchUpdates();
    final topInset = MediaQuery.paddingOf(context).top;
    final hasSong = ref.watch(
      currentItemProvider.select((s) => s.value != null),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: Consumer(
          // Only this small part rebuilds when the glows change.
          builder: (context, ref, child) =>
              GlowBackground(glows: ref.watch(appGlowsProvider), child: child!),
          child: Stack(
            children: [
              // IndexedStack keeps every tab alive, so scroll position
              // and search text survive switching tabs.
              Positioned.fill(
                // Every tab's scrolling tells the tab bar when to shrink.
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    _minimize.handleNotification(n);
                    return false;
                  },
                  child: IndexedStack(
                    index: _tab,
                    children: [
                      for (final (i, page) in [
                        LibraryScreen(onOpenTogether: () => _select(1)),
                        const TogetherScreen(asTab: true),
                        const SettingsScreen(),
                      ].indexed)
                        ActiveTab(active: i == _tab, child: page),
                    ],
                  ),
                ),
              ),
              // Content slides softly under the status bar…
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: EdgeFade.top(height: topInset + 8),
              ),
              // …and under the floating player + tab bar. It stops at the top
              // of the mini-player, so the end of a list is never washed out.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: EdgeFade.bottom(
                  height:
                      ShellMetrics.miniPlayerBottom(context) +
                      ShellMetrics.miniPlayerHeight +
                      8,
                ),
              ),
              // The tab bar carries the mini-player (iOS 26 "bottom accessory").
              // It draws 20 px of empty space around its pill, so it sits
              // 20 px lower to put the pill where the design has it.
              Positioned(
                left: 0,
                right: 0,
                bottom: ShellMetrics.tabBarBottom(context) - 20,
                child: PickAway(
                  pick: _pick,
                  child: _TabBar(
                    index: _tab,
                    onSelect: _select,
                    minimize: _minimize,
                    hasSong: hasSong,
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: ShellMetrics.tabBarBottom(context),
                child: PickPanel(
                  pick: _pick,
                  listed: (ref) => ref.watch(
                    ref.watch(libraryTabProvider) == LibraryTab.favourites
                        ? favouriteSongsProvider
                        : filteredSongsProvider,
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

/// Real liquid glass tab bar (liquid_glass_widgets): the selected pill
/// is a lens that slides and stretches between tabs.
class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.index,
    required this.onSelect,
    required this.minimize,
    required this.hasSong,
  });
  final int index;
  final ValueChanged<int> onSelect;
  final GlassTabBarMinimizeController minimize;
  final bool hasSong;

  // Outline icon, and the filled one for the selected tab (like iOS).
  static const _items = [
    (
      icon: RippleIcons.library,
      active: RippleIcons.libraryFilled,
      label: 'Library',
    ),
    (
      icon: RippleIcons.together,
      active: RippleIcons.together,
      label: 'Together',
    ),
    (
      icon: RippleIcons.settings,
      active: RippleIcons.settingsFilled,
      label: 'Settings',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final idle = c.textPrimary.withValues(alpha: 0.75);
    return GlassTabBar.minimizable(
      // Same iOS 27 frosted glass as the mini-player.
      settings: frostedGlass(context, strong: true),
      // The selected pill lifts into a real lens that bends what's under it
      // while you press or slide it (like the theme switch in Settings). It
      // costs nothing at rest; the bar itself stays on the light quality,
      // because it's redrawn on every frame of a scrolling list.
      quality: GlassQuality.premium,
      backgroundQuality: GlassQuality.standard,
      selectedIndex: index,
      onTabSelected: onSelect,
      minimizeController: minimize,
      onMinimizedTabTap: minimize.expand,
      horizontalPadding: 50,
      barHeight: ShellMetrics.tabBarHeight,
      minimizedBarHeight: 50,
      iconSize: 23,
      // iOS tints the selected tab with the app's accent colour.
      selectedIconColor: c.accent,
      unselectedIconColor: idle,
      selectedLabelColor: c.accent,
      unselectedLabelColor: idle,
      // The mini-player rides on the tab bar: a full row above it, and
      // a small pill beside the circle when the bar is minimized.
      bottomAccessory: hasSong ? const MiniPlayer(accessory: true) : null,
      bottomAccessoryHeight: hasSong ? ShellMetrics.miniPlayerHeight : null,
      tabs: [
        for (final item in _items)
          GlassTab(
            icon: Icon(item.icon),
            activeIcon: Icon(item.active),
            label: item.label,
          ),
      ],
    );
  }
}
