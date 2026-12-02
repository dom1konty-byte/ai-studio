import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/engine/profile_store.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/state/cover_service.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('profili_rev'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // папку уберёт система
    }
  });

  List<File> backups() => dir.listSync().whereType<File>().where((f) => f.path.contains('.v1-')).toList();

  test('формат 1: копия .v1 один раз перед первой записью формата 2', () async {
    final raw = jsonEncode({'version': 1, 'profiles': [{'id': 'a', 'name': 'A'}]});
    File('${dir.path}/profiles.json').writeAsStringSync(raw);
    final s = ProfileStore(dir);
    final lib = await s.load();
    expect(backups(), isEmpty);
    await s.save(lib.groups, lib.profiles);
    expect(backups(), hasLength(1));
    expect(backups().single.readAsStringSync(), raw);
    await s.save(lib.groups, lib.profiles);
    expect(backups(), hasLength(1));
    expect(jsonDecode(File('${dir.path}/profiles.json').readAsStringSync())['version'], 2);
  });

  test('голый список тоже копируется; формат 2 — нет', () async {
    File('${dir.path}/profiles.json').writeAsStringSync('[{"id":"a","name":"A"}]');
    var s = ProfileStore(dir);
    var lib = await s.load();
    await s.save(lib.groups, lib.profiles);
    expect(backups(), hasLength(1));
    for (final b in backups()) {
      b.deleteSync();
    }
    s = ProfileStore(dir);
    lib = await s.load();
    await s.save(lib.groups, lib.profiles);
    expect(backups(), isEmpty);
  });

  test('version дробный/строка не роняет; дубли вкладок убираются, профили целы', () async {
    File('${dir.path}/profiles.json').writeAsStringSync(jsonEncode({
      'version': 2.0,
      'groups': [
        {'id': 'g', 'name': 'Один'},
        {'id': 'g', 'name': 'Два'},
        {'id': 'h', 'name': 'Три'},
      ],
      'profiles': [
        {'id': 'a', 'name': 'A', 'groupId': 'g'},
        {'id': 'b', 'name': 'B', 'groupId': 'h'},
      ],
    }));
    final lib = await ProfileStore(dir).load();
    expect(lib.groups.map((g) => g.id), ['g', 'h']);
    expect(lib.groups.first.name, 'Один');
    expect(lib.profiles.map((p) => p.groupId), ['g', 'h']);
    File('${dir.path}/profiles.json').writeAsStringSync('{"version":"2","profiles":[{"id":"a","name":"A"}]}');
    final l2 = await ProfileStore(dir).load();
    expect(l2.profiles, hasLength(1));
  });

  group('временная обложка', () {
    test('save temp -> commit; прежний файл другого расширения удалён', () async {
      final rig = Rig();
      addTearDown(() {
        rig.c.dispose();
        try {
          rig.dir.deleteSync(recursive: true);
        } on FileSystemException {
      // папку уберёт система
    }
      });
      final cs = rig.c.covers;
      await cs.save('p1', Uint8List.fromList(fakeJpeg()));
      final t = await cs.save('p1', Uint8List.fromList(fakePng()), temp: true);
      expect(t, 'p1.new.png');
      expect(cs.fileOf(t)!.existsSync(), isTrue);
      expect(safeCoverName(t), '');
      expect(File('${cs.dir.path}/p1.jpg').existsSync(), isTrue);
      final fin = await rig.c.commitCover('p1', t);
      expect(fin, 'p1.png');
      expect(File('${cs.dir.path}/p1.png').existsSync(), isTrue);
      expect(File('${cs.dir.path}/p1.jpg').existsSync(), isFalse);
      expect(File('${cs.dir.path}/p1.new.png').existsSync(), isFalse);
      await expectLater(cs.commit('p1', 'p1.png'), throwsA(isA<CoverException>()));
    });

    test('отмена: removeCoverFile удаляет временное, чужое не трогает; старт чистит *.new.* и *.tmp', () async {
      final rig = Rig();
      addTearDown(() {
        rig.c.dispose();
        try {
          rig.dir.deleteSync(recursive: true);
        } on FileSystemException {
      // папку уберёт система
    }
      });
      final cs = rig.c.covers;
      final t = await cs.save('p1', Uint8List.fromList(fakeJpeg()), temp: true);
      await rig.c.removeCoverFile('p1', t);
      expect(cs.fileOf(t)!.existsSync(), isFalse);
      await cs.save('p1', Uint8List.fromList(fakeJpeg()), temp: true);
      File('${cs.dir.path}/x.jpg.1.tmp').writeAsBytesSync([1]);
      final keep = await cs.save('p2', Uint8List.fromList(fakeJpeg()));
      await cs.cleanup();
      expect(cs.dir.listSync().map((e) => e.uri.pathSegments.last), [keep]);
    });

    test('размер из заголовка PNG/JPEG; слишком большая картинка отклоняется', () async {
      List<int> png(int w, int h) {
        final b = ByteData(24);
        b.setUint32(16, w);
        b.setUint32(20, h);
        final l = b.buffer.asUint8List().toList();
        l.setAll(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
        return l;
      }

      expect(imageSize(png(100, 200)), (w: 100, h: 200));
      expect(imageSize([0xFF, 0xD8, 0xFF, 0xC0, 0, 11, 8, 0x10, 0, 0x20, 0, 3, 0, 0]), (w: 0x2000, h: 0x1000));
      final rig = Rig();
      addTearDown(() {
        rig.c.dispose();
        try {
          rig.dir.deleteSync(recursive: true);
        } on FileSystemException {
      // папку уберёт система
    }
      });
      final f = File('${rig.dir.path}/huge.png')..writeAsBytesSync(png(5000, 100));
      await expectLater(rig.c.setCoverFromFile('p1', f.path), throwsA(isA<CoverException>()));
      final ok = File('${rig.dir.path}/ok.png')..writeAsBytesSync(png(4096, 4096));
      expect(await rig.c.setCoverFromFile('p1', ok.path), 'p1.png');
    });
  });

  test('очередь сохранений: параллельные записи идут по порядку, файл = последнее состояние', () async {
    final rig = Rig();
    addTearDown(() {
      rig.c.dispose();
      try {
        rig.dir.deleteSync(recursive: true);
      } on FileSystemException {
      // папку уберёт система
    }
    });
    await rig.c.init();
    final futs = <Future<void>>[
      for (var i = 0; i < 8; i++) rig.c.saveProfile(powerProfile(id: 'q$i', name: 'Q$i')),
    ];
    await Future.wait(futs);
    final lib = await ProfileStore(rig.dir).load();
    expect(lib.profiles.where((p) => p.id.startsWith('q')).map((p) => p.id), [for (var i = 0; i < 8; i++) 'q$i']);
    expect(Directory(rig.dir.path).listSync().where((e) => e.path.endsWith('.tmp')), isEmpty);
  });
}
