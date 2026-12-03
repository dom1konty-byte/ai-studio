import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/state/cover_service.dart';
import 'package:profili_pk/ui/profile_tile.dart';

import 'support.dart';

const _storeJson = '''
{"total":3,"items":[
 {"type":"app","name":"Cyberpunk 2077","id":1091500,"tiny_image":"https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/1091500/capsule_231x87.jpg"},
 {"type":"app","name":"Evil","id":5,"tiny_image":"http://evil.example/x.jpg"},
 {"name":"Нет id"},
 "мусор"
]}''';

Uri _u(String s) => Uri.parse(s);

void main() {
  test('storesearch: разбор, мусор пропущен, чужие картинки отброшены', () {
    final r = parseStoreSearch(_storeJson);
    expect(r.map((e) => e.id), ['1091500', '5']);
    expect(r[0].name, 'Cyberpunk 2077');
    expect(r[0].tinyImage, isNotNull);
    expect(r[1].tinyImage, isNull);
    expect(parseStoreSearch('не json'), isEmpty);
    expect(parseStoreSearch('{"items":5}'), isEmpty);
  });

  test('адреса и хосты', () {
    expect(isSafeCoverUrl(_u('https://shared.cloudflare.steamstatic.com/a.jpg')), isTrue);
    expect(isSafeCoverUrl(_u('https://shared.akamai.steamstatic.com/a.jpg')), isTrue);
    expect(isSafeCoverUrl(_u('https://store.steampowered.com/api/storesearch/?term=a')), isTrue);
    expect(isSafeCoverUrl(_u('http://store.steampowered.com/x')), isFalse);
    expect(isSafeCoverUrl(_u('https://evil.com/steamstatic.com')), isFalse);
    expect(isSafeCoverUrl(_u('https://steamstatic.com.evil.com/a')), isFalse);
    expect(isSafeCoverUrl(_u('https://x.steamstatic.com@evil.com/a')), isFalse);
    expect(isSafeCoverUrl(_u('https://a.steamstatic.com:8443/a')), isFalse);
    expect(isSafeCoverUrl(_u('https://example.com/a')), isFalse);
    expect(isValidAppId('1091500'), isTrue);
    expect(isValidAppId('12a'), isFalse);
    expect(isValidAppId('../1'), isFalse);
    expect(isValidAppId(''), isFalse);
    expect(coverUrls('1/../2'), isEmpty);
    final urls = coverUrls('730');
    expect(urls.every(isSafeCoverUrl), isTrue);
    expect(urls.first.path, endsWith('/730/library_600x900.jpg'));
    expect(urls.last.path, endsWith('/730/header.jpg'));
    expect(searchUrl('A & B').toString(), contains('term=A+%26+B'));
  });

  test('сигнатуры', () {
    expect(detectImageExt(fakeJpeg()), 'jpg');
    expect(detectImageExt(fakePng()), 'png');
    expect(detectImageExt([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits, 1]), 'webp');
    expect(detectImageExt(utf8.encode('<html>')), isNull);
    expect(detectImageExt([0x4D, 0x5A, 0, 0]), isNull);
    expect(detectImageExt(const []), isNull);
  });

  test('профиль 1.0/1.1 без cover читается; cover с путём отбрасывается', () {
    final p = Profile.fromJson({'id': 'a', 'name': 'X'});
    expect(p.cover, '');
    expect(Profile.fromJson({'id': 'a', 'cover': 'a.png'}).cover, 'a.png');
    expect(Profile.fromJson({'id': 'a', 'cover': r'..\evil.png'}).cover, '');
    expect(Profile.fromJson({'id': 'a', 'cover': '../x.jpg'}).cover, '');
    expect(Profile.fromJson({'id': 'a', 'cover': 'a.exe'}).cover, '');
    expect(Profile.fromJson({'id': 'a', 'cover': 5}).cover, '');
    expect(Profile.fromJson(p.copyWith(cover: 'a.jpg').toJson()).cover, 'a.jpg');
  });

  group('CoverStore / контроллер', () {
    late Rig rig;
    late FakeCoverNet net;
    setUp(() {
      net = FakeCoverNet();
      rig = Rig(coverNet: net);
    });
    tearDown(() => rig.close());

    test('сохранение, замена с другим типом, удаление только своего', () async {
      final c = rig.c;
      final n1 = await c.covers.save('p1', Uint8List.fromList(fakeJpeg()));
      expect(n1, 'p1.jpg');
      expect(File('${c.covers.dir.path}/p1.jpg').existsSync(), isTrue);
      final n2 = await c.covers.save('p1', Uint8List.fromList(fakePng()));
      expect(n2, 'p1.png');
      // чужой файл не удаляется
      File('${c.covers.dir.path}/other.jpg').writeAsBytesSync(fakeJpeg());
      await c.covers.delete('p1', 'other.jpg');
      expect(File('${c.covers.dir.path}/other.jpg').existsSync(), isTrue);
      await c.covers.delete('p1', '../profiles.json');
      await c.covers.delete('p1', 'p1.png');
      expect(File('${c.covers.dir.path}/p1.png').existsSync(), isFalse);
      // нет остатков tmp
      expect(c.covers.dir.listSync().where((e) => e.path.endsWith('.tmp')), isEmpty);
    });

    test('отказ: не картинка, пустое, слишком большое, плохой id', () async {
      final c = rig.c;
      expect(() => c.covers.save('p1', Uint8List.fromList(utf8.encode('hello'))), throwsA(isA<CoverException>()));
      expect(() => c.covers.save('p1', Uint8List(0)), throwsA(isA<CoverException>()));
      expect(() => c.covers.save('../p1', Uint8List.fromList(fakeJpeg())), throwsA(isA<CoverException>()));
      final big = Uint8List(maxCoverBytes + 1)..setAll(0, fakeJpeg());
      expect(() => c.covers.save('p1', big), throwsA(isA<CoverException>()));
    });

    test('Steam: запасной адрес, затем header; плохой appid', () async {
      final c = rig.c;
      net.data[coverUrls('730')[1].toString()] = fakeJpeg();
      expect(await c.setCoverFromSteam('p1', '730'), 'p1.jpg');
      expect(net.requested.length, 2);
      net.data.clear();
      net.data[coverUrls('731')[2].toString()] = fakePng();
      expect(await c.setCoverFromSteam('p1', '731'), 'p1.png');
      expect(() => c.setCoverFromSteam('p1', '7/../x'), throwsA(isA<CoverException>()));
      expect(() => c.setCoverFromSteam('p1', '999'), throwsA(isA<CoverException>()));
      // HTML вместо картинки не принимается
      net.data[coverUrls('5')[0].toString()] = utf8.encode('<html>');
      expect(() => c.setCoverFromSteam('p1', '5'), throwsA(isA<CoverException>()));
    });

    test('файл пользователя: проверка сигнатуры и размера', () async {
      final c = rig.c;
      final good = File('${rig.dir.path}/pic.dat')..writeAsBytesSync(fakePng());
      expect(await c.setCoverFromFile('p2', good.path), 'p2.png');
      final bad = File('${rig.dir.path}/x.png')..writeAsBytesSync(utf8.encode('MZ not image'));
      expect(() => c.setCoverFromFile('p2', bad.path), throwsA(isA<CoverException>()));
      final big = File('${rig.dir.path}/big.jpg')..writeAsBytesSync(Uint8List(maxUserCoverBytes + 1)..setAll(0, fakeJpeg()));
      expect(() => c.setCoverFromFile('p2', big.path), throwsA(isA<CoverException>()));
      expect(() => c.setCoverFromFile('p2', '${rig.dir.path}/нет.jpg'), throwsA(isA<CoverException>()));
    });

    test('поиск по названию через сеть', () async {
      net.data[searchUrl('Cyberpunk').toString()] = utf8.encode(_storeJson);
      final r = await rig.c.searchCovers('Cyberpunk');
      expect(r.first.id, '1091500');
      expect(await rig.c.searchCovers('  '), isEmpty);
    });

    test('ensureCover: Steam-профиль получает обложку и сохраняется; удаление профиля чистит файл', () async {
      final c = rig.c;
      net.data[coverUrls('730')[0].toString()] = fakeJpeg();
      const p = Profile(id: 'st1', name: 'CS', actions: [LaunchConfig(kind: LaunchKind.steam, target: '730')]);
      await c.saveProfile(p);
      await c.ensureCover(p);
      expect(c.byId('st1')!.cover, 'st1.jpg');
      final reloaded = await c.store.load();
      expect(reloaded.profiles.firstWhere((e) => e.id == 'st1').cover, 'st1.jpg');
      final f = File('${c.covers.dir.path}/st1.jpg');
      expect(f.existsSync(), isTrue);
      await c.deleteProfile('st1');
      expect(f.existsSync(), isFalse);
    });

    test('ensureCover: не Steam / нет сети — ничего не ломается', () async {
      await rig.c.saveProfile(powerProfile());
      await rig.c.ensureCover(powerProfile());
      const p = Profile(id: 'st2', name: 'X', actions: [LaunchConfig(kind: LaunchKind.steam, target: '1')]);
      await rig.c.saveProfile(p);
      await rig.c.ensureCover(p);
      expect(rig.c.byId('st2')!.cover, '');
    });
  });

  group('плитка', () {
    Future<void> pumpTile(WidgetTester t, Size size, File? cover, Profile p) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              height: 400,
              child: ProfileTile(
                profile: p,
                summary: '1920x1080 · 144 Гц',
                active: false,
                busy: false,
                disabled: false,
                coverFile: cover,
                onTap: () {},
                onEdit: () {},
              ),
            ),
          ),
        ),
      ));
    }

    const prof = Profile(id: 'p', name: 'Cyberpunk 2077', icon: '🎮', hotkey: 'Ctrl+Alt+1');

    for (final size in const [Size(900, 600), Size(1280, 800)]) {
      testWidgets('без обложки: эмодзи, нет overflow $size', (t) async {
        await pumpTile(t, size, null, prof);
        expect(find.text('🎮'), findsOneWidget);
        expect(find.byType(Image), findsNothing);
        expect(t.takeException(), isNull);
      });

      testWidgets('с обложкой: картинка, без эмодзи, нет overflow $size', (t) async {
        final dir = Directory.systemTemp.createTempSync('cov_tile');
        addTearDown(() => dir.deleteSync(recursive: true));
        final f = File('${dir.path}/p.png');
        // настоящая PNG 1x1
        f.writeAsBytesSync(base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
        await pumpTile(t, size, f, prof);
        expect(find.byType(Image), findsOneWidget);
        expect(find.text('🎮'), findsNothing);
        expect(find.text('Cyberpunk 2077'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('битый файл обложки: возвращается эмодзи', (t) async {
      final dir = Directory.systemTemp.createTempSync('cov_bad');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/p.jpg')..writeAsBytesSync(fakeJpeg());
      await pumpTile(t, const Size(900, 600), f, prof);
      for (var i = 0; i < 20 && find.text('🎮').evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      expect(find.text('🎮'), findsOneWidget);
      imageCache.clear();
    });
  });
}
