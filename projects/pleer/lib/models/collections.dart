import 'track.dart';

Duration sumDuration(Iterable<Track> tracks) =>
    Duration(milliseconds: tracks.fold(0, (s, t) => s + t.durationMs));

class Album {
  const Album({required this.key, required this.name, required this.artist, required this.albumId, required this.tracks});

  /// Ключ группировки: `альбом|исполнитель`.
  final String key;
  final String name;
  final String artist;
  final int? albumId;
  final List<Track> tracks;
}

class Artist {
  const Artist({required this.name, required this.tracks});

  final String name;
  final List<Track> tracks;
}

class Folder {
  const Folder({required this.path, required this.tracks});

  final String path;
  final List<Track> tracks;

  String get name {
    final i = path.lastIndexOf('/');
    return i < 0 || i == path.length - 1 ? path : path.substring(i + 1);
  }
}

/// Результат поиска по библиотеке.
class SearchResult {
  const SearchResult({required this.tracks, required this.albums, required this.artists});

  final List<Track> tracks;
  final List<Album> albums;
  final List<Artist> artists;

  bool get isEmpty => tracks.isEmpty && albums.isEmpty && artists.isEmpty;
}
