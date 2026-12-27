import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/features/together/data/fine_sync.dart';

void main() {
  test('where the host is, from several messages', () {
    final f = FineSync()..heard(1000, 50000);
    expect(f.hostAt(50500), isNull); // one message isn't enough
    f
      ..heard(2004, 51000)
      ..heard(2998, 52000);
    expect(f.hostAt(53000), 4000);
    f.heard(60000, 53000); // it jumped
    expect(f.hostAt(53000), isNull);
  });

  test('closes a gap exactly, after seeing it twice', () {
    for (final gap in [-300, -60, -25, 25, 60, 300]) {
      final f = FineSync();
      expect(f.correction(gap), isNull);
      final fix = f.correction(gap)!;
      expect((fix.speed - 1).abs(), lessThanOrEqualTo(0.0401));
      final closed = (fix.speed - 1) * fix.time.inMilliseconds;
      expect(closed, closeTo(-gap, 1));
    }
    final f = FineSync();
    expect(f.correction(12), isNull);
    expect(f.correction(12), isNull); // can't be heard
    expect(f.correction(80), isNull); // one odd reading
    expect(f.correction(3), isNull);
  });

  test('the clocks: the fastest trip counts, and a changed clock shows', () {
    final c = ClockOffset()..add(8, 500);
    expect(c.add(200, 580), isFalse); // a slow trip, held up one way
    expect(c.value, 500);
    expect(c.add(10, 2500), isTrue); // two seconds: the clock was set
    expect(c.value, 2500);
  });
}
