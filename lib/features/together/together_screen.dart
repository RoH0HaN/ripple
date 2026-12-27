import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassProgressIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../legal/legal_screen.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/pop_in.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_logo.dart';
import '../../core/widgets/ripple_waves.dart';
import '../../core/widgets/slide_up_route.dart';
import '../../core/widgets/surfaces.dart';
import '../auth/auth_providers.dart';
import '../home/home_shell.dart';
import '../library/song_options_sheet.dart';
import '../player/glow_providers.dart';
import 'data/pairing_repository.dart';
import 'data/peer_link.dart';
import 'pairing_providers.dart';
import 'session_providers.dart';
import 'jam_pill.dart';

class TogetherScreen extends ConsumerWidget {
  const TogetherScreen({super.key, this.asTab = false});

  /// true inside the home tabs (no back button, room for the floating bars);
  /// false when opened from Now Playing or Settings.
  final bool asTab;

  static Route<void> route() => slideUpRoute(const TogetherScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final user = ref.watch(authUserProvider).value;
    final bottom = asTab
        ? ShellMetrics.listEndPadding(context)
        : MediaQuery.paddingOf(context).bottom + 24;

    final Widget body;
    if (user == null) {
      body = _SignedOutView(bottom: bottom);
    } else {
      body = ref
          .watch(pairingProvider)
          .when(
            loading: () => const Center(
              child: GlassProgressIndicator.circular(size: 28, strokeWidth: 3),
            ),
            error: (e, _) {
              debugPrint('Pairing: $e');
              return const _Info(
                'Couldn\'t reach Ripple\'s server.\nCheck your internet.',
              );
            },
            data: (p) => p == null
                ? _LinkView(bottom: bottom)
                : _PairedView(pairing: p, bottom: bottom, showTitle: asTab),
          );
    }

    // In the tab bar the shell already draws the background and the fades.
    if (asTab) {
      return Padding(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 12),
        child: body,
      );
    }

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.paddingOf(context).top + 8,
                20,
                8,
              ),
              child: Row(
                children: [
                  GlassTapButton(
                    onTap: () => Navigator.of(context).pop(),
                    width: 44,
                    height: 44,
                    child: Center(
                      child: RippleIcon(
                        RippleIcons.chevronDown,
                        size: 22,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        'Listen Together',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 44), // balances the back button
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// Hero from the design's "Listen together" screen: rings, title, one line.
class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        // Room for the ripples: the list cuts off what sticks out of it.
        const SizedBox(
          height: 190,
          child: Center(
            child: RippleWaves(
              from: 36,
              reach: 94,
              child: RippleLogo(size: 80),
            ),
          ),
        ),
        const Text(
          'Listen together',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            'Play a song on your phone and it plays on theirs, in sync, '
            'even when you\'re miles apart.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.45,
              color: c.textPrimary.withValues(alpha: 0.76),
            ),
          ),
        ),
      ],
    );
  }
}

/// Not signed in yet: hero + "Continue with Google".
class _SignedOutView extends ConsumerStatefulWidget {
  const _SignedOutView({required this.bottom});
  final double bottom;

  @override
  ConsumerState<_SignedOutView> createState() => _SignedOutViewState();
}

class _SignedOutViewState extends ConsumerState<_SignedOutView> {
  bool _busy = false;

  Future<void> _signIn() async {
    setState(() => _busy = true);
    try {
      await ref.read(authServiceProvider).signInWithGoogle();
    } catch (e) {
      debugPrint('Auth: $e');
      if (mounted) showToast(context, 'Sign-in failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(20, 0, 20, widget.bottom),
      children: [
        const _Hero(),
        const SizedBox(height: 26),
        PrimaryButton(
          label: 'Continue with Google',
          width: double.infinity,
          height: 54,
          radius: 27,
          busy: _busy,
          onTap: _signIn,
          leading: Text(
            'G',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: c.accent,
            ),
          ),
        ),
        const SizedBox(height: 10),
        const LegalConsent(),
        const SizedBox(height: 14),
        Text(
          'Signing in is only needed for listening together. '
          'Your music stays on your phone.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            height: 1.45,
            color: c.textPrimary.withValues(alpha: 0.62),
          ),
        ),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 15, color: context.colors.textSecondary),
    ),
  );
}

