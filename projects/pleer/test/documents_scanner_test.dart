import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/data/documents_scanner.dart';
import 'package:pleer/data/music_importer.dart';
import 'package:pleer/data/tag_reader.dart';

class FakeTagReader implements TagReader {
  FakeTagReader(this.byName);
  final Map<String, FileTags?> byName;

  @override
  Future<FileTags?> read(File file, {bool withCover = false}) async {
    final t = byName[file.uri.pathSegments.last];
    if (t == null) return null;
    return FileTags(
      title: t.title,
      artist: t.artist,
      album: t.album,
      durationMs: t.durationMs,
      cover: withCover ? t.cover : null,
    );
  }
}

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('pleer_docs'));
  tearDown(() => root.deleteSync(recursive: true));

  File touch(String rel) => File('${root.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsBytesSync([1, 2, 3]);

  test(
    'находит аудио рекурсивно, пропускает ogg, не-аудио и скрытые',
    () async {
      touch('a.mp3');
      touch('Rock/b.m4a');
      touch('Rock/deep/c.FLAC');
      touch('d.wav');
      touch('e.ogg');
      touch('notes.txt');
      touch('.hidden/f.mp3');
      final scanner = DocumentsScanner(
        root: () async => root,
        tags: FakeTagReader({}),
      );
      final tracks = await scanner.scan();
      expect(tracks.map((t) => t.path.split('/').last), [
        'b.m4a',
        'c.FLAC',
        'a.mp3',
        'd.wav',
      ]);
    },
  );

  test('теги, запасные значения, папка и стабильные id', () async {
    touch('Rock/b.m4a');
    touch('x.mp3');
    final tags = FakeTagReader({
      'b.m4a': const FileTags(
        title: ' Берег ',
        artist: 'Олег',
        album: 'Море',
        durationMs: 1000,
      ),
    });
    final s1 = await DocumentsScanner(
      root: () async => root,
      tags: tags,
    ).scan();
    final s2 = await DocumentsScanner(
      root: () async => root,
      tags: tags,
    ).scan();
    final b = s1.firstWhere((t) => t.path.endsWith('b.m4a'));
    final x = s1.firstWhere((t) => t.path.endsWith('x.mp3'));
    expect(
      [b.title, b.artist, b.album, b.durationMs],
      ['Берег', 'Олег', 'Море', 1000],
    );
    expect(b.folder, '${root.path}/Rock');
    expect(
      [x.title, x.artist, x.album],
      ['x', 'Неизвестный исполнитель', 'Неизвестный альбом'],
    );
    expect(s1.map((t) => t.id), s2.map((t) => t.id));
    expect(b.id, isNot(x.id));
    expect(b.albumId, isNot(x.albumId));
  });

  test('обложка: берётся из файла альбома, альбом общий для исполнителя и названия', () async {
    touch('1.mp3');
    touch('2.mp3');
    final cover = Uint8List.fromList([9, 9]);
    final tags = FakeTagReader({
      '1.mp3': FileTags(title: 'A', artist: 'Ника', album: 'Сад', cover: cover),
      '2.mp3': const FileTags(title: 'B', artist: 'Ника', album: 'Сад'),
    });
    final scanner = DocumentsScanner(root: () async => root, tags: tags);
    final tracks = await scanner.scan();
    expect(tracks[0].albumId, tracks[1].albumId);
    expect(await scanner.artwork(tracks[0].albumId!), cover);
    expect(await scanner.artwork(12345), isNull);
  });

  test('пустая или отсутствующая папка — пустой список', () async {
    final scanner = DocumentsScanner(
      root: () async => Directory('${root.path}/nope'),
      tags: FakeTagReader({}),
    );
    expect(await scanner.scan(), isEmpty);
  });

  test('импорт копирует в Music и не затирает одноимённые', () async {
    final src = Directory.systemTemp.createTempSync('pleer_src');
    addTearDown(() => src.deleteSync(recursive: true));
    final a = File('${src.path}/song.mp3')..writeAsBytesSync([1]);
    final t = File('${src.path}/t.txt')..writeAsBytesSync([1]);
    final importer = FilePickerMusicImporter(root: () async => root);
    expect(await importer.importFiles([a.path, t.path]), 1);
    expect(await importer.importFiles([a.path]), 1);
    final names = Directory(
      '${root.path}/Music',
    ).listSync().map((e) => e.uri.pathSegments.last).toList()..sort();
    expect(names, ['song (2).mp3', 'song.mp3']);
  });

  test('имя файла «Исполнитель - Название»', () {
    expect(splitFileName('BTS - Sea'), ('BTS', 'Sea'));
    expect(splitFileName('AC-DC'), (null, 'AC-DC'));
    expect(splitFileName('Кино — Группа крови'), ('Кино', 'Группа крови'));
  });
}
