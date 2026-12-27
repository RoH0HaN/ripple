import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/database/database_provider.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_logo.dart';
import '../../core/widgets/ripple_waves.dart';
import '../../core/widgets/slide_up_route.dart';
import '../legal/legal_screen.dart';
import '../library/library_providers.dart';
import 'welcome_art.dart';

/// One thing to know, under a page's text.
typedef _Fact = ({RippleIconData icon, String text});

typedef _Page = ({
  Widget art,
  String title,
  String text,
  List<_Fact> facts,
  List<Color> glows,
});

const _peach = RippleColors.glowPeach;
const _violet = RippleColors.glowViolet;
const _teal = RippleColors.glowTeal;
const _pink = RippleColors.glowPink;

const _pages = <_Page>[
  (
    art: HelloArt(),
    title: 'Hello, I\'m Ripple',
    text:
        'Your music, played beautifully, and shared with the people you '
        'love, wherever they are.',
    facts: [],
    glows: [_violet, _pink, _teal],
  ),
  (
    art: PlayerArt(),
    title: 'It glows with your music',
    text: 'The whole app takes on the colours of the song you\'re playing.',
    facts: [
      (icon: RippleIcons.lyrics, text: 'Synced lyrics'),
      (icon: RippleIcons.equalizer, text: 'Equalizer'),
      (icon: RippleIcons.sleep, text: 'Sleep timer'),
    ],
    glows: [_peach, _pink, _violet],
  ),
  (
    art: MixArt(),
    title: 'Mixes that get you',
    text:
        'Ripple learns what you love and makes you four mixes: one for right '
        'now, your most loved, the ones you miss, and some new to you. Swipe '
        'through them, and save the ones you like.',
    facts: [
      (icon: RippleIcons.check, text: 'Learns only on your phone'),
      (icon: RippleIcons.heartFilled, text: '8 songs you like to start'),
    ],
    glows: [_teal, _violet, _peach],
  ),
  (
    art: TogetherArt(),
    title: 'Miles apart, same beat',
    text:
        'Listen Together plays a song on your phone and theirs at the same '
        'moment. They don\'t even need to have it.',
    facts: [
      (icon: RippleIcons.link, text: 'Link once with a code'),
      (icon: RippleIcons.wifi, text: 'Long-distance mode is Premium'),
    ],
    glows: [_pink, _violet, _peach],
  ),
  (
    art: JamArt(),
    title: 'One room, one Jam',
    text:
        'Up to 5 phones play as one. Friends join by scanning a code, and '
        'add their own songs.',
    facts: [
      (icon: RippleIcons.qrScan, text: 'Scan to join'),
      (icon: RippleIcons.wifi, text: 'Best on the same Wi-Fi'),
      (icon: RippleIcons.heartFilled, text: 'Free'),
    ],
    glows: [_violet, _teal, _pink],
  ),
];

