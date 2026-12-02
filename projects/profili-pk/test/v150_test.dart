import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p_;
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/state/cover_service.dart';

import 'support.dart';

Profile _steam(String id, String appid) => Profile(
      id: id,
      name: 'Steam $id',
      actions: [LaunchConfig(kind: LaunchKind.steam, target: appid)],
    );

void main() {
  fixesTests();
  TestWidgetsFlutterBinding.ensureInitialized();
  group('фон и логотип Steam', () {
    late Rig r;
    late FakeCoverNet net;

    setUp(() async {
      net = FakeCoverNet();
      r = Rig(coverNet: net);
      addTearDown(r.close);
      await r.c.init();
    });

    File f(String name) => File('${r.c.covers.dir.path}/$name');

    test('адреса: два хоста Steam, library_hero.jpg и logo.png', () {
      for (final urls in [heroUrls('730'), logoUrls('730')]) {
        expect(urls.length, 2);
        expect(urls.every(isSafeCoverUrl), isTrue);
        expect(urls[0].host, 'shared.cloudflare.steamstatic.com');
        expect(urls[0].path, startsWith('/store_item_assets/steam/apps/730/'));
        expect(urls[1].host, 'cdn.cloudflare.steamstatic.com');
        expect(urls[1].path, startsWith('/steam/apps/730/'));
      }
      expect(heroUrls('730').first.path, endsWith('/library_hero.jpg'));
      expect(logoUrls('730').first.path, endsWith('/logo.png'));
      expect(heroUrls('7/../x'), isEmpty);
      expect(logoUrls(''), isEmpty);
    });

    test('скачивание: covers/<id>.hero.jpg и covers/<id>.logo.png, один раз', () async {
      final p = _steam('s1', '730');
      await r.c.saveProfile(p);
      net.data[heroUrls('730')[0].toString()] = fakeJpeg();
      net.data[logoUrls('730')[0].toString()] = fakePng();
      expect(await r.c.ensureArt(p), isTrue);
      expect(f('s1.hero.jpg').existsSync(), isTrue);
      expect(f('s1.logo.png').existsSync(), isTrue);
      expect(p_.equals(r.c.heroFile(p)!.path, f('s1.hero.jpg').path), isTrue);
      expect(p_.equals(r.c.logoFile(p)!.path, f('s1.logo.png').path), isTrue);
      expect(r.c.covers.dir.listSync().where((e) => e.path.endsWith('.tmp')), isEmpty);
      final before = net.requested.length;
      expect(await r.c.ensureArt(p), isFalse); // уже есть — сеть не трогаем
      expect(net.requested.length, before);
    });

    test('запасной хост, если на основном нет', () async {
      final p = _steam('s1', '730');
      await r.c.saveProfile(p);
      net.data[heroUrls('730')[1].toString()] = fakeJpeg();
      net.data[logoUrls('730')[1].toString()] = fakePng();
      expect(await r.c.ensureArt(p), isTrue);
      expect(f('s1.hero.jpg').existsSync(), isTrue);
      expect(f('s1.logo.png').existsSync(), isTrue);
    });

    test('сигнатуры: PNG вместо фона и JPEG вместо логотипа не принимаются', () async {
      final p = _steam('s1', '730');
      await r.c.saveProfile(p);
      net.data[heroUrls('730')[0].toString()] = fakePng();
      net.data[logoUrls('730')[0].toString()] = fakeJpeg();
      expect(await r.c.ensureArt(p), isFalse);
      expect(f('s1.hero.jpg').existsSync(), isFalse);
      expect(f('s1.logo.png').existsSync(), isFalse);
      // HTML вместо картинки.
      net.data[logoUrls('730')[1].toString()] = Uint8List.fromList('<html>'.codeUnits);
      expect(await r.c.ensureArt(p), isFalse);
      expect(f('s1.logo.png').existsSync(), isFalse);
    });

    test('размер: больше 5 МБ и пустое не сохраняются; плохой id', () async {
      final big = Uint8List(maxCoverBytes + 1)..setAll(0, fakeJpeg());
      expect(() => r.c.covers.saveArt('s1', big, logo: false), throwsA(isA<CoverException>()));
      expect(() => r.c.covers.saveArt('s1', Uint8List(0), logo: false), throwsA(isA<CoverException>()));
      expect(() => r.c.covers.saveArt('../s1', Uint8List.fromList(fakeJpeg()), logo: false), throwsA(isA<CoverException>()));
      expect(() => r.c.covers.saveArt('s1', Uint8List.fromList(fakePng()), logo: false), throwsA(isA<CoverException>()));
      expect(f('s1.hero.jpg').existsSync(), isFalse);
      expect(r.c.covers.heroFile('../s1'), isNull);
    });

    test('не Steam (exe, Epic) и плохой appid: сеть не трогаем', () async {
      expect(await r.c.ensureArt(gameProfile()), isFalse);
      expect(await r.c.ensureArt(powerProfile()), isFalse);
      expect(await r.c.ensureArt(_steam('s2', '7/../x')), isFalse);
      expect(net.requested, isEmpty);
    });

    test('нет фона на CDN: не больше 3 попыток, дальше не пробуем', () async {
      final p = _steam('s1', '999');
      await r.c.saveProfile(p);
      for (var i = 0; i < artMaxTries + 2; i++) {
        expect(await r.c.ensureArt(p), isFalse);
      }
      // 3 попытки x (2 адреса фона + 2 адреса логотипа)
      expect(net.requested.length, artMaxTries * 4);
      expect(r.c.settings.artTries['s1'], artMaxTries);
      // Счётчик переживает перезапуск.
      final r2 = Rig(dir: r.dir, coverNet: net);
      addTearDown(r2.c.dispose);
      await r2.c.init();
      expect(r2.c.settings.artTries['s1'], artMaxTries);
      expect(await r2.c.ensureArt(p), isFalse);
      expect(net.requested.length, artMaxTries * 4);
    });

    test('ensureArtAll: существующие Steam-профили, фоном', () async {
      await r.c.saveProfile(_steam('s1', '730'));
      await r.c.saveProfile(_steam('s2', '440'));
      net.data[heroUrls('730')[0].toString()] = fakeJpeg();
      net.data[heroUrls('440')[0].toString()] = fakeJpeg();
      net.data[logoUrls('440')[0].toString()] = fakePng();
      await r.c.ensureArtAll();
      expect(f('s1.hero.jpg').existsSync(), isTrue);
      expect(f('s1.logo.png').existsSync(), isFalse);
      expect(f('s2.hero.jpg').existsSync(), isTrue);
      expect(f('s2.logo.png').existsSync(), isTrue);
    });

    test('удаление профиля убирает только его фон и логотип; очистка при старте их не трогает', () async {
      await r.c.saveProfile(_steam('s1', '730'));
      await r.c.saveProfile(_steam('s2', '440'));
      for (final n in ['s1.hero.jpg', 's1.logo.png', 's2.hero.jpg', 's2.logo.png']) {
        await r.c.covers.dir.create(recursive: true);
        f(n).writeAsBytesSync(n.endsWith('png') ? fakePng() : fakeJpeg());
      }
      await r.c.covers.cleanup();
      expect(f('s1.hero.jpg').existsSync(), isTrue);
      await r.c.deleteProfile('s1');
      expect(f('s1.hero.jpg').existsSync(), isFalse);
      expect(f('s1.logo.png').existsSync(), isFalse);
      expect(f('s2.hero.jpg').existsSync(), isTrue);
      expect(f('s2.logo.png').existsSync(), isTrue);
    });
  });
}

