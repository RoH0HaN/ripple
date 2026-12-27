import 'dart:async';

import 'package:audio_service/audio_service.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/ripple_icons.dart';
import '../library/song_options_sheet.dart';
import '../together/jam_providers.dart';
import 'audio_handler.dart';
import 'player_providers.dart';

/// What the sleep timer is set to: off, a time, or the end of this song.
class SleepTimerState {
  const SleepTimerState({this.endsAt, this.endOfSong = false});
  const SleepTimerState.off() : this();

  final DateTime? endsAt;
  final bool endOfSong;

  bool get on => endsAt != null || endOfSong;

  /// "23 min left", "End of song", or null when off.
  String? get label {
    if (endOfSong) return 'End of song';
    final at = endsAt;
    if (at == null) return null;
    final left = at.difference(DateTime.now());
    if (left.inMinutes >= 1) return '${left.inMinutes + 1} min left';
    return 'Less than a minute';
  }
}

final sleepTimerProvider = NotifierProvider<SleepTimer, SleepTimerState>(
  SleepTimer.new,
);

/// Stops the music after a while, fading it out over the last few seconds.
/// It pauses through the audio handler, so in Listen Together both phones
/// stop (a guest's pause goes to the host, who pauses for both).
class SleepTimer extends Notifier<SleepTimerState> {
  static const _fade = Duration(seconds: 8);

  Timer? _tick;
  StreamSubscription<Duration>? _position;
  StreamSubscription<MediaItem?>? _song;
  String? _songId;
  Duration _lastLeft = Duration.zero;
  double _volume = 1;

  @override
  SleepTimerState build() {
    ref.onDispose(_stopWatching);
    return const SleepTimerState.off();
  }

  RippleAudioHandler get _handler => ref.read(audioHandlerProvider);

  void startFor(Duration duration) {
    _stopWatching();
    state = SleepTimerState(endsAt: DateTime.now().add(duration));
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final at = state.endsAt;
      if (at == null) return;
      final left = at.difference(DateTime.now());
      if (left <= Duration.zero) {
        _fire();
      } else if (left <= _fade) {
        _fadeTo(left.inMilliseconds / _fade.inMilliseconds);
      }
    });
  }

  void startEndOfSong() {
    _stopWatching();
    state = const SleepTimerState(endOfSong: true);
    final h = _handler;
    _songId = h.mediaItem.value?.id;
    _lastLeft = const Duration(hours: 1);
    _position = h.player.positionStream.listen((Duration p) {
      final d = h.player.duration ?? h.mediaItem.value?.duration;
      if (d == null) return;
      _lastLeft = d - p;
      if (_lastLeft <= _fade) {
        _fadeTo(_lastLeft.inMilliseconds / _fade.inMilliseconds);
      }
    });
    _song = h.mediaItem.listen((m) {
      final id = m?.id;
      if (id == _songId) return;
      if (_lastLeft <= const Duration(seconds: 2)) {
        _fire(); // the song ran out: stop here, at the start of the next
      } else {
        // You skipped by hand: wait for the end of this one instead.
        _songId = id;
        _lastLeft = const Duration(hours: 1);
        _fadeTo(1);
      }
    });
  }

  void cancel() {
    _stopWatching();
    state = const SleepTimerState.off();
  }

  Future<void> _fire() async {
    _stopWatching(restoreVolume: false);
    state = const SleepTimerState.off();
    final h = _handler;
    if (ref.read(jamControlsLockedProvider) != null) {
      // A Jam guest can't pause the Jam: leave it, then stop here.
      await ref.read(jamProvider.notifier).leave();
      await h.player.pause();
    } else {
      await h.pause();
    }
    // Back to full volume once it's quiet, for the next time you press play.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _volume = 1;
    await h.player.setVolume(1.0);
  }

  void _fadeTo(double v) {
    v = v.clamp(0.0, 1.0);
    if ((v - _volume).abs() < 0.02) return;
    _volume = v;
    unawaited(
      _handler.player.setVolume(v * v),
    ); // eased: sounds more even to the ear
  }

  void _stopWatching({bool restoreVolume = true}) {
    _tick?.cancel();
    _tick = null;
    _position?.cancel();
    _position = null;
    _song?.cancel();
    _song = null;
    if (restoreVolume && _volume != 1) {
      _volume = 1;
      unawaited(_handler.player.setVolume(1.0));
    }
  }
}

