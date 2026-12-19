import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassProgressIndicator;

import '../../core/theme/ripple_colors.dart';
import '../../core/update/updater.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/pop_in.dart';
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
        const PopIn(child: AccountCard()),

        // ---------- Appearance ----------
        const SectionLabel('Appearance', top: 20),
        PopIn(
          index: 1,
          child: _Group(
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
        ),

        // ---------- Playback ----------
        const SectionLabel('Playback'),
        PopIn(
          index: 2,
          child: const _Group(
            children: [
              _Row(
                title: 'Remember position',
                subtitle: 'For files longer than 20 minutes',
              ),
            ],
          ),
        ),

        // ---------- Library ----------
        const SectionLabel('Library'),
        PopIn(
          index: 3,
          child: _Group(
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
                  showToast(
                    context,
                    'Rescanning your music',
                    icon: RippleIcons.refresh,
                  );
                },
              ),
            ],
          ),
        ),

        // ---------- Updates ----------
        const SectionLabel('Updates'),
        const PopIn(index: 4, child: _UpdatesGroup()),
      ],
    );
  }
}

// ---------------- Updates ----------------

/// Current version, and the newest release from GitHub: "Up to date", or
/// "Ripple 1.2.0 is available" with an Update button and download progress.
class _UpdatesGroup extends ConsumerWidget {
  const _UpdatesGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final version = ref.watch(appVersionProvider).value ?? '…';
    final check = ref.watch(updateCheckProvider);
    final progress = ref.watch(updaterProvider);
    final update = check.value;

    final Widget status;
    if (check.isLoading) {
      status = const _Row(
        title: 'Checking for updates…',
        trailing: SizedBox(
          width: 18,
          height: 18,
          child: GlassProgressIndicator.circular(size: 18, strokeWidth: 2),
        ),
      );
    } else if (check.hasError) {
      status = _Row(
        title: 'Couldn\'t check for updates',
        subtitle: 'Tap to try again',
        trailing: RippleIcon(
          RippleIcons.refresh,
          size: 18,
          color: c.textSecondary,
        ),
        onTap: () => ref.invalidate(updateCheckProvider),
      );
    } else if (update == null) {
      status = _Row(
        title: 'Ripple is up to date',
        subtitle: 'Tap to check again',
        trailing: RippleIcon(RippleIcons.check, size: 18, color: c.accent),
        onTap: () => ref.invalidate(updateCheckProvider),
      );
    } else {
      status = _UpdateAvailable(update: update, progress: progress);
    }

    return _Group(
      children: [
        _Row(
          title: 'Current version',
          trailing: _Value(version, chevron: false),
        ),
        status,
      ],
    );
  }
}

class _UpdateAvailable extends ConsumerWidget {
  const _UpdateAvailable({required this.update, required this.progress});
  final AppUpdate update;
  final UpdateProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final busy =
        progress.phase == UpdatePhase.downloading ||
        progress.phase == UpdatePhase.installing;
    final subtitle = switch (progress.phase) {
      UpdatePhase.downloading =>
        'Downloading… ${(progress.fraction * 100).round()} %',
      UpdatePhase.installing => 'Opening the installer…',
      UpdatePhase.failed => progress.error,
      UpdatePhase.idle => update.sizeLabel,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ripple ${update.version} is available',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle ?? '',
                      style: TextStyle(
                        fontSize: 12,
                        color: progress.phase == UpdatePhase.failed
                            ? dangerText(context)
                            : c.textPrimary.withValues(alpha: 0.66),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GlassTapButton(
                width: 92,
                height: 38,
                radius: 19,
                strong: true,
                onTap: busy
                    ? () {}
                    : () => ref.read(updaterProvider.notifier).install(update),
                child: Center(
                  child: Text(
                    busy ? 'Updating' : 'Update',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (progress.phase == UpdatePhase.downloading) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress.fraction,
                minHeight: 4,
                color: c.accent,
                backgroundColor: c.textPrimary.withValues(alpha: 0.12),
              ),
            ),
          ],
          if (update.notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              update.notes,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: c.textPrimary.withValues(alpha: 0.72),
              ),
            ),
          ],
        ],
      ),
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
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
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
                            BoxShadow(
                              color: pageBackground(context),
                              spreadRadius: 2,
                            ),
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
