import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassProgressIndicator;
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/pop_in.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_waves.dart';
import '../../core/widgets/slide_up_route.dart';
import '../../core/widgets/surfaces.dart';
import '../auth/auth_providers.dart';
import '../player/glow_providers.dart';
import '../player/player_providers.dart';
import 'data/peer_link.dart';
import 'jam_providers.dart';
import 'jam_scan_screen.dart';

/// Jam: start one, join one, or see the one you're in.
class JamScreen extends ConsumerWidget {
  const JamScreen({super.key});

  static Route<void> route() => slideUpRoute(const JamScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final jam = ref.watch(jamProvider);
    final user = ref.watch(authUserProvider).value;
    final bottom = MediaQuery.paddingOf(context).bottom + 28;

    final Widget body;
    if (user == null) {
      body = const _Message(
        icon: RippleIcons.jam,
        text: 'Sign in on the Together tab to start or join a Jam.',
      );
    } else if (jam == null) {
      body = _StartOrJoin(bottom: bottom);
    } else {
      // Rebuild on everything inside the Jam (people, status…).
      body = ListenableBuilder(
        listenable: jam,
        builder: (context, _) => jam.isHost
            ? _HostView(jam: jam, bottom: bottom)
            : _GuestView(jam: jam, bottom: bottom),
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
                        'Jam',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 44),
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

// ======================================================= start or join

class _StartOrJoin extends ConsumerStatefulWidget {
  const _StartOrJoin({required this.bottom});
  final double bottom;

  @override
  ConsumerState<_StartOrJoin> createState() => _StartOrJoinState();
}

class _StartOrJoinState extends ConsumerState<_StartOrJoin> {
  final _code = TextEditingController();
  bool _starting = false;
  bool _joining = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    try {
      await ref.read(jamProvider.notifier).start();
      HapticFeedback.mediumImpact();
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          e is JamException
              ? e.message
              : 'Couldn\'t start a Jam. Check your internet.',
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final code = await Navigator.of(context).push(JamScanScreen.route());
    if (code == null || !mounted) return;
    _code.text = code;
    await _join();
  }

  Future<void> _join() async {
    FocusScope.of(context).unfocus();
    setState(() => _joining = true);
    try {
      await ref.read(jamProvider.notifier).join(_code.text);
      HapticFeedback.mediumImpact();
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          e is JamException
              ? e.message
              : 'Couldn\'t join. Check your internet.',
        );
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(20, 8, 20, widget.bottom),
      children: [
        const _JamHero(),
        const SizedBox(height: 24),

        // ---- Start
        PopIn(
          index: 1,
          child: GestureDetector(
            onTap: _starting ? null : _start,
            child: Glass(
              radius: 24,
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const _Tile(RippleIcons.jam),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Start a Jam',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'You play the music. Friends join with a code.',
                          style: TextStyle(
                            fontSize: 13,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _starting
                      ? const GlassProgressIndicator.circular(
                          size: 18,
                          strokeWidth: 2,
                        )
                      : Icon(RippleIcons.chevronRight, color: c.textSecondary),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // ---- Join
        PopIn(
          index: 2,
          child: Glass(
            radius: 24,
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Join a Jam',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  'Scan the QR on the host\'s phone, or type its code.',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _scan,
                  child: Container(
                    height: 50,
                    decoration: BoxDecoration(
                      color: c.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: c.accent.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(RippleIcons.qrScan, size: 20, color: c.accent),
                        const SizedBox(width: 8),
                        Text(
                          'Scan QR code',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: c.textPrimary.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: c.glassEdge),
                        ),
                        child: TextField(
                          controller: _code,
                          maxLength: 6,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp('[A-Za-z0-9]'),
                            ),
                            TextInputFormatter.withFunction(
                              (_, v) => v.copyWith(text: v.text.toUpperCase()),
                            ),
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
          ),
        ),
        const SizedBox(height: 20),
        const _Facts(),
      ],
    );
  }
}

class _JamHero extends StatelessWidget {
  const _JamHero();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        // Room for the ripples: the list cuts off what sticks out of it.
        const SizedBox(height: 40),
        RippleWaves(
          from: 38,
          reach: 90,
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  c.accent.withValues(alpha: 0.45),
                  c.accent.withValues(alpha: 0.08),
                ],
              ),
              border: Border.all(color: c.accent.withValues(alpha: 0.5)),
            ),
            child: Icon(RippleIcons.jam, size: 38, color: c.textPrimary),
          ),
        ),
        const SizedBox(height: 34),
        Text(
          'Jam with friends',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'Everyone hears the same song at the same moment, on their own phone.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.4, color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget fact(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 17, color: c.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          fact(
            RippleIcons.wifi,
            'Best on the same Wi-Fi, or on the host\'s hotspot',
          ),
          fact(
            RippleIcons.listening,
            'Also works on mobile data (4G or 5G) when the networks allow a direct '
            'connection. That depends on the network, not on the phone or the carrier\'s speed. '
            'Songs then use mobile data.',
          ),
          fact(RippleIcons.jam, 'Up to $kJamMaxGuests friends, plus the host'),
          fact(
            RippleIcons.playlistAdd,
            'Friends can add songs from their own library',
          ),
          fact(
            RippleIcons.check,
            'Free. Songs go straight from phone to phone, never through a server',
          ),
        ],
      ),
    );
  }
}

