import '../models/collections.dart';
import '../models/track.dart';

int _byText(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

/// Группировка и поиск по уже найденным трекам. Чистая логика, без пакетов.
class LibraryRepository {
  LibraryRepository(List<Track> tracks)
      : tracks = List.unmodifiable([...tracks]..sort((a, b) => _byText(a.title, b.title)));

  final List<Track> tracks;

  bool get isEmpty => tracks.isEmpty;

  List<Album> get albums {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      map.putIfAbsent('${t.album}|${t.artist}', () => []).add(t);
    }
    final result = [
      for (final e in map.entries)
        Album(
          key: e.key,
          name: e.value.first.album,
          artist: e.value.first.artist,
          albumId: e.value.first.albumId,
          tracks: e.value,
        ),
    ]..sort((a, b) => _byText(a.name, b.name));
    return result;
  }

  List<Artist> get artists {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.artist, () => []).add(t);
    }
    return [for (final e in map.entries) Artist(name: e.key, tracks: e.value)]..sort((a, b) => _byText(a.name, b.name));
  }

  List<Folder> get folders {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.folder, () => []).add(t);
    }
    return [for (final e in map.entries) Folder(path: e.key, tracks: e.value)]..sort((a, b) => _byText(a.name, b.name));
  }

  /// Поиск по названию, исполнителю и альбому (без учёта регистра).
  SearchResult search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const SearchResult(tracks: [], albums: [], artists: []);
    bool has(String s) => s.toLowerCase().contains(q);
    return SearchResult(
      tracks: tracks.where((t) => has(t.title) || has(t.artist) || has(t.album)).toList(),
      albums: albums.where((a) => has(a.name) || has(a.artist)).toList(),
      artists: artists.where((a) => has(a.name)).toList(),
    );
  }

  /// Оставляет только те id, которые ещё есть в библиотеке.
  List<Track> byIds(Iterable<int> ids) {
    final index = {for (final t in tracks) t.id: t};
    return [for (final id in ids) if (index[id] != null) index[id]!];
  }
}
