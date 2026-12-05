import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/data/library_repository.dart';
import 'package:pleer/data/scanner.dart';

import 'fakes/fakes.dart';

void main() {
  test('isSupportedAudio: mp3/m4a/flac/wav/ogg в любом регистре, остальное нет', () {
    for (final ext in ['mp3', 'M4A', 'flac', 'Wav', 'ogg']) {
      expect(isSupportedAudio('/Music/a.$ext'), isTrue, reason: ext);
    }
    for (final p in ['/Music/a.txt', '/Music/a.jpg', '/Music/a.mp3.bak', '/Music/a', '/Music/a.']) {
      expect(isSupportedAudio(p), isFalse, reason: p);
    }
  });

  group('LibraryRepository', () {
    final repo = LibraryRepository([
      makeTrack(1, title: 'Яблоко', artist: 'Ника', album: 'Сад', albumId: 10, path: '/sd/Music/Rock/1.mp3'),
      makeTrack(2, title: 'арбуз', artist: 'Ника', album: 'Сад', albumId: 10, path: '/sd/Music/Rock/2.mp3'),
      makeTrack(3, title: 'Берег', artist: 'Олег', album: 'Море', albumId: 11, path: '/sd/Music/Pop/3.mp3'),
      makeTrack(4, title: 'Волна', artist: 'Олег', album: 'Сад', albumId: 12, path: '/sd/Music/Pop/4.mp3'),
    ]);

    test('треки отсортированы по названию без учёта регистра', () {
      expect(repo.tracks.map((t) => t.id), [2, 3, 4, 1]);
    });

    test('альбомы: одинаковое имя у разных исполнителей не склеивается', () {
      final albums = repo.albums;
      expect(albums.map((a) => a.name), ['Море', 'Сад', 'Сад']);
      expect(albums.firstWhere((a) => a.artist == 'Ника').tracks.length, 2);
    });

    test('исполнители', () {
      expect(repo.artists.map((a) => '${a.name}:${a.tracks.length}'), ['Ника:2', 'Олег:2']);
    });

    test('папки берутся из пути файла', () {
      final folders = repo.folders;
      expect(folders.map((f) => f.name), ['Pop', 'Rock']);
      expect(folders.first.path, '/sd/Music/Pop');
      expect(folders.first.tracks.length, 2);
    });

    test('поиск по названию, исполнителю, альбому; пустой запрос ничего не находит', () {
      expect(repo.search('  ').isEmpty, isTrue);
      expect(repo.search('ЯБЛОКО').tracks.map((t) => t.id), [1]);
      expect(repo.search('олег').artists.single.name, 'Олег');
      expect(repo.search('море').albums.single.name, 'Море');
      expect(repo.search('zzz').isEmpty, isTrue);
    });

    test('byIds выкидывает пропавшие треки и сохраняет порядок', () {
      expect(repo.byIds([4, 99, 1]).map((t) => t.id), [4, 1]);
    });
  });
}
