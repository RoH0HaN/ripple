import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../library/library_screen.dart';
import '../player/glow_providers.dart';
import '../player/mini_player.dart';
import '../settings/settings_screen.dart';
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
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  void _select(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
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
