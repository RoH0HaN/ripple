import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart' show MethodChannel;

import '../../core/database/database_provider.dart';
import 'player_providers.dart';

/// The five bands we show, in Hz. Phones have their own bands (often these
/// same five); we map ours onto theirs by frequency.
const kEqFrequencies = [60.0, 230.0, 910.0, 3600.0, 14000.0];

/// How far a band can go, in dB (each phone has its own limit, usually ±15).
const kEqMaxDb = 12.0;

enum EqPreset {
  flat('Flat', [0, 0, 0, 0, 0]),
  bassBoost('Bass boost', [6, 4, 0, 0, 0]),
  bassReducer('Less bass', [-6, -3, 0, 0, 0]),
  treble('Treble boost', [0, 0, 0, 3, 6]),
  vocal('Vocal', [-2, 0, 4, 3, 0]),
  pop('Pop', [-1, 2, 4, 2, -1]),
  rock('Rock', [5, 2, -2, 2, 5]),
  electronic('Electronic', [5, 2, 0, 2, 4]),
  acoustic('Acoustic', [3, 1, 1, 2, 2]),
  custom('Custom', [0, 0, 0, 0, 0]);

  const EqPreset(this.label, this.gains);
  final String label;
  final List<double> gains;
}

class EqState {
  const EqState({
    this.enabled = false,
    this.preset = EqPreset.flat,
    this.custom = const [0, 0, 0, 0, 0],
  });

  final bool enabled;
  final EqPreset preset;
  final List<double> custom; // your own bands, kept when you try presets

  List<double> get gains => preset == EqPreset.custom ? custom : preset.gains;

  /// For Settings: "Off", "Bass boost", "Custom"…
  String get label => enabled ? preset.label : 'Off';

  EqState copyWith({bool? enabled, EqPreset? preset, List<double>? custom}) =>
      EqState(
        enabled: enabled ?? this.enabled,
        preset: preset ?? this.preset,
        custom: custom ?? this.custom,
      );
}

final equalizerProvider = NotifierProvider<EqualizerController, EqState>(
  EqualizerController.new,
);

/// Keeps the phone's equalizer in step with what you picked, and saves it.
/// It's yours alone: in Listen Together each phone has its own.
///
/// The equalizer itself lives on the Android side (MainActivity.kt) and is
/// attached to the player's audio session, so it never gets in the way of
/// loading songs. Without that Android code nothing happens, and music
/// plays as usual.
class EqualizerController extends Notifier<EqState> {
  static const _channel = MethodChannel('ripple/equalizer');

  Timer? _save;
  StreamSubscription<int?>? _sessionSub;
  int? _session;
  List<double>? _bands; // the phone's band centres, in Hz
  double _min = -15, _max = 15;
  bool _sending = false, _again = false;

  @override
  EqState build() {
    ref.onDispose(() {
      _save?.cancel();
      _sessionSub?.cancel();
    });
    final player = ref.read(audioHandlerProvider).player;
    _sessionSub = player.androidAudioSessionIdStream.listen((id) {
      if (id != null && id != 0 && id != _session) {
        unawaited(_attach(id));
      }
    });
    unawaited(_load());
    return const EqState();
  }

  Future<void> _load() async {
    final db = ref.read(databaseProvider);
    final on = await db.readValue('eq.on') == 'true';
    final name = await db.readValue('eq.preset');
    final raw = await db.readValue('eq.custom');
    var custom = const <double>[0, 0, 0, 0, 0];
    try {
      if (raw != null) {
        final list = (jsonDecode(raw) as List)
            .map((v) => (v as num).toDouble())
            .toList();
        if (list.length == kEqFrequencies.length) custom = list;
      }
    } catch (_) {}
    state = EqState(
      enabled: on,
      preset: EqPreset.values.firstWhere(
        (p) => p.name == name,
        orElse: () => EqPreset.flat,
      ),
      custom: custom,
    );
    await _apply();
  }

  /// The player has (a new) audio session: put the equalizer on it.
  Future<void> _attach(int session) async {
    _session = session;
    try {
      final r = await _channel.invokeMapMethod<String, Object?>('attach', {
        'session': session,
      });
      if (r == null) return;
      _min = (r['min'] as num).toDouble();
      _max = (r['max'] as num).toDouble();
      _bands = [for (final b in r['bands'] as List) (b as num).toDouble()];
      await _apply();
    } catch (_) {
      // No equalizer on this phone, or the Android side is missing.
    }
  }

  void setEnabled(bool on) => _set(state.copyWith(enabled: on));

  void setPreset(EqPreset p) => _set(state.copyWith(preset: p, enabled: true));

  /// Moving a band makes your own "Custom" setting from where you were.
  void setBand(int i, double db) {
    final gains = [...state.gains]
      ..[i] = db.clamp(-kEqMaxDb, kEqMaxDb).toDouble();
    _set(state.copyWith(preset: EqPreset.custom, custom: gains, enabled: true));
  }

  void reset() => _set(state.copyWith(preset: EqPreset.flat));

  void _set(EqState s) {
    state = s;
    unawaited(_apply());
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), () async {
      final db = ref.read(databaseProvider);
      await db.writeValue('eq.on', '${state.enabled}');
      await db.writeValue('eq.preset', state.preset.name);
      await db.writeValue('eq.custom', jsonEncode(state.custom));
    });
  }

  /// Send the current setting. While dragging, calls come fast: one at a
  /// time, and only the latest is sent next.
  Future<void> _apply() async {
    final bands = _bands;
    if (bands == null) return;
    if (_sending) {
      _again = true;
      return;
    }
    _sending = true;
    try {
      do {
        _again = false;
        final gains = state.gains;
        await _channel.invokeMethod<void>('apply', {
          'enabled': state.enabled,
          'gains': [
            for (final hz in bands)
              _gainAt(gains, hz).clamp(_min, _max).toDouble(),
          ],
        });
      } while (_again);
    } catch (_) {
      // Ignore: the music keeps playing without the equalizer.
    } finally {
      _sending = false;
    }
  }

  /// Our five points, joined smoothly on a log-frequency scale.
  static double _gainAt(List<double> gains, double hz) {
    if (hz <= kEqFrequencies.first) return gains.first;
    if (hz >= kEqFrequencies.last) return gains.last;
    final x = math.log(hz);
    for (var i = 0; i < kEqFrequencies.length - 1; i++) {
      final a = math.log(kEqFrequencies[i]);
      final b = math.log(kEqFrequencies[i + 1]);
      if (x <= b) {
        final t = (x - a) / (b - a);
        return gains[i] + (gains[i + 1] - gains[i]) * t;
      }
    }
    return gains.last;
  }
}
