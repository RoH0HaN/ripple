import 'song.dart';

class Album {
  const Album({
    required this.id,
    required this.title,
    required this.artist,
    required this.songs,
  });
  final int id;
  final String title;
  final String artist;
  final List<Song> songs;
}

class Artist {
  const Artist({required this.name, required this.songs});
  final String name;
  final List<Song> songs;
}

class Folder {
  const Folder({required this.path, required this.songs});
  final String path;
  final List<Song> songs;
  String get name => path.split('/').last;
}

String _key(String s) => s.toLowerCase();

List<Album> groupAlbums(List<Song> songs) {
  final byId = <int, List<Song>>{};
  for (final s in songs) {
    (byId[s.albumId] ??= []).add(s);
  }
  return byId.entries.map((e) {
    final first = e.value.first;
    final artists = e.value.map((s) => s.artist).toSet();
    return Album(
      id: e.key,
      title: first.album,
      artist: artists.length == 1 ? first.artist : 'Various artists',
      songs: e.value,
    );
  }).toList()..sort((a, b) => _key(a.title).compareTo(_key(b.title)));
}

/// "Jal, Mithoon & Atif Aslam" counts for all three artists.
final _artistSplit = RegExp(
  r'\s*(?:,|&|/|\bfeat\.?|\bft\.)\s*',
  caseSensitive: false,
);

List<Artist> groupArtists(List<Song> songs) {
  final byName = <String, List<Song>>{};
  for (final s in songs) {
    for (final name in s.artist.split(_artistSplit)) {
      final n = name.trim();
      if (n.isNotEmpty) (byName[n] ??= []).add(s);
    }
  }
  return byName.entries.map((e) => Artist(name: e.key, songs: e.value)).toList()
    ..sort((a, b) => _key(a.name).compareTo(_key(b.name)));
}

List<Folder> groupFolders(List<Song> songs) {
  final byPath = <String, List<Song>>{};
  for (final s in songs) {
    (byPath[s.folder] ??= []).add(s);
  }
  return byPath.entries.map((e) => Folder(path: e.key, songs: e.value)).toList()
    ..sort((a, b) => _key(a.name).compareTo(_key(b.name)));
}