/// Accent-coloured square with an icon, as in the design's "Start a room".
class _IconTile extends StatelessWidget {
  const _IconTile(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      color: context.colors.accent,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Icon(icon, size: 24, color: const Color(0xFF120E1F)),
  );
}

// ============================================================ not linked

class _LinkView extends ConsumerStatefulWidget {
  const _LinkView({required this.bottom});
  final double bottom;

  @override
  ConsumerState<_LinkView> createState() => _LinkViewState();
}

class _LinkViewState extends ConsumerState<_LinkView> {
  final _input = TextEditingController();
  String? _code;
  DateTime? _expires;
  Timer? _tick;
  bool _creating = false;
  bool _joining = false;

  PairingRepository get _repo => ref.read(pairingRepositoryProvider);

  Duration get _left {
    final e = _expires;
    if (e == null) return Duration.zero;
    final d = e.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  void _fail(Object e) {
    debugPrint('Pairing: $e');
    if (!mounted) return;
    showToast(
      context,
      e is PairingError
          ? e.message
          : 'Something went wrong. Check your internet.',
    );
  }

  Future<void> _create() async {
    final user = ref.read(authUserProvider).value;
    if (user == null) return;
    setState(() => _creating = true);
    try {
      final code = await _repo.createCode(user);
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted || _left == Duration.zero) timer.cancel();
        if (mounted) setState(() {});
      });
      setState(() {
        _code = code;
        _expires = DateTime.now().add(PairingRepository.codeLifetime);
      });
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _cancel() async {
    final code = _code;
    _tick?.cancel();
    setState(() {
      _code = null;
      _expires = null;
    });
    if (code != null) {
      try {
        await _repo.cancelCode(code);
      } catch (_) {}
    }
  }

  Future<void> _join() async {
    final user = ref.read(authUserProvider).value;
    if (user == null) return;
    FocusScope.of(context).unfocus();
    setState(() => _joining = true);
    try {
      await _repo.redeem(_input.text, user);
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(20, 0, 20, widget.bottom),
      children: [
        const _Hero(),
        const SizedBox(height: 22),
        PopIn(index: 1, child: _inviteCard(c)),
        const SizedBox(height: 14),
        PopIn(index: 2, child: _joinCard(c)),
        const SizedBox(height: 14),
        const PopIn(index: 3, child: JamCard()),
        const SizedBox(height: 18),
        Text(
          'You only link once. After that, starting is one tap.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.45, color: c.textSecondary),
        ),
      ],
    );
  }

