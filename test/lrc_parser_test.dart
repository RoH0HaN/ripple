import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/features/lyrics/data/lrc_parser.dart';

void main() {
  test('line-synced lrc', () {
    final l = parseLrc('''
[ar:Abhijeet]
[00:12.50]Suno na suno na
[00:05.00]Intro
[00:20.00][01:20.00]Chorus line
''')!;
    expect(l.synced, true);
    expect(l.lines.map((e) => e.text).toList(), [
      'Intro',
      'Suno na suno na',
      'Chorus line',
      'Chorus line',
    ]);
    expect(l.indexAt(const Duration(seconds: 1)), -1);
    expect(l.indexAt(const Duration(seconds: 13)), 1);
    expect(l.indexAt(const Duration(seconds: 90)), 3);
  });

  test('word-synced lrc', () {
    final l = parseLrc(
      '[00:10.00]<00:10.00>Hum <00:10.40>to <00:10.90>deewane<00:11.80>',
    )!;
    expect(l.lines.single.text, 'Hum to deewane');
    expect(l.lines.single.words.length, 3);
    expect(
      l.lines.single.words[1].start,
      const Duration(seconds: 10, milliseconds: 400),
    );
  });
}
