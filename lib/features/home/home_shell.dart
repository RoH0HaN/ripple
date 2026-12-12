import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../library/library_screen.dart';
import '../player/mini_player.dart';
import '../settings/settings_screen.dart';
import '../player/glow_providers.dart';

/// The main screen: tabs (Library, Settings; Together comes in Milestone 5),
/// the floating mini-player, and the glass tab bar.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: Consumer(
        // Only this small part rebuilds when the glows change.
        builder: (context, ref, child) =>
            GlowBackground(glows: ref.watch(appGlowsProvider), child: child!),
        child: Stack(
          children: [
            // IndexedStack keeps both tabs alive, so scroll position
            // and search text survive switching tabs.
            Positioned.fill(
              child: IndexedStack(
                index: _tab,
                children: const [LibraryScreen(), SettingsScreen()],
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: bottom + 12 + 62 + 10, // sits just above the tab bar
              child: const MiniPlayer(),
            ),
            Positioned(
              left: 60,
              right: 60,
              bottom: bottom + 12,
              child: _TabBar(
                index: _tab,
                onSelect: (i) => setState(() => _tab = i),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  static const _items = [
    (icon: RippleIcons.library, label: 'Library'),
    (icon: RippleIcons.settings, label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Glass(
      strong: true,
      radius: 31,
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        height: 50,
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    decoration: BoxDecoration(
                      color: i == index ? c.glassEdge : Colors.transparent,
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        RippleIcon(
                          _items[i].icon,
                          size: 22,
                          color: i == index ? c.textPrimary : c.textSecondary,
                        ),
                        Text(
                          _items[i].label,
                          style: t.labelSmall?.copyWith(
                            letterSpacing: 0,
                            color: i == index ? c.textPrimary : c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
