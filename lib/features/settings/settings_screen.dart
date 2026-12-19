import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../auth/account_card.dart';
import '../home/home_shell.dart';
import '../library/library_providers.dart';
import 'app_settings.dart';
import 'settings_provider.dart';

/// Settings, laid out like the design: large title, account card, then
/// groups of rows under small caps headings.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final songCount = ref.watch(songsProvider).value?.length;
    final top = MediaQuery.paddingOf(context).top;

    // No SafeArea: the page scrolls under the status bar and fades there.
    return ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(
        20,
        top + 12,
        20,
        ShellMetrics.listEndPadding(context),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text('Settings', style: t.headlineLarge),
        ),
        const AccountCard(),

        // ---------- Appearance ----------
        const SectionLabel('Appearance', top: 20),
        _Group(
          children: [
            _Row(
              title: 'Theme',
              height: 60,
              trailing: Segmented<ThemeMode>(
                values: ThemeMode.values,
                selected: settings.themeMode,
                label: (m) => m.name[0].toUpperCase() + m.name.substring(1),
                onSelect: notifier.setThemeMode,
              ),
            ),
            _Row(
              title: 'Accent colour',
              trailing: _Swatches(
                selected: settings.accent,
                onSelect: notifier.setAccent,
              ),
            ),
            _Row(
              title: 'Colours follow album art',
              subtitle: 'Background glows match each song',
              trailing: RippleSwitch(
                value: settings.followArt,
                onChanged: notifier.setFollowArt,
              ),
            ),
          ],
        ),

        // ---------- Playback ----------
        const SectionLabel('Playback'),
        const _Group(
          children: [
            _Row(
              title: 'Remember position',
              subtitle: 'For files longer than 20 minutes',
            ),
          ],
        ),

        // ---------- Library ----------
        const SectionLabel('Library'),
        _Group(
          children: [
            _Row(
              title: 'Hide short audio',
              subtitle: 'Skips voice notes and ringtones under 30 s',
              trailing: RippleSwitch(
                value: settings.hideShortAudio,
                onChanged: notifier.setHideShortAudio,
              ),
            ),
            _Row(
              title: 'Rescan library',
              trailing: _Value(
                songCount == null ? 'Scanning…' : '$songCount songs',
              ),
              onTap: () {
                ref.invalidate(songsProvider);
                showToast(context, 'Rescanning your music', icon: RippleIcons.refresh);
              },
            ),
          ],
        ),

        // ---------- Updates ----------
        const SectionLabel('Updates'),
        const _Group(
          children: [
            _Row(title: 'Current version', trailing: _Value('1.0.0', chevron: false)),
          ],
        ),
      ],
    );
  }
}

// ---------------- Small building blocks ----------------

/// A glass card with rows separated by thin lines (design: radius 22,
/// 4 px top/bottom padding, 16 px sides).
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final line = context.colors.textPrimary.withValues(alpha: 0.1);
    return Glass(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Container(height: 1, color: line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One settings row: label (15/500), optional caption (12 at 66%), control.
class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.height = 56,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textPrimary.withValues(alpha: 0.66),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Grey value with a › (design: "3 folders ›").
class _Value extends StatelessWidget {
  const _Value(this.text, {this.chevron = true});
  final String text;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.textPrimary.withValues(alpha: 0.72);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: TextStyle(fontSize: 14, color: color)),
        if (chevron) ...[
          const SizedBox(width: 6),
          RippleIcon(RippleIcons.chevronRight, size: 16, color: color),
        ],
      ],
    );
  }
}

/// Accent colour dots. The chosen one gets the design's double ring:
/// a gap in the page colour, then a ring in the text colour.
class _Swatches extends StatelessWidget {
  const _Swatches({required this.selected, required this.onSelect});
  final AccentChoice selected;
  final ValueChanged<AccentChoice> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final a in AccentChoice.values)
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Semantics(
              button: true,
              selected: a == selected,
              label: a.label,
              child: GestureDetector(
                onTap: () => onSelect(a),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isDark ? a.dark : a.light,
                    // Drawn outer first: text-colour ring at 4, page-colour gap at 2.
                    boxShadow: a == selected
                        ? [
                            BoxShadow(color: c.textPrimary, spreadRadius: 4),
                            BoxShadow(color: pageBackground(context), spreadRadius: 2),
                          ]
                        : const [],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