/// The "Sleep timer" row for a menu, showing what it's set to.
SheetAction sleepTimerAction(BuildContext context, WidgetRef ref) {
  final label = ref.read(sleepTimerProvider).label;
  return sheetAction(
    RippleIcons.sleep,
    label == null ? 'Sleep timer' : 'Sleep timer · $label',
    () => showSleepTimer(context, ref),
  );
}

Future<void> showSleepTimer(BuildContext context, WidgetRef ref) {
  final timer = ref.read(sleepTimerProvider.notifier);
  final now = ref.read(sleepTimerProvider);
  void set(Duration d, String text) {
    timer.startFor(d);
    showToast(context, 'Music stops in $text', icon: RippleIcons.sleep);
  }

  return showActionSheet(
    context,
    title: 'Sleep timer',
    message: now.on ? 'Set: ${now.label}' : 'Stop the music after…',
    actions: [
      sheetAction(
        RippleIcons.sleep,
        '15 minutes',
        () => set(const Duration(minutes: 15), '15 min'),
      ),
      sheetAction(
        RippleIcons.sleep,
        '30 minutes',
        () => set(const Duration(minutes: 30), '30 min'),
      ),
      sheetAction(
        RippleIcons.sleep,
        '45 minutes',
        () => set(const Duration(minutes: 45), '45 min'),
      ),
      sheetAction(
        RippleIcons.sleep,
        '1 hour',
        () => set(const Duration(hours: 1), '1 hour'),
      ),
      sheetAction(RippleIcons.sleep, 'End of this song', () {
        timer.startEndOfSong();
        showToast(
          context,
          'Music stops after this song',
          icon: RippleIcons.sleep,
        );
      }),
      if (now.on)
        sheetAction(RippleIcons.close, 'Turn off timer', () {
          timer.cancel();
          showToast(context, 'Sleep timer off');
        }, destructive: true),
    ],
  );
}

/// Shown on Now Playing while a sleep timer is set: a live countdown.
/// Tap it to change or turn off the timer; it slides away when it ends.
class SleepTimerPill extends ConsumerStatefulWidget {
  const SleepTimerPill({super.key});

  @override
  ConsumerState<SleepTimerPill> createState() => _SleepTimerPillState();
}

class _SleepTimerPillState extends ConsumerState<SleepTimerPill> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  // Redraw every second only while a countdown is showing.
  void _ticking(bool on) {
    if (on && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!on) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final timer = ref.watch(sleepTimerProvider);
    _ticking(timer.endsAt != null);
    final c = context.colors;

    String? text;
    if (timer.endOfSong) {
      text = 'After this song';
    } else if (timer.endsAt case final at?) {
      var left = at.difference(DateTime.now());
      if (left.isNegative) left = Duration.zero;
      final h = left.inHours;
      final m = left.inMinutes
          .remainder(60)
          .toString()
          .padLeft(h > 0 ? 2 : 1, '0');
      final s = left.inSeconds.remainder(60).toString().padLeft(2, '0');
      text = h > 0 ? '$h:$m:$s left' : '$m:$s left';
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(
            scale: Tween(begin: 0.85, end: 1.0).animate(a),
            child: child,
          ),
        ),
        child: text == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                key: const ValueKey('sleep'),
                padding: const EdgeInsets.only(top: 10),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showSleepTimer(context, ref),
                  child: Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    decoration: BoxDecoration(
                      color: c.glass,
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: c.accent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RippleIcon(
                          RippleIcons.sleep,
                          size: 16,
                          color: c.accent,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          'Sleep · $text',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
