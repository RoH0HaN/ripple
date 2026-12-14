import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/features/lyrics/data/ttml_parser.dart';

void main() {
  test('line-timed ttml (real file)', () {
    final l = parseTtml('''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Line"><body dur="5:19.298">
<div begin="27.071" end="43.255"><p begin="27.071" end="31.576" itunes:key="L1">Tumne na jaana ke main deewana</p><p begin="32.336" end="36.994" itunes:key="L2">Lekar aaya hu dil ka nazrana</p></div>
<div begin="43.990" end="1:00.415"><p begin="54.842" end="1:00.415" itunes:key="L6">Suno na suno na sun lo na</p></div>
</body></tt>''')!;
    expect(l.lines.length, 3);
    expect(l.lines[0].text, 'Tumne na jaana ke main deewana');
    expect(l.lines[2].end, const Duration(minutes: 1, milliseconds: 415));
    expect(l.wordSynced, false);
  });

  test('word-timed ttml', () {
    final l = parseTtml('''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body>
<div><p begin="10.0" end="12.0"><span begin="10.0" end="10.4">Hum</span> <span begin="10.4" end="10.9">to</span> <span begin="10.9" end="12.0">deewane</span><span ttm:role="x-bg"><span begin="11.0" end="12.0">(huye)</span></span></p></div>
</body></tt>''')!;
    final line = l.lines.single;
    expect(line.text, 'Hum to deewane');
    expect(line.words.map((w) => w.text).toList(), ['Hum ', 'to ', 'deewane']);
    expect(line.words[1].start, const Duration(milliseconds: 10400));
  });
}
