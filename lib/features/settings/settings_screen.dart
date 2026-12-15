import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../library/library_providers.dart';
import '../auth/account_card.dart';
import 'app_settings.dart';
import 'settings_provider.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final songCount = ref.watch(songsProvider).value?.length;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 200),
        children: [
          Text('Settings', style: t.headlineLarge),
          const SizedBox(height: 10),
          const AccountCard(),
          const SizedBox(height: 20),

          // ---------- Appearance ----------
          const _SectionTitle('Appearance'),
          _Group(
            children: [
              _Row(
                title: 'Theme',
                trailing: _Segmented<ThemeMode>(
                  values: ThemeMode.values,
                  selected: settings.themeMode,
                  label: (m) => m.name[0].toUpperCase() + m.name.substring(1),
                  onSelect: notifier.setThemeMode,
                ),
              ),
              _Row(
                title: 'Accent colour',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final a in AccentChoice.values)
                      Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Semantics(
                          button: true,
                          selected: a == settings.accent,
                          label: a.label,
                          child: GestureDetector(
                            onTap: () => notifier.setAccent(a),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark ? a.dark : a.light,
                                border: Border.all(
                                  color: a == settings.accent
                                      ? c.textPrimary
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              _Row(
                title: 'Colours follow album art',
                subtitle: 'Background glows match the song that’s playing',
                trailing: _RippleSwitch(
                  value: settings.followArt,
                  onChanged: notifier.setFollowArt,
                ),
              ),
            ],
          ),

          // ---------- Library ----------
          const _SectionTitle('Library'),
          _Group(
            children: [
              _Row(
                title: 'Hide short audio',
                subtitle: 'Skips voice notes and ringtones under 30 s',
                trailing: _RippleSwitch(
                  value: settings.hideShortAudio,
                  onChanged: notifier.setHideShortAudio,
                ),
              ),
              _Row(
                title: 'Rescan library',
                subtitle: songCount == null
                    ? 'Scanning…'
                    : '$songCount songs found',
                trailing: IconButton(
                  icon: RippleIcon(RippleIcons.refresh, color: c.textPrimary),
                  onPressed: () => ref.invalidate(songsProvider),
                ),
              ),
            ],
          ),

          // ---------- Playback ----------
          const _SectionTitle('Playback'),
          const _Group(
            children: [
              _Row(
                title: 'Remember position',
                subtitle:
                    'Files longer than 20 minutes continue where you stopped',
              ),
            ],
          ),

          // ---------- About ----------
          const _SectionTitle('About'),
          _Group(
            children: [
              _Row(
                title: 'Ripple',
                trailing: Text(
                  'Version 1.0.0',
                  style: t.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------- Small building blocks ----------------

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 18, 0, 8),
    child: Text(
      text.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: context.colors.textSecondary),
    ),
  );
}

/// A glass card with rows separated by thin lines.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Glass(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.divider),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 58),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: t.bodyLarge),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: t.bodyMedium?.copyWith(
                        color: c.textSecondary,
                        fontSize: 12,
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
    );
  }
}

class _RippleSwitch extends StatelessWidget {
  const _RippleSwitch({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // WidgetStateProperty: a colour that depends on the switch's state.
    return Switch(
      value: value,
      onChanged: onChanged,
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.accent : c.divider,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    );
  }
}

/// System / Light / Dark pill selector.
class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelect,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.divider,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in values)
            GestureDetector(
              onTap: () => onSelect(v),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: v == selected ? c.solid : Colors.transparent,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  label(v),
                  style: t.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: v == selected ? c.onSolid : c.textPrimary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