void fixesTests() {
  group('правки ревью 1.5.0', () {
    late Rig r;
    late FakeCoverNet net;
    setUp(() async {
      net = FakeCoverNet();
      r = Rig(coverNet: net);
      addTearDown(r.close);
      await r.c.init();
    });

    test('сбой сети не считается попыткой', () async {
      final p = _steam('s1', '730');
      await r.c.saveProfile(p);
      net.failNet = true;
      for (var i = 0; i < artMaxTries + 2; i++) {
        expect(await r.c.ensureArt(p), isFalse);
      }
      expect(r.c.settings.artTries['s1'] ?? 0, 0);
      net.failNet = false;
      net.data[heroUrls('730')[0].toString()] = fakeJpeg();
      expect(await r.c.ensureArt(p), isTrue);
    });

    test('логотипа нет, фон есть: попытки не тратятся, больше не пробуем', () async {
      final p = _steam('s1', '730');
      await r.c.saveProfile(p);
      net.data[heroUrls('730')[0].toString()] = fakeJpeg();
      expect(await r.c.ensureArt(p), isTrue);
      expect(r.c.settings.artTries['s1'], artMaxTries);
      final n = net.requested.length;
      expect(await r.c.ensureArt(p), isFalse);
      expect(net.requested.length, n);
    });

    test('«нет файла» считается; новая версия сбрасывает счётчик; удаление профиля чистит запись', () async {
      final p = _steam('s1', '999');
      await r.c.saveProfile(p);
      expect(await r.c.ensureArt(p), isFalse);
      expect(r.c.settings.artTries['s1'], 1);
      r.c.settings = r.c.settings.copyWith(artTries: {'s1': artMaxTries}, artVersion: '0.0.1');
      expect(await r.c.ensureArt(p), isFalse);
      expect(r.c.settings.artTries['s1'], 1);
      await r.c.deleteProfile('s1');
      expect(r.c.settings.artTries.containsKey('s1'), isFalse);
    });

    test('параллельный вызов для того же профиля не дублирует запросы', () async {
      final p = _steam('s1', '999');
      await r.c.saveProfile(p);
      await Future.wait([r.c.ensureArt(p), r.c.ensureArt(p), r.c.ensureArt(p)]);
      expect(net.requested.length, 4);
    });

    test('saveArt: сторона больше 4096 или размер не прочитан — отказ', () async {
      expect(() => r.c.covers.saveArt('s1', Uint8List.fromList(fakeJpeg(20, 4097, 100)), logo: false),
          throwsA(isA<CoverException>()));
      expect(() => r.c.covers.saveArt('s1', Uint8List.fromList(fakePng(100, 5000)), logo: true),
          throwsA(isA<CoverException>()));
      expect(() => r.c.covers.saveArt('s1', Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]), logo: false),
          throwsA(isA<CoverException>()));
      await r.c.covers.saveArt('s1', Uint8List.fromList(fakeJpeg(20, 4096, 4096)), logo: false);
      expect(r.c.covers.heroFile('s1'), isNotNull);
    });
  });
}