// ================================================================ host

class _HostView extends ConsumerWidget {
  const _HostView({required this.jam, required this.bottom});
  final JamSession jam;
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final code = jam.code;
    final pretty = '${code.substring(0, 3)} ${code.substring(3)}';
    final playing = ref.watch(currentItemProvider).value;
    final me = ref.watch(authUserProvider).value;

    return ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottom),
      children: [
        // ---- The code
        PopIn(
          child: Glass(
            radius: 28,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              children: [
                Text(
                  'JAM CODE',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                // Friends scan this from Together → Jam → Scan QR code.
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: QrImageView(
                    data: '$kJamQrPrefix$code',
                    size: 176,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.circle,
                      color: Color(0xFF120E1F),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.circle,
                      color: Color(0xFF120E1F),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    HapticFeedback.lightImpact();
                    showToast(context, 'Code copied', icon: RippleIcons.copy);
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        pretty,
                        style: TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 4,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(RippleIcons.copy, size: 20, color: c.accent),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Friends open Together → Jam and scan this, or type the code.\n'
                  'Same Wi-Fi or your hotspot works best; mobile data often works too.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // ---- Now playing
        PopIn(
          index: 1,
          child: _NowCard(
            line: playing == null
                ? 'Play anything: everyone hears it'
                : 'Playing "${playing.title}" for everyone',
            sub: playing?.extras?['addedBy'] is String
                ? 'Added by ${playing!.extras!['addedBy']}'
                : null,
          ),
        ),

        // ---- People
        const SectionLabel('In this Jam', top: 22),
        PopIn(
          index: 2,
          child: Glass(
            radius: 22,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                _PersonRow(
                  name: '${me?.displayName ?? 'You'} (you)',
                  photo: me?.photoURL,
                  line: 'Host',
                  color: c.accent,
                ),
                for (final g in jam.guests)
                  ListenableBuilder(
                    listenable: Listenable.merge([
                      g.link.status,
                      g.link.reconnecting,
                      g.sync.transfer,
                    ]),
                    builder: (context, _) {
                      final s = g.link.status.value;
                      final t = g.sync.transfer.value;
                      final (line, color) = switch (s) {
                        LinkStatus.connected when g.link.reconnecting.value => (
                          'Reconnecting…',
                          const Color(0xFFFFB020),
                        ),
                        LinkStatus.connected when t != null => (
                          'Sending the song · ${(t * 100).round()} %',
                          const Color(0xFFFFB020),
                        ),
                        LinkStatus.connected => ('In sync', c.accent),
                        LinkStatus.failed => ('Couldn\'t connect', c.danger),
                        _ => ('Connecting…', const Color(0xFFFFB020)),
                      };
                      return _PersonRow(
                        name: g.name,
                        photo: g.photo,
                        line: line,
                        color: color,
                        onRemove: () =>
                            ref.read(jamProvider.notifier).removeGuest(g.uid),
                      );
                    },
                  ),
                if (jam.guests.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'No one yet. Share the code!',
                      style: TextStyle(fontSize: 13, color: c.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        _EndButton(
          label: 'End Jam',
          onTap: () => ref.read(jamProvider.notifier).leave(),
        ),
      ],
    );
  }
}

// =============================================================== guest

class _GuestView extends ConsumerWidget {
  const _GuestView({required this.jam, required this.bottom});
  final JamSession jam;
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final host = jam.hostName.split(' ').first;
    final controller = ref.read(jamProvider.notifier);

    // The ends: no more Jam to show.
    if (jam.status == JamStatus.full ||
        jam.status == JamStatus.ended ||
        jam.status == JamStatus.failed) {
      final (title, text) = switch (jam.status) {
        JamStatus.full => (
          'This Jam is full',
          'It already has ${kJamMaxGuests + 1} phones.',
        ),
        JamStatus.ended => (
          'The Jam has ended',
          '$host ended it, or you were removed.',
        ),
        _ => (
          'Couldn\'t reach $host\'s phone',
          'Your networks didn\'t allow a direct connection (this happens on some mobile '
              'networks). Join the same Wi-Fi as $host, or $host\'s hotspot, and try again.',
        ),
      };
      return ListView(
        primary: false,
        padding: EdgeInsets.fromLTRB(20, 40, 20, bottom),
        children: [
          Icon(
            jam.status == JamStatus.failed ? RippleIcons.wifi : RippleIcons.jam,
            size: 44,
            color: c.textSecondary,
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.4, color: c.textSecondary),
          ),
          const SizedBox(height: 24),
          if (jam.status == JamStatus.failed)
            PrimaryButton(
              label: 'Try again',
              onTap: () async {
                final code = jam.code;
                try {
                  await controller.join(code);
                } catch (e) {
                  if (context.mounted) showToast(context, '$e');
                }
              },
            ),
          const SizedBox(height: 10),
          _EndButton(label: 'Close', onTap: controller.leave, quiet: true),
        ],
      );
    }

    final sync = jam.sync;
    return ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottom),
      children: [
        // ---- Whose Jam
        PopIn(
          child: Glass(
            radius: 28,
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            child: Column(
              children: [
                RippleWaves(
                  // Knocking, connecting or finding each other again.
                  running:
                      jam.status == JamStatus.waiting ||
                      jam.status == JamStatus.connecting ||
                      jam.reconnecting,
                  from: 28,
                  reach: 54,
                  count: 3,
                  period: const Duration(seconds: 3),
                  child: Avatar(
                    name: jam.hostName,
                    photo: jam.hostPhoto,
                    size: 64,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '$host\'s Jam',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color:
                            jam.status == JamStatus.connected &&
                                !jam.reconnecting
                            ? c.accent
                            : const Color(0xFFFFB020),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(switch (jam.status) {
                      JamStatus.connected when jam.reconnecting =>
                        'Reconnecting… the music keeps playing',
                      _ when jam.rejoining => 'Reconnecting to $host\'s phone…',
                      JamStatus.connected => 'Connected · code ${jam.code}',
                      JamStatus.waiting => 'Knocking…',
                      _ => 'Connecting to $host\'s phone…',
                    }, style: TextStyle(fontSize: 13, color: c.textSecondary)),
                  ],
                ),
                const SizedBox(height: 16),
                _Faces(people: jam.people),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // ---- What's playing
        if (sync != null)
          PopIn(
            index: 1,
            child: ValueListenableBuilder<double?>(
              valueListenable: sync.transfer,
              builder: (context, t, _) => ValueListenableBuilder<String?>(
                valueListenable: sync.sharedTitle,
                builder: (context, title, _) => _NowCard(
                  line: t != null
                      ? 'Getting the song · ${(t * 100).round()} %'
                      : title != null
                      ? 'Playing "$title"'
                      : 'Waiting for $host to play something',
                ),
              ),
            ),
          ),
        const SizedBox(height: 14),

        // ---- How to add songs
        PopIn(
          index: 2,
          child: Glass(
            radius: 22,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const _Tile(RippleIcons.playlistAdd),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Add your songs: tap any song in your library, or Play on a playlist. $host decides the order.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        _EndButton(label: 'Leave Jam', onTap: controller.leave),
      ],
    );
  }
}

// ======================================================== small pieces

class _Faces extends StatelessWidget {
  const _Faces({required this.people});
  final List<JamPerson> people;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 10,
      children: [
        for (final p in people)
          SizedBox(
            width: 56,
            child: Column(
              children: [
                Avatar(name: p.name, photo: p.photo, size: 40),
                const SizedBox(height: 4),
                Text(
                  p.name.split(' ').first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.name,
    required this.photo,
    required this.line,
    required this.color,
    this.onRemove,
  });
  final String name;
  final String? photo;
  final String line;
  final Color color;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      height: 62,
      child: Row(
        children: [
          Avatar(name: name, photo: photo, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onRemove != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                showActionSheetConfirm(context, name, onRemove!);
              },
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  RippleIcons.close,
                  size: 18,
                  color: c.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Remove Riya from the Jam?"
Future<void> showActionSheetConfirm(
  BuildContext context,
  String name,
  VoidCallback onRemove,
) async {
  final first = name.split(' ').first;
  final ok = await confirm(
    context,
    title: 'Remove $first?',
    message:
        '$first will stop hearing the music. They can join again with the code.',
    action: 'Remove',
  );
  if (ok) onRemove();
}

class _NowCard extends StatelessWidget {
  const _NowCard({required this.line, this.sub});
  final String line;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Glass(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const _Tile(RippleIcons.listening),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (sub != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    sub!,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.icon);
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

class _EndButton extends StatelessWidget {
  const _EndButton({
    required this.label,
    required this.onTap,
    this.quiet = false,
  });
  final String label;
  final VoidCallback onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = quiet ? c.textPrimary : c.danger;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.mediumImpact();
        onTap();
      },
      child: Container(
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: c.textSecondary),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
