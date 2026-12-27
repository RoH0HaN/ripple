/// The sums behind keeping two phones on the same beat (plain Dart, so it's
/// easy to test). Listen Together's and Jam's engines each have their own.
///
/// The host says "I'm at this position, at this time" every second. While it
/// plays, position minus time stays the same, so several messages together
/// tell more exactly where it is than any single one.
class FineSync {
  final _host = <int>[]; // position minus time, the last few messages

  /// Gaps smaller than this sound like one phone. Closing them would do
  /// more harm than good: each change of speed is a small disturbance too.
  static const closeEnough = 18;

  /// Bigger than this: one jump is nicer than a long catching up.
  static const tooFar = 400;

  /// A new song, a pause, a jump: what was heard before doesn't count.
  void reset() {
    _host.clear();
    _last = null;
  }

  /// The host's "I'm at [pos], at [at]" (both in ms, on its clock).
  void heard(int pos, int at) {
    final line = pos - at;
    // It moved (a seek, or its sound came on a bit later): start afresh.
    if (_host.isNotEmpty && (line - median(_host)).abs() > 40) reset();
    _host.add(line);
    if (_host.length > 5) _host.removeAt(0);
  }

  /// Where the host is at [time] on its clock. null until two messages
  /// agree.
  int? hostAt(int time) => _host.length < 2 ? null : median(_host) + time;

  int? _last;

  /// [gap]: how far this phone is ahead (ms). How to close it: play at
  /// [speed] for [time], then normally again. null = leave it. A gap has to
  /// be seen twice, so one odd reading changes nothing.
  ({double speed, Duration time})? correction(int gap) {
    final last = _last;
    _last = gap;
    if (gap.abs() <= closeEnough) return null;
    if (last == null || (gap - last).abs() > 15) return null;
    _last = null; // after this one, look afresh
    // About 2 seconds, never more than 4 % off: you can't hear that.
    final rate = (gap.abs() / 2000).clamp(0.006, 0.04);
    return (
      speed: gap > 0 ? 1 - rate : 1 + rate,
      time: Duration(milliseconds: (gap.abs() / rate).round()),
    );
  }

  static int median(List<int> values) {
    final sorted = [...values]..sort();
    return sorted[sorted.length ~/ 2];
  }
}

/// The other phone's clock minus this one's, from the pings. The fastest
/// round trip of the last 5 minutes counts: the faster the trip, the less
/// one direction can have been held up more than the other.
class ClockOffset {
  final _recent = <(int rtt, int offset)>[];

  int get value => _value;
  int _value = 0;

  /// true = one of the clocks was changed (Android sets it by itself now and
  /// then, often right after airplane mode).
  bool add(int rtt, int offset) {
    if (rtt < 0) return false; // changed during this very ping
    var changed = false;
    if (_recent.isNotEmpty) {
      final best = _best();
      // Slow trips can't explain a difference this big.
      if ((offset - best.$2).abs() > (rtt + best.$1) / 2 + 15) {
        _recent.clear();
        changed = true;
      }
    }
    _recent.add((rtt, offset));
    if (_recent.length > 300) _recent.removeAt(0);
    _value = _best().$2;
    return changed;
  }

  (int, int) _best() {
    var best = _recent.first;
    for (final r in _recent) {
      if (r.$1 < best.$1) best = r;
    }
    return best;
  }
}
