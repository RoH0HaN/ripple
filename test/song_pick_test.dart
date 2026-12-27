import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/features/library/song_options_sheet.dart'
    show addedMessage;
import 'package:ripple/features/library/song_pick.dart';

void main() {
  test('keeps the order you tapped, and stays on when nothing is left', () {
    final pick = SongPick();
    expect(pick.on, isFalse);
    pick.toggle(1); // not selecting: does nothing
    expect(pick.value, isNull);

    pick.start(5);
    pick.toggle(2);
    pick.toggle(9);
    pick.toggle(1);
    expect(pick.value!.toList(), [5, 2, 9, 1]);
    pick.toggle(2);
    expect(pick.value!.toList(), [5, 9, 1]);
    pick.toggle(2); // again: now it comes last
    expect(pick.value!.toList(), [5, 9, 1, 2]);

    for (final id in [5, 9, 1, 2]) {
      pick.toggle(id);
    }
    expect(pick.on, isTrue);
    expect(pick.value, isEmpty);
    pick.stop();
    expect(pick.on, isFalse);
  });

  test('All adds to what you had, and None takes only those out', () {
    final pick = SongPick()..start(7);
    pick.toggleAll([1, 2, 3]); // the results of a search
    expect(pick.value!.toList(), [7, 1, 2, 3]);
    expect(pick.hasAll([1, 2, 3]), isTrue);
    expect(pick.hasAll([1, 2, 4]), isFalse);
    expect(pick.hasAll(const []), isFalse);
    pick.toggleAll([1, 2, 3]);
    expect(pick.value!.toList(), [7]);
  });

  test('tells you when something changed', () {
    final pick = SongPick();
    var told = 0;
    pick.addListener(() => told++);
    pick.start(1);
    pick.toggle(2);
    pick.toggle(2);
    pick.stop();
    pick.stop(); // already stopped
    expect(told, 4);
  });

  test('what was added to the playlist, in words', () {
    expect(addedMessage('Rain', 1, 1), 'Added to Rain');
    expect(addedMessage('Rain', 0, 1), 'Already in Rain');
    expect(addedMessage('Rain', 3, 3), 'Added 3 songs to Rain');
    expect(
      addedMessage('Rain', 1, 2),
      'Added 1 song to Rain, 1 was already there',
    );
    expect(
      addedMessage('Rain', 3, 5),
      'Added 3 songs to Rain, 2 were already there',
    );
    expect(addedMessage('Rain', 0, 4), 'All 4 are already in Rain');
  });
}
