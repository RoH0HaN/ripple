import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/player/glow_providers.dart';
import '../theme/ripple_colors.dart';
import '../widgets/glow_background.dart';
import '../widgets/ripple_logo.dart';
import '../widgets/ripple_waves.dart';
import '../widgets/slide_up_route.dart';
import '../widgets/surfaces.dart';
import 'updater.dart';

/// "A new Ripple is here": opens by itself when the app finds an update
/// (home_shell.dart decides when). Kept simple on purpose: the rippling
/// logo, a few words about what's new, one button. While it downloads, a
/// ring fills around the logo. "Later" always works: nobody is locked out
/// of their music.
class UpdateScreen extends ConsumerWidget {
  const UpdateScreen({super.key, required this.update});
  final AppUpdate update;

  static Route<void> route(AppUpdate update) =>
      slideUpRoute(UpdateScreen(update: update));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;
    final progress = ref.watch(updaterProvider);
    final downloading = progress.phase == UpdatePhase.downloading;
    // Three at most, and only the first sentence of each.
    final news = [
      for (final line in updateHighlights(update.notes).take(3))
        line.split('. ').first,
    ];

    // Only when there's something to say.
    final note = switch (progress.phase) {
      UpdatePhase.failed => progress.error ?? 'Couldn\'t install the update.',
      UpdatePhase.ready => 'It\'s downloaded. Install it when you like.',
      UpdatePhase.installing => 'Tap Update when Android asks.',
      UpdatePhase.downloading => 'You can keep listening meanwhile.',
      UpdatePhase.idle => null,
    };

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: SafeArea(
          top: false, // the ripples may reach up under the status bar
          child: Column(
            children: [
              Expanded(
                // Centred; scrolls only on small phones or with large text.
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(32, top, 32, 0),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: math.max(0, box.maxHeight - top),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _Hero(
                            fraction: downloading ? progress.fraction : null,
                          ),
                          Text(
                            'A new Ripple is here',
                            textAlign: TextAlign.center,
                            style: t.headlineLarge?.copyWith(fontSize: 28),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Version ${update.version} · ${update.sizeLabel}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              color: c.textSecondary,
                            ),
                          ),
                          if (news.isNotEmpty) const SizedBox(height: 30),
                          for (final line in news)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                line,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  height: 1.35,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                child: Column(
                  children: [
                    // Its place is always kept, so nothing above it jumps
                    // when it appears.
                    Container(
                      constraints: const BoxConstraints(minHeight: 34),
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: Text(
                          note ?? '',
                          key: ValueKey(note),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: progress.phase == UpdatePhase.failed
                                ? dangerText(context)
                                : c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    _UpdateButton(
                      label: switch (progress.phase) {
                        UpdatePhase.idle => 'Update',
                        UpdatePhase.ready => 'Install',
                        UpdatePhase.downloading when progress.starting =>
                          'Starting the download…',
                        UpdatePhase.downloading =>
                          'Downloading  ${(progress.fraction * 100).round()} %',
                        UpdatePhase.installing => 'Opening the installer…',
                        UpdatePhase.failed => 'Try again',
                      },
                      busy: progress.busy,
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        ref.read(updaterProvider.notifier).install(update);
                      },
                    ),
                    const SizedBox(height: 2),
                    TextButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        foregroundColor: c.textSecondary,
                        textStyle: t.bodyLarge?.copyWith(fontSize: 16),
                      ),
                      child: Text(
                        downloading ? 'Continue in background' : 'Later',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The logo with ripples spreading from it. While downloading ([fraction]),
/// a ring fills up around it.
class _Hero extends StatelessWidget {
  const _Hero({required this.fraction});
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fraction = this.fraction;
    return SizedBox(
      height: 296, // room for the ripples: the scroll area cuts at its edge
      width: double.infinity,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // With the ring there, the ripples start outside of it.
          TweenAnimationBuilder<double>(
            tween: Tween(end: fraction == null ? 44 : 80),
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
            builder: (_, from, logo) =>
                RippleWaves(from: from, reach: 150, child: logo!),
            child: const RippleLogo(size: 96),
          ),
          if (fraction != null)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: fraction),
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOut,
              builder: (_, f, _) => SizedBox.square(
                dimension: 152,
                child: CircularProgressIndicator(
                  // Turns round until the first bytes arrive.
                  value: fraction < 0.01 ? null : f,
                  strokeWidth: 4,
                  strokeCap: StrokeCap.round,
                  color: c.accent,
                  backgroundColor: c.textPrimary.withValues(alpha: 0.14),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One flat button in the accent colour that gives under your finger.
class _UpdateButton extends StatefulWidget {
  const _UpdateButton({
    required this.label,
    required this.busy,
    required this.onTap,
  });
  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  State<_UpdateButton> createState() => _UpdateButtonState();
}

class _UpdateButtonState extends State<_UpdateButton> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final busy = widget.busy;
    final down = _down && !busy;
    return Semantics(
      button: true,
      enabled: !busy,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: busy ? null : widget.onTap,
        child: AnimatedScale(
          scale: down ? 0.96 : 1,
          duration: Duration(milliseconds: down ? 90 : 380),
          curve: down ? Curves.easeOut : Curves.elasticOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: busy ? c.textPrimary.withValues(alpha: 0.12) : c.accent,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: busy ? c.textPrimary : c.background,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
