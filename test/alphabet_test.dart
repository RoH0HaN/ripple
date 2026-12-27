import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/core/utils/alphabet.dart';

List<String> sorted(List<String> titles) => sortedByTitle(titles, (t) => t);

void main() {
  test('A to Z, big and small letters together', () {
    expect(sorted(['banana', 'Cherry', 'apple', 'Bandeya']), [
      'apple',
      'banana',
      'Bandeya',
      'Cherry',
    ]);
  });

  test('numbers, symbols and other scripts come after Z', () {
    expect(sorted(['7 Years', 'Zara', 'তুমি', '???', 'Aaj']), [
      'Aaj',
      'Zara',
      '7 Years',
      '???',
      'তুমি',
    ]);
  });

  test('brackets, quotes and accents in front don\'t matter', () {
    expect(sorted(['Fix You', '(Everything)', 'Élan', '"Dil"', ' Channa']), [
      ' Channa',
      '"Dil"',
      'Élan',
      '(Everything)',
      'Fix You',
    ]);
  });

  test('the same title keeps its order', () {
    final items = [('Hello', 1), ('Adele', 2), ('hello', 3)];
    expect(sortedByTitle(items, (i) => i.$1).map((i) => i.$2), [2, 1, 3]);
  });

  test('letters point to their first song, or the next letter', () {
    final starts = letterStarts(['Aaj', 'Apna', 'Channa', 'Zara', '7 Years']);
    int at(String letter) => starts[indexLetters.indexOf(letter)];
    expect(at('A'), 0);
    expect(at('B'), 2); // no B: on to C
    expect(at('C'), 2);
    expect(at('D'), 3); // on to Z
    expect(at('Z'), 3);
    expect(at('#'), 4);
  });

  test('no songs after a letter: the end of the list', () {
    final starts = letterStarts(['Aaj', 'Apna']);
    expect(starts.first, 0);
    expect(starts.last, 2);
  });

  test('the letter of a song', () {
    final starts = letterStarts(['Apna', 'Aaj', 'Channa', 'Zara', '7 Years']);
    String at(int song) => indexLetters[letterAt(starts, song)];
    expect([for (var i = 0; i < 5; i++) at(i)], ['A', 'A', 'C', 'Z', '#']);
    expect(at(-3), 'A'); // the header is still on screen
  });

  test('the first letter, when there are no songs under A', () {
    final starts = letterStarts(['Channa', 'Zara']);
    expect(indexLetters[letterAt(starts, 0)], 'C');
    expect(indexLetters[letterAt(starts, 1)], 'Z'); // the last song
  });

  test('an empty library', () {
    expect(letterStarts(const []), List.filled(indexLetters.length, 0));
  });

  test('knows whether a list runs from A to Z', () {
    expect(runsAToZ(['Aaj', 'Bandeya', 'Channa', 'Channa', '7 Years']), isTrue);
    expect(runsAToZ(['Channa', 'Aaj', 'Bandeya']), isFalse);
    // One or two letters tell nothing about where you are.
    expect(runsAToZ(['Aaj', 'Aaja', 'Bandeya']), isFalse);
    expect(runsAToZ(const []), isFalse);
  });
}
