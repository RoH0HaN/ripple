import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/core/update/updater.dart';

void main() {
  test('a newer version', () {
    expect(isNewer('1.0.16', than: '1.0.15'), isTrue);
    expect(isNewer('1.10.0', than: '1.9.3'), isTrue);
    expect(isNewer('1.0.15', than: '1.0.15'), isFalse);
    expect(isNewer('1.0.9', than: '1.0.15'), isFalse);
  });

  test('the checksum GitHub gives', () {
    final hex = 'ab' * 32;
    expect(sha256Of('sha256:$hex'), hex);
    expect(sha256Of('md5:$hex'), isNull);
    expect(sha256Of('sha256:abc'), isNull);
    expect(sha256Of(null), isNull);
  });

  test('what\'s new, without the lines about the project', () {
    const notes = '''
## What's new
- A-Z library with letter bar
- README: Jam, shared queue, new banner. Policy dates
- **Listen Together**: start together
- Worker: limit wrong promo codes
- A-Z library with letter bar

**Full Changelog**: https://github.com/x/y
''';
    expect(updateHighlights(notes), [
      'A-Z library with letter bar',
      'Listen Together: start together',
    ]);
    expect(updateHighlights(''), isEmpty);
  });

  test('one message that lists things becomes a list', () {
    expect(
      updateHighlights('- New look, A-Z library, faster dialogs, and fixes'),
      ['New look', 'A-Z library', 'Faster dialogs', 'Fixes'],
    );
    expect(updateHighlights('- Sleep timer, equalizer'), [
      'Sleep timer, equalizer',
    ]);
  });

  test('"Later" waits a day, but not for a newer version', () {
    final then = DateTime(2026, 12, 24, 10);
    final later = '1.0.17|${then.millisecondsSinceEpoch}';
    DateTime after(int hours) => then.add(Duration(hours: hours));
    expect(mayOfferUpdate('1.0.17', null, then), isTrue);
    expect(mayOfferUpdate('1.0.17', later, after(3)), isFalse);
    expect(mayOfferUpdate('1.0.17', later, after(24)), isTrue);
    expect(mayOfferUpdate('1.0.18', later, after(3)), isTrue);
    expect(mayOfferUpdate('1.0.17', 'broken', after(3)), isTrue);
  });
}
