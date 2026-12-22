import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../player/equalizer.dart';
import '../../core/notifications/invite_notifications.dart';
import '../../core/push/push.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/update/updater.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../library/library_screen.dart';
import '../player/glow_providers.dart';
import '../player/mini_player.dart';
import '../player/player_providers.dart';
import '../premium/premium_api.dart';
import '../settings/settings_screen.dart';
import '../auth/auth_providers.dart';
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
    setState(() => _tab = i);
    _minimize.expand(); // you just tapped a tab: show them all
  }

  @override
  void initState() {
    super.initState();
    InviteNotifications.onAction = _onInviteAction;
    // "Riya joined the Jam", "Riya added …"
    SessionUi.toast = (text) {
      if (mounted) showToast(context, text, icon: RippleIcons.jam);
    };
    SessionUi.ask = (title, message, action) async {
      if (!mounted) return false;
      return confirm(
        context,
        title: title,
        message: message,
        action: action,
        destructive: false,
      );
    };
    // Put back the saved equalizer as soon as the app starts.
    ref.read(equalizerProvider);
    // Signed in (now or at start-up): let the Worker know where to send invites.
    ref.listenManual(authUserProvider, (_, next) {
      final user = next.value;
      if (user != null) Push.register(user.uid);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    InviteNotifications.onAction = null;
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
      if (ref.read(togetherProvider) != null) return;

      final key =
          doc['createdAt'] ?? doc['offer']; // one notification per session
      if (key == _notifiedFor) return;
      _notifiedFor = key;
      final name =
          ref.read(pairingProvider).value?.partner.name.split(' ').first ??
          'Your partner';
      InviteNotifications.showInvite(name);
    });
  }

  /// Checks GitHub for a newer Ripple when the app opens.
  void _watchUpdates() {
    ref.listen(updateCheckProvider, (_, next) {
      final update = next.value;
      if (update == null || _toldUpdate || !mounted) return;
      _toldUpdate = true;
      showToast(
        context,
        'Ripple ${update.version} is available. Update in Settings.',
        icon: RippleIcons.refresh,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    _watchInvites();
    _watchUpdates();
    final topInset = MediaQuery.paddingOf(context).top;
    final hasSong = ref.watch(
      currentItemProvider.select((s) => s.value != null),
    );
    return Scaffold(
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
                    LibraryScreen(onOpenTogether: () => _select(1)),
                    const TogetherScreen(asTab: true),
                    const SettingsScreen(),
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
              child: _TabBar(
                index: _tab,
                onSelect: _select,
                minimize: _minimize,
                hasSong: hasSong,
              ),
            ),
          ],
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
      quality: GlassQuality.standard, // smooth over the scrolling list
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
