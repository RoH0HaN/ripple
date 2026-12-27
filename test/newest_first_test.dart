import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/core/utils/format.dart';
import 'package:ripple/features/library/data/song.dart';

Song song(int id, DateTime added) => Song(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  album: 'Album',
  albumId: 1,
  duration: const Duration(minutes: 4),
  uri: 'content://$id',
  path: '/music/$id.mp3',
  dateAdded: added,
);

void main() {
  test('newest first, and songs copied together keep their order', () {
    final monday = DateTime(2026, 12, 21);
    final friday = DateTime(2026, 12, 25);
    final songs = [
      song(1, monday),
      song(2, friday),
      song(3, DateTime.fromMillisecondsSinceEpoch(0)), // date unknown
      song(4, monday),
      song(5, friday),
    ];
    expect(newestFirst(songs).map((s) => s.id), [2, 5, 1, 4, 3]);
    // The library's own list isn't touched.
    expect(songs.map((s) => s.id), [1, 2, 3, 4, 5]);
  });

  test('a big batch from the same second stays in order', () {
    final songs = [for (var i = 0; i < 500; i++) song(i, DateTime(2026))];
    expect(newestFirst(songs), songs);
  });

  test('the month a song was added, for the scroll bubble', () {
    expect(monthAndYear(DateTime(2026, 12, 27)), 'Dec 2026');
    expect(monthAndYear(DateTime(2025)), 'Jan 2025');
    expect(monthAndYear(DateTime.fromMillisecondsSinceEpoch(0)), 'Older');
  });
}