/// The first thing you see: a short tour of what Ripple can do, ending with
/// the permission it needs. Also opens from Settings as a [tour] (then the
/// last page just says goodbye).
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key, this.tour = false});
  final bool tour;

  static Route<void> tourRoute() =>
      slideUpRoute(const WelcomeScreen(tour: true));

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  static const _seenKey = 'welcome.seen';

  final _pager = PageController();
  int _at = 0;

  int get _last => _pages.length; // the permission page, after the tour

  // When the user comes back from Android Settings, check the permission again.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () {
      if (!widget.tour) ref.invalidate(mediaAccessProvider);
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // starts listening
    if (!widget.tour) _skipIfSeen();
  }

  /// Took the tour before (the permission was switched off since)? Straight
  /// to the last page.
  Future<void> _skipIfSeen() async {
    try {
      final seen = await ref.read(databaseProvider).readValue(_seenKey);
      if (seen != null && mounted && _at == 0 && _pager.hasClients) {
        _pager.jumpToPage(_last);
      }
    } catch (_) {} // then it just starts at the beginning
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _pager.dispose();
    super.dispose();
  }

  void _go(int page) => _pager.animateToPage(
    page,
    duration: const Duration(milliseconds: 520),
    curve: Curves.easeOutCubic,
  );

  Future<void> _next({required bool blocked}) async {
    HapticFeedback.lightImpact();
    if (_at < _last) return _go(_at + 1);
    if (widget.tour) return Navigator.of(context).pop();
    ref
        .read(databaseProvider)
        .writeValue(_seenKey, 'true')
        .catchError((Object e) => debugPrint('Welcome: $e'));
    if (blocked) {
      await openAppSettings();
    } else {
      await ref.read(mediaAccessProvider.notifier).request();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final blocked =
        !widget.tour &&
        ref.watch(mediaAccessProvider).value == MediaAccess.permanentlyDenied;
    final onLast = _at == _last;

    return PopScope(
      // Back goes one page back first.
      canPop: _at == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(_at - 1);
      },
      child: Scaffold(
        // Every page has its own colours; they melt into each other.
        body: GlowBackground(
          glows: onLast ? const [_violet, _teal, _pink] : _pages[_at].glows,
          child: SafeArea(
            // Very large text would push the pictures away.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Column(
                children: [
                  _topBar(c, onLast),
                  Expanded(
                    child: PageView(
                      controller: _pager,
                      // The ripples may spread past the page's edge.
                      clipBehavior: Clip.none,
                      onPageChanged: (i) => setState(() => _at = i),
                      children: [
                        for (final (i, page) in _pages.indexed)
                          _TourPage(page: page, index: i, pager: _pager),
                        _LastPage(tour: widget.tour, blocked: blocked),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  _Dots(count: _last + 1, pager: _pager),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: c.solid,
                          foregroundColor: c.onSolid,
                          shape: const StadiumBorder(),
                          textStyle: Theme.of(context).textTheme.titleMedium,
                        ),
                        onPressed: () => _next(blocked: blocked),
                        child: Text(
                          !onLast
                              ? (_at == 0 ? 'Show me around' : 'Next')
                              : widget.tour
                              ? 'Done'
                              : blocked
                              ? 'Open settings'
                              : 'Allow access',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(RippleColors c, bool onLast) => SizedBox(
    height: 48,
    child: Align(
      alignment: Alignment.centerRight,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: onLast ? 0 : 1,
        child: IgnorePointer(
          ignoring: onLast,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.tour ? Navigator.of(context).pop() : _go(_last),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Text(
                widget.tour ? 'Close' : 'Skip',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// How far the pager is, in pages.
double _pageOf(PageController pager) =>
    pager.hasClients && pager.position.haveDimensions
    ? pager.page ?? 0
    : pager.initialPage.toDouble();

class _TourPage extends StatelessWidget {
  const _TourPage({
    required this.page,
    required this.index,
    required this.pager,
  });
  final _Page page;
  final int index;
  final PageController pager;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        children: [
          Expanded(
            // The picture takes the room that's left. It lags behind the
            // text a little while you swipe, which gives the page depth.
            child: AnimatedBuilder(
              animation: pager,
              builder: (context, child) {
                final away = (index - _pageOf(pager)).clamp(-1.0, 1.0);
                return Transform.translate(
                  offset: Offset(away * 90, 0),
                  child: Transform.scale(
                    scale: 1 - away.abs() * 0.18,
                    child: child,
                  ),
                );
              },
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox.square(dimension: kArtSize, child: page.art),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            page.title,
            textAlign: TextAlign.center,
            style: t.headlineLarge?.copyWith(fontSize: 30, height: 1.15),
          ),
          const SizedBox(height: 12),
          Text(
            page.text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              height: 1.45,
              color: c.textSecondary,
            ),
          ),
          if (page.facts.isNotEmpty) ...[
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [for (final f in page.facts) _FactChip(f)],
            ),
          ],
        ],
      ),
    );
  }
}

class _FactChip extends StatelessWidget {
  const _FactChip(this.fact);
  final _Fact fact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.glass,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.glassEdge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RippleIcon(fact.icon, size: 15, color: c.accent),
          const SizedBox(width: 7),
          Text(
            fact.text,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// The dots under the pages; the one you're on is a pill that flows along
/// with your finger.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.pager});
  final int count;
  final PageController pager;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: pager,
        builder: (context, _) {
          final page = _pageOf(pager);
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < count; i++)
                Builder(
                  builder: (context) {
                    final near = (1 - (i - page).abs()).clamp(0.0, 1.0);
                    return Container(
                      width: 7 + 17 * near,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3.5),
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          c.textPrimary.withValues(alpha: 0.25),
                          c.accent,
                          near,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

/// What Ripple needs, and what happens with your music.
class _LastPage extends StatelessWidget {
  const _LastPage({required this.tour, required this.blocked});
  final bool tour;
  final bool blocked;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const RippleWaves(
                from: 38,
                reach: 120,
                child: RippleLogo(size: 84),
              ),
              const SizedBox(height: 40),
              Text(
                tour ? 'That\'s Ripple' : 'Let\'s find your music',
                textAlign: TextAlign.center,
                style: t.headlineLarge?.copyWith(fontSize: 30),
              ),
              const SizedBox(height: 24),
              Glass(
                radius: 24,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    if (!tour) ...[
                      _Row(
                        icon: RippleIcons.library,
                        title: 'Your music files',
                        subtitle: blocked
                            ? 'Turn on "Music and audio" for Ripple in Settings'
                            : 'To find the songs on this phone',
                      ),
                      const _Line(),
                      const _Row(
                        icon: RippleIcons.bell,
                        title: 'Notifications',
                        subtitle: 'For lock screen controls and invites',
                      ),
                      const _Line(),
                    ],
                    const _Row(
                      icon: RippleIcons.heartFilled,
                      title: 'Your songs stay yours',
                      subtitle:
                          'They only leave this phone when you listen with '
                          'someone, encrypted. No ads, no tracking.',
                    ),
                    if (tour) ...[
                      const _Line(),
                      const _Row(
                        icon: RippleIcons.together,
                        title: 'Ready to share a song?',
                        subtitle:
                            'Open the Together tab and sign in with Google',
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (!tour) const LegalConsent(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => Container(
    height: 1,
    color: context.colors.textPrimary.withValues(alpha: 0.12),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.title, required this.subtitle});
  final RippleIconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.textPrimary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: RippleIcon(icon, color: c.textPrimary, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: c.textPrimary.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
