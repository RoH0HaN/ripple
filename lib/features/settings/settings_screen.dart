import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassProgressIndicator;

import '../player/equalizer.dart';
import '../player/equalizer_screen.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/update/update_screen.dart';
import '../../core/update/updater.dart';
import '../legal/legal_screen.dart';
import '../premium/premium_api.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/pop_in.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_logo.dart';
import '../../core/widgets/ripple_waves.dart';
import '../../core/widgets/surfaces.dart';
import '../auth/account_card.dart';
import '../auth/auth_providers.dart';
import '../home/home_shell.dart';
import '../library/library_providers.dart';
import '../together/session_providers.dart';
import '../welcome/welcome_screen.dart';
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
              Column(
                children: [
                  _Row(
                    title: 'Accent colour',
                    height: 48,
                    trailing: _Value(settings.accent.label, chevron: false),
                  ),
                  _Swatches(
                    selected: settings.accent,
                    onSelect: notifier.setAccent,
                  ),
                  const SizedBox(height: 10),
                ],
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
          child: _Group(
            children: [
              _Row(
                title: 'Equalizer',
                trailing: _Value(ref.watch(equalizerProvider).label),
                onTap: () =>
                    Navigator.of(context).push(EqualizerScreen.route()),
              ),
              const _Row(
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

        // ---------- Listen Together ----------
        const SectionLabel('Listen Together'),
        const PopIn(index: 4, child: _LongDistanceGroup()),

        // ---------- Updates ----------
        const SectionLabel('Updates'),
        const PopIn(index: 5, child: _UpdatesGroup()),

        // ---------- About ----------
        const SectionLabel('About'),
        const PopIn(index: 6, child: _AboutGroup()),
        const _Signature(),
      ],
    );
  }
}

