import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/features/library/data/song.dart';

Song song(int id, {String title = 'Song'}) => Song(
  id: id,
  title: title,
  artist: 'Artist',
  album: 'Album',
  albumId: 1,
  duration: const Duration(minutes: 4),
  uri: 'content://$id',
  path: '/music/$id.mp3',
  dateAdded: DateTime(2026),
);

void main() {
  test('notices added, removed and renamed songs, not another order', () {
    final songs = [song(1), song(2), song(3)];
    expect(sameSongs(songs, [song(3), song(1), song(2)]), isTrue);
    expect(sameSongs(songs, [...songs, song(4)]), isFalse);
    expect(sameSongs(songs, [song(1), song(2)]), isFalse);
    expect(sameSongs(songs, [song(1), song(2), song(4)]), isFalse);
    expect(sameSongs(songs, [song(1), song(2), song(3, title: 'B')]), isFalse);
    expect(sameSongs(const [], const []), isTrue);
  });
}
