import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/notifications/invite_notifications.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../library/library_screen.dart';
import '../player/glow_providers.dart';
import '../player/mini_player.dart';
import '../settings/settings_screen.dart';
import '../auth/auth_providers.dart';
import '../together/pairing_providers.dart';
import '../together/session_providers.dart';
import '../together/together_screen.dart';

/// Where the floating bars sit, measured from the bottom of the screen.
/// Pages use these to leave room at the end of their lists.
class ShellMetrics {
  ShellMetrics._();
  static const tabBarHeight = 62.0;
  static const miniPlayerHeight = 64.0;
  static const gap = 12.0;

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

  void _select(int i) => setState(() => _tab = i);

  @override
  void initState() {
    super.initState();
    InviteNotifications.onAction = _onInviteAction;
  }

  @override
  void dispose() {
    InviteNotifications.onAction = null;
    super.dispose();
  }

  /// A button on the invite notification was tapped.
  Future<void> _onInviteAction(String action) async {
    if (action == InviteNotifications.decline || !mounted) return;
    // Back to the home screen (close Now Playing etc.) on the Together tab.
    Navigator.of(context).popUntil((route) => route.isFirst);
    _select(1);
    if (action != InviteNotifications.join) return;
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
      final fresh = created is! Timestamp ||
          DateTime.now().difference(created.toDate()) < const Duration(minutes: 10);
      final invite = doc != null &&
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

      final key = doc['createdAt'] ?? doc['offer']; // one notification per session
      if (key == _notifiedFor) return;
      _notifiedFor = key;
      final name = ref.read(pairingProvider).value?.partner.name.split(' ').first ?? 'Your partner';
      InviteNotifications.showInvite(name);
    });
  }

  @override
  Widget build(BuildContext context) {
    _watchInvites();
    final topInset = MediaQuery.paddingOf(context).top;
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
              child: IndexedStack(
                index: _tab,
                children: [
                  LibraryScreen(onOpenTogether: () => _select(1)),
                  const TogetherScreen(asTab: true),
                  const SettingsScreen(),
                ],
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
                height: ShellMetrics.miniPlayerBottom(context) +
                    ShellMetrics.miniPlayerHeight +
                    8,
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: ShellMetrics.miniPlayerBottom(context),
              child: const MiniPlayer(),
            ),
            // The tab bar draws 20 px of empty space around its pill,
            // so it sits 20 px lower to put the pill where the design has it.
            Positioned(
              left: 0,
              right: 0,
              bottom: ShellMetrics.tabBarBottom(context) - 20,
              child: _TabBar(index: _tab, onSelect: _select),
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
  const _TabBar({required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  static const _items = [
    (icon: RippleIcons.library, label: 'Library'),
    (icon: RippleIcons.together, label: 'Together'),
    (icon: RippleIcons.settings, label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final idle = c.textPrimary.withValues(alpha: 0.75);
    return GlassTabBar.bottom(
      selectedIndex: index,
      onTabSelected: onSelect,
      horizontalPadding: 50,
      barHeight: ShellMetrics.tabBarHeight,
      iconSize: 22,
      selectedIconColor: c.textPrimary,
      unselectedIconColor: idle,
      selectedLabelColor: c.textPrimary,
      unselectedLabelColor: idle,
      tabs: [
        // RippleIcon takes its colour and size from the tab bar (IconTheme).
        for (final item in _items)
          GlassTab(icon: RippleIcon(item.icon), label: item.label),
      ],
    );
  }
}