/// The end of Settings: the logo, rippling, with the version.
class _Signature extends ConsumerWidget {
  const _Signature();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final version = ref.watch(appVersionProvider).value;
    return Padding(
      padding: const EdgeInsets.only(top: 60, bottom: 8),
      child: Column(
        children: [
          const RippleWaves(
            from: 22,
            reach: 72,
            count: 3,
            child: RippleLogo(size: 48),
          ),
          const SizedBox(height: 44),
          Text(
            version == null ? 'Ripple' : 'Ripple $version',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            'Made by Rohan Debnath',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

// ---------------- About ----------------

const _contactEmail = 'rohan251@outlook.com';

void _copyEmail(BuildContext context) {
  Clipboard.setData(const ClipboardData(text: _contactEmail));
  showToast(context, 'Email address copied', icon: RippleIcons.copy);
}

/// Privacy Policy, Terms of Service, how to reach me, and Delete account.
class _AboutGroup extends ConsumerWidget {
  const _AboutGroup();

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Delete your account?',
      message:
          'This signs you out and deletes your Ripple account: your link with '
          'your partner, any Premium you have left, and your invite settings. '
          'Your music, playlists and favourites on this phone stay. '
          'This can\'t be undone.',
      action: 'Delete account',
    );
    if (!ok || !context.mounted) return;
    showToast(context, 'Deleting your account…', icon: RippleIcons.waiting);
    try {
      await ref
          .read(togetherProvider.notifier)
          .leave(); // end any session first
      await ref.read(authServiceProvider).deleteAccount();
      ref.invalidate(premiumStatusProvider);
      if (context.mounted) {
        showToast(
          context,
          'Your account has been deleted',
          icon: RippleIcons.check,
        );
      }
    } on PremiumException catch (e) {
      if (context.mounted) {
        showToast(context, e.message, icon: RippleIcons.error);
      }
    } catch (e) {
      if (context.mounted) {
        showToast(
          context,
          'Couldn\'t delete your account. Check your internet.',
          icon: RippleIcons.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final signedIn = ref.watch(authUserProvider).value != null;
    Widget chevron() =>
        RippleIcon(RippleIcons.chevronRight, size: 16, color: c.textSecondary);
    return _Group(
      children: [
        _Row(
          title: 'Take the tour',
          trailing: chevron(),
          onTap: () => Navigator.of(context).push(WelcomeScreen.tourRoute()),
        ),
        _Row(
          title: 'Privacy Policy',
          trailing: chevron(),
          onTap: () =>
              Navigator.of(context).push(LegalScreen.route(LegalDoc.privacy)),
        ),
        _Row(
          title: 'Terms of Service',
          trailing: chevron(),
          onTap: () =>
              Navigator.of(context).push(LegalScreen.route(LegalDoc.terms)),
        ),
        _Row(
          title: 'Contact',
          subtitle: _contactEmail,
          height: 64,
          trailing: RippleIcon(
            RippleIcons.copy,
            size: 16,
            color: c.textSecondary,
          ),
          onTap: () => _copyEmail(context),
        ),
        if (signedIn)
          _Row(
            title: 'Delete account',
            titleColor: dangerText(context),
            onTap: () => _deleteAccount(context, ref),
          ),
      ],
    );
  }
}

// ---------------- Listen Together: long distance (Premium) ----------------

const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
String _date(DateTime d) => '${d.day} ${_monthNames[d.month - 1]}';

/// "Long-distance mode" switch, Premium status, and promo codes.
///
/// Off: Listen Together only tries a direct phone-to-phone connection
/// (works on most Wi-Fi). On, with Premium (yours or your partner's):
/// when direct is blocked (mobile data, strict Wi-Fi) the music goes
/// through Cloudflare's relay instead.
class _LongDistanceGroup extends ConsumerWidget {
  const _LongDistanceGroup();

  Future<bool> _redeem(BuildContext context, WidgetRef ref) async {
    final code = await askName(
      context,
      title: 'Redeem a promo code',
      action: 'Redeem',
      placeholder: 'Promo code',
      capitals: true,
    );
    if (code == null || code.isEmpty || !context.mounted) return false;
    try {
      final status = await redeemPromoCode(code);
      ref.invalidate(premiumStatusProvider);
      if (context.mounted) {
        showToast(
          context,
          status.until == null
              ? 'Premium is on'
              : 'Premium is on until ${_date(status.until!)}',
          icon: RippleIcons.check,
        );
      }
      return true;
    } on PremiumException catch (e) {
      if (context.mounted) {
        showToast(context, e.message, icon: RippleIcons.error);
      }
    } catch (_) {
      if (context.mounted) {
        showToast(
          context,
          'Couldn\'t reach Ripple. Check your internet.',
          icon: RippleIcons.error,
        );
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final signedIn = ref.watch(authUserProvider).value != null;
    final premium = ref.watch(premiumStatusProvider);
    final status = premium.value ?? const PremiumStatus.none();

    final String premiumLabel;
    if (!signedIn) {
      premiumLabel = 'Sign in first';
    } else if (premium.isLoading) {
      premiumLabel = 'Checking…';
    } else if (premium.hasError) {
      premiumLabel = 'Couldn\'t check';
    } else if (!status.active) {
      premiumLabel = 'Not active';
    } else {
      final until = status.until;
      premiumLabel = switch (status.via) {
        PremiumVia.allowlist => 'Active',
        PremiumVia.partner =>
          until == null
              ? 'From your partner'
              : 'From partner · until ${_date(until)}',
        _ => until == null ? 'Active' : 'Until ${_date(until)}',
      };
    }

    return _Group(
      children: [
        _Row(
          title: 'Long-distance mode',
          height: 64,
          subtitle: status.active
              ? 'Connect over mobile data and strict Wi-Fi'
              : 'Premium · direct connections only without it',
          trailing: RippleSwitch(
            value: settings.longDistance,
            onChanged: (on) async {
              // Turning it on: check Premium again first (it may have just
              // started, e.g. your partner's), and only then ask for a code.
              var active = status.active;
              if (on && !active && signedIn) {
                active = await ref
                    .refresh(premiumStatusProvider.future)
                    .then((s) => s.active, onError: (_) => false);
                if (!context.mounted) return;
              }
              if (on && !active) {
                if (!signedIn) {
                  showToast(
                    context,
                    'Sign in to use long-distance mode',
                    icon: RippleIcons.error,
                  );
                  return;
                }
                if (!await _redeem(context, ref)) return;
              }
              notifier.setLongDistance(on);
            },
          ),
        ),
        _Row(
          title: 'Premium',
          trailing: _Value(premiumLabel, chevron: false),
          onTap: signedIn ? () => ref.invalidate(premiumStatusProvider) : null,
        ),
        if (!status.active)
          _Row(
            title: 'Get Premium',
            subtitle: '₹39 per user / month · email $_contactEmail',
            height: 64,
            trailing: RippleIcon(
              RippleIcons.copy,
              size: 16,
              color: c.textSecondary,
            ),
            onTap: () => _copyEmail(context),
          ),
        if (signedIn)
          _Row(
            title: 'Redeem a promo code',
            trailing: RippleIcon(
              RippleIcons.chevronRight,
              size: 16,
              color: c.textSecondary,
            ),
            onTap: () => _redeem(context, ref),
          ),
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
    final busy = progress.busy;
    final subtitle = switch (progress.phase) {
      UpdatePhase.downloading when progress.starting =>
        'Starting the download…',
      UpdatePhase.downloading =>
        'Downloading… ${(progress.fraction * 100).round()} %',
      UpdatePhase.installing => 'Opening the installer…',
      UpdatePhase.failed => progress.error,
      UpdatePhase.ready => 'Downloaded · See what\'s new',
      UpdatePhase.idle => '${update.sizeLabel} · See what\'s new',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                // Opens the update screen (after "Later", it only opens by
                // itself again the next day).
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      Navigator.of(context).push(UpdateScreen.route(update)),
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
                    busy
                        ? 'Updating'
                        : progress.phase == UpdatePhase.ready
                        ? 'Install'
                        : 'Update',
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
                value: progress.starting ? null : progress.fraction,
                minHeight: 4,
                color: c.accent,
                backgroundColor: c.textPrimary.withValues(alpha: 0.12),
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
    this.titleColor,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double height;
  final Color? titleColor; // e.g. red for "Delete account"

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
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: titleColor,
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

/// Accent colour dots, six in a row. The chosen one gets the design's double
/// ring: a gap in the page colour, then a ring in the text colour.
class _Swatches extends StatelessWidget {
  const _Swatches({required this.selected, required this.onSelect});
  final AccentChoice selected;
  final ValueChanged<AccentChoice> onSelect;

  static const _perRow = 6;

  @override
  Widget build(BuildContext context) {
    const all = AccentChoice.values;
    return Column(
      children: [
        for (var from = 0; from < all.length; from += _perRow)
          Row(
            children: [
              for (final a in all.skip(from).take(_perRow))
                Expanded(child: _dot(context, a)),
            ],
          ),
      ],
    );
  }

  Widget _dot(BuildContext context, AccentChoice a) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chosen = a == selected;
    return Semantics(
      button: true,
      selected: chosen,
      label: a.label,
      child: GestureDetector(
        // The whole cell takes the tap, not just the dot.
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (chosen) return;
          HapticFeedback.selectionClick();
          onSelect(a);
        },
        child: SizedBox(
          height: 48,
          child: Center(
            child: AnimatedScale(
              scale: chosen ? 1 : 0.9,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isDark ? a.dark : a.light,
                  // Drawn outer first: text-colour ring at 4, page-colour
                  // gap at 2.
                  boxShadow: chosen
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
      ),
    );
  }
}