  Widget _inviteCard(RippleColors c) {
    final code = _code;
    final left = _left;

    // No code yet → a single tappable row
    if (code == null) {
      return GestureDetector(
        onTap: _creating ? null : _create,
        child: Glass(
          radius: 24,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const _IconTile(RippleIcons.add),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Invite your partner',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Get a code to send them',
                      style: TextStyle(fontSize: 13, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              _creating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: GlassProgressIndicator.circular(
                        size: 18,
                        strokeWidth: 2,
                      ),
                    )
                  : Icon(RippleIcons.chevronRight, color: c.textSecondary),
            ],
          ),
        ),
      );
    }

    final expired = left == Duration.zero;
    final mmss =
        '${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}';
    final pretty = '${code.substring(0, 3)}·${code.substring(3)}'; // K7P·3QX

    return Glass(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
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
                      'Your code',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      pretty,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 3.6,
                        color: expired ? c.textSecondary : c.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (!expired)
                GestureDetector(
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (mounted) showToast(context, 'Code copied');
                  },
                  child: Inset(
                    tone: InsetTone.raised,
                    radius: 22,
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(RippleIcons.copy, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Copy',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  expired ? 'This code expired' : 'Expires in $mmss',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ),
              GestureDetector(
                onTap: expired ? _create : _cancel,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    expired ? 'New code' : 'Cancel',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _joinCard(RippleColors c) {
    return Glass(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Join with a code',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Inset(
                  height: 50,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: TextField(
                    controller: _input,
                    maxLength: 6,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                      _UpperCase(),
                    ],
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.4,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      counterText: '',
                      contentPadding: EdgeInsets.zero,
                      hintText: 'ABC123',
                      hintStyle: TextStyle(
                        color: c.textSecondary.withValues(alpha: 0.6),
                      ),
                    ),
                    onSubmitted: (_) => _join(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              PrimaryButton(
                label: 'Join',
                width: 84,
                busy: _joining,
                onTap: _join,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}

// ============================================================ linked

class _PairedView extends ConsumerWidget {
  const _PairedView({
    required this.pairing,
    required this.bottom,
    this.showTitle = true,
  });
  final Pairing pairing;
  final double bottom;
  final bool
  showTitle; // the tab shows a big title; the pushed screen has its own header

  static const _months = [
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

  Future<void> _unlink(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Unlink from ${pairing.partner.name}?',
      message: 'You can link again any time with a new code.',
      action: 'Unlink',
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(pairingRepositoryProvider).unpair(pairing.id);
    } catch (e) {
      debugPrint('Pairing: $e');
      if (context.mounted) {
        showToast(context, 'Couldn\'t unlink. Check your internet.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final me = ref.watch(authUserProvider).value;
    final since = pairing.since;
    final partnerFirst = pairing.partner.name.split(' ').first;

    // Light layout: one compact header (who you're linked with, and a •••
    // menu for Unlink) and the live session as the main card. Fewer, flat
    // surfaces, so switching to this tab is instant.
    return SingleChildScrollView(
      primary: false,
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showTitle) ...[
            Text('Together', style: Theme.of(context).textTheme.headlineLarge),
            const SizedBox(height: 16),
          ],

          // ---- The two of you
          Glass(
            radius: 26,
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: [
                // Your photos, overlapping
                SizedBox(
                  width: 82,
                  height: 50,
                  child: Stack(
                    children: [
                      _Ringed(
                        child: Avatar(
                          name: me?.displayName ?? 'You',
                          photo: me?.photoURL,
                          size: 46,
                        ),
                      ),
                      Positioned(
                        left: 32,
                        child: _Ringed(
                          child: Avatar(
                            name: pairing.partner.name,
                            photo: pairing.partner.photo,
                            size: 46,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'You & $partnerFirst',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: c.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              since == null
                                  ? 'Linked'
                                  : 'Linked since ${since.day} ${_months[since.month - 1]}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: c.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // ••• → Unlink (rarely used, so it doesn't need a big button)
                Builder(
                  builder: (button) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showActionSheet(
                      context,
                      title: 'Linked with ${pairing.partner.name}',
                      actions: [
                        sheetAction(
                          RippleIcons.link,
                          'Unlink',
                          () => _unlink(context, ref),
                          destructive: true,
                        ),
                      ],
                    ),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Icon(
                          RippleIcons.more,
                          size: 22,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ---- Start / join / connected: the main card
          PopIn(index: 1, child: _SessionCard(partnerFirst: partnerFirst)),
          const SizedBox(height: 14),
          const PopIn(index: 2, child: JamCard()),
        ],
      ),
    );
  }
}

/// A thin ring around an avatar, so overlapping photos stay distinct.
class _Ringed extends StatelessWidget {
  const _Ringed({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: pageBackground(context), width: 2),
    ),
    child: child,
  );
}

/// The Listen Together session: start, join, or see the live connection.
class _SessionCard extends ConsumerStatefulWidget {
  const _SessionCard({required this.partnerFirst});
  final String partnerFirst;

  @override
  ConsumerState<_SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends ConsumerState<_SessionCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      debugPrint('Together: $e');
      if (mounted) {
        showToast(
          context,
          e is StateError
              ? e.message
              : 'Couldn\'t connect. Check your internet.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final me = ref.watch(authUserProvider).value?.uid;
    final session = ref.watch(togetherProvider);
    final doc = ref.watch(sessionDocProvider).value;
    final controller = ref.read(togetherProvider.notifier);
    final name = widget.partnerFirst;

    // This phone is in a session: show its live state.
    if (session != null) {
      final link = session.link;
      final sync = session.sync;
      return ListenableBuilder(
        listenable: Listenable.merge([
          link.status,
          link.reconnecting,
          link.rttMs,
          sync.transfer,
          sync.holding,
          sync.gapMs,
          sync.sharedTitle,
          sync.partnerCanControl,
        ]),
        builder: (context, _) {
          final rtt = link.rttMs.value;
          final progress = sync.transfer.value;
          final gap = sync.gapMs.value;
          final shared = sync.sharedTitle.value;
          // What the "connected" line says, from most to least important.
          final connectedLine = link.isHost && sync.holding.value
              ? (progress == null
                    ? 'Waiting for $name, then you both start'
                    : 'Waiting for $name · ${(progress * 100).round()}% sent')
              : progress != null
              ? (link.isHost
                    ? 'Sending the song to $name · ${(progress * 100).round()}%'
                    : 'Getting the song · ${(progress * 100).round()}%')
              : shared != null
              ? '♪ $shared${gap == null ? '' : ' · in sync (${gap.abs()} ms)'}'
              : link.isHost
              ? 'Play any song and $name will hear it too'
              : 'Waiting for $name\'s song…';
          final (title, subtitle, icon) = switch (link.status.value) {
            LinkStatus.waiting when session.again => (
              'Waiting for $name…',
              'You lost touch. $name joins again as soon as their phone '
                  'is back.',
              RippleIcons.waiting,
            ),
            LinkStatus.connected when link.reconnecting.value => (
              'Reconnecting…',
              'You lost touch for a moment. The music keeps playing.',
              RippleIcons.syncing,
            ),
            LinkStatus.waiting => (
              'Waiting for $name…',
              'Ask them to open Together and tap Join',
              RippleIcons.waiting,
            ),
            LinkStatus.connecting => (
              'Connecting…',
              'Finding the fastest way between your phones',
              RippleIcons.syncing,
            ),
            LinkStatus.connected => (
              'Listening with $name',
              connectedLine + (rtt == null ? '' : '\nConnection $rtt ms'),
              RippleIcons.listening,
            ),
            LinkStatus.failed when link.wasConnected => (
              'Lost touch with $name',
              'Trying again by itself may take a moment. You can also tap '
                  'Try again.',
              RippleIcons.error,
            ),
            LinkStatus.failed => (
              'Couldn\'t connect',
              'One of the networks may be blocking it. Try again or try Wi-Fi.',
              RippleIcons.error,
            ),
            LinkStatus.idle => ('Not connected', '', RippleIcons.link),
          };
          return Glass(
            radius: 24,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Calling out to the other phone.
                    RippleWaves(
                      running:
                          link.status.value == LinkStatus.waiting ||
                          link.status.value == LinkStatus.connecting ||
                          link.reconnecting.value,
                      from: 18,
                      reach: 42,
                      count: 3,
                      period: const Duration(seconds: 3),
                      child: _IconTile(icon),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 13,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                // Host: "She can control playback" (design). Partner: a note
                // when only the host may change the music.
                if (link.status.value == LinkStatus.connected) ...[
                  const SizedBox(height: 12),
                  if (link.isHost)
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$name can control playback',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Play, pause and skip',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        RippleSwitch(
                          value: sync.partnerCanControl.value,
                          onChanged: sync.setPartnerCanControl,
                        ),
                      ],
                    )
                  else
                    Text(
                      sync.partnerCanControl.value
                          ? 'You can play, pause and skip too'
                          : 'Only $name can change the music',
                      style: TextStyle(fontSize: 13, color: c.textSecondary),
                    ),
                ],
                if (progress != null) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      color: c.accent,
                      backgroundColor: c.textPrimary.withValues(alpha: 0.18),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (link.status.value == LinkStatus.failed) ...[
                      Expanded(
                        child: PrimaryButton(
                          label: 'Try again',
                          height: 44,
                          radius: 22,
                          busy: _busy,
                          onTap: () => _run(controller.start),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _run(controller.leave),
                        child: Inset(
                          tone: InsetTone.danger,
                          radius: 22,
                          height: 44,
                          child: Text(
                            'Leave',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: dangerText(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    }

    // The partner started one and is waiting: offer to join.
    final partnerWaiting =
        doc != null &&
        doc['host'] != me &&
        doc['answer'] == null &&
        doc['offer'] != null;

    return GestureDetector(
      onTap: _busy
          ? null
          : () => _run(partnerWaiting ? controller.join : controller.start),
      child: Glass(
        radius: 24,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            _IconTile(partnerWaiting ? RippleIcons.join : RippleIcons.play),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    partnerWaiting
                        ? '$name is waiting for you'
                        : 'Start listening together',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    partnerWaiting
                        ? 'Tap to join'
                        : 'Connect your phone with $name\'s',
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: GlassProgressIndicator.circular(
                  size: 18,
                  strokeWidth: 2,
                ),
              )
            else
              Icon(RippleIcons.chevronRight, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}
