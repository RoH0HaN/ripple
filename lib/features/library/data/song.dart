/// One song on the phone, as read from Android's MediaStore.
class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumId,
    required this.duration,
    required this.uri,
    required this.path,
    required this.dateAdded,
  });

  final int id;
  final String title;
  final String artist;
  final String album;
  final int albumId;
  final Duration duration;
  final String uri; // content://… address for the player
  final String path; // /storage/emulated/0/Music/…
  final DateTime dateAdded;

  String get folder {
    final i = path.lastIndexOf('/');
    return i > 0 ? path.substring(0, i) : '';
  }

  factory Song.fromMap(Map<Object?, Object?> m) {
    // Downloaded files often have empty or "<unknown>" tags.
    String clean(Object? value, String fallback) {
      final s = (value as String?)?.trim() ?? '';
      return (s.isEmpty || s == '<unknown>') ? fallback : s;
    }

    final path = (m['path'] as String?) ?? '';
    final fileName = path.split('/').last.replaceAll(RegExp(r'\.[^.]+$'), '');

    return Song(
      id: (m['id'] as num).toInt(),
      title: clean(m['title'], fileName),
      artist: clean(m['artist'], 'Unknown artist'),
      album: clean(m['album'], 'Unknown album'),
      albumId: (m['albumId'] as num?)?.toInt() ?? 0,
      duration: Duration(milliseconds: (m['durationMs'] as num?)?.toInt() ?? 0),
      uri: m['uri'] as String,
      path: path,
      dateAdded: DateTime.fromMillisecondsSinceEpoch(
        ((m['dateAdded'] as num?)?.toInt() ?? 0) * 1000,
      ),
    );
  }
}

/// The order of the Songs tab. Saved by name: never rename one.
enum SongSort {
  title('A–Z'),
  added('Recently added');

  const SongSort(this.label);
  final String label;
}

/// A copy of [songs], the newest on this phone first. Songs that arrived in
/// the same second (copied together) keep the order they came in.
List<Song> newestFirst(List<Song> songs) {
  final rows = [for (final (i, song) in songs.indexed) (song: song, at: i)];
  rows.sort((a, b) {
    final date = b.song.dateAdded.compareTo(a.song.dateAdded);
    return date != 0 ? date : a.at.compareTo(b.at);
  });
  return [for (final r in rows) r.song];
}

/// The same songs, with the same details? (In any order.)
bool sameSongs(List<Song> a, List<Song> b) {
  if (a.length != b.length) return false;
  final byId = {for (final s in a) s.id: s};
  return b.every((s) {
    final o = byId[s.id];
    return o != null &&
        o.title == s.title &&
        o.artist == s.artist &&
        o.album == s.album &&
        o.albumId == s.albumId &&
        o.duration == s.duration &&
        o.path == s.path;
  });
}
