import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/features/lyrics/data/lrclib.dart';

void main() {
  test('youtube-style title + channel artist', () {
    final g = guessTrack(
      'A.R. Rahman - Hosanna Best Video | Vinnaithaandi Varuvaayaa',
      'SonyMusicIndiaVEVO',
    );
    expect(g.title, 'Hosanna');
    expect(g.artist, 'A.R. Rahman');
  });

  test('clean tags stay as they are', () {
    final g = guessTrack('Attention', 'Charlie Puth');
    expect(g.title, 'Attention');
    expect(g.artist, 'Charlie Puth');
  });

  test('brackets removed', () {
    final g = guessTrack('Tum Hi Ho (Official Video) [HD]', 'Arijit Singh');
    expect(g.title, 'Tum Hi Ho');
  });
}
