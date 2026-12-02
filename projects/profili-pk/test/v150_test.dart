import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/actions/audio_action.dart';
import 'package:profili_pk/engine/game_watcher.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/state/cover_service.dart';
import 'package:profili_pk/ui/settings_screen.dart';

import 'support.dart';

const _gameProc = ProcInfo(pid: 5, name: 'game.exe', path: gameExe);

Profile _steam(String id, String appid) => Profile(
      id: id,
      name: 'Steam $id',
      actions: [LaunchConfig(kind: LaunchKind.steam, target: appid)],
    );

void main() {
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
      expect(r.c.heroFile(p)?.path, f('s1.hero.jpg').path);
      expect(r.c.logoFile(p)?.path, f('s1.logo.png').path);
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

  group('профиль включается сам', () {
    late Rig r;

    setUp(() async {
      r = Rig();
      addTearDown(r.close);
      await r.c.init();
      await r.c.saveProfile(gameProfile());
    });

    Future<void> exitGame() async {
      // 8 пропусков подряд и повторная проверка = выход игры.
      r.w.process.procs.removeWhere((p) => p.pid == _gameProc.pid);
      for (var i = 0; i < GameWatcher.missLimit + 1; i++) {
        await r.c.watcher?.tick();
      }
      await r.settle();
    }

    test('игра запущена сама: профиль включён без запуска игры, выход игры откатывает', () async {
      r.w.process.procs.add(_gameProc);
      await r.c.pollAuto();
      await r.settle();
      expect(r.c.activeId, 'g1');
      expect(r.w.power.active, highPower);
      expect(r.w.shell.opened, isEmpty); // Launch пропущен
      expect(r.c.watcher, isNotNull);
      await r.c.watcher!.tick(); // игра найдена
      await exitGame();
      expect(r.c.isActive, isFalse);
      expect(r.w.power.active, isNot(highPower));
    });

    test('обычное включение по-прежнему запускает игру', () async {
      await r.c.activate(r.c.byId('g1')!);
      expect(r.w.shell.opened, [gameExe]);
    });

    test('настройка выключена: ничего не включаем', () async {
      await r.c.setAutoProfile(false);
      r.w.process.procs.add(_gameProc);
      await r.c.pollAuto();
      expect(r.c.isActive, isFalse);
      // Настройка сохраняется.
      final r2 = Rig(dir: r.dir);
      addTearDown(r2.c.dispose);
      await r2.c.init();
      expect(r2.c.settings.autoProfile, isFalse);
    });

    test('по умолчанию настройка включена', () {
      expect(const AppSettings().autoProfile, isTrue);
    });

    test('игры нет: ничего не происходит', () async {
      await r.c.pollAuto();
      expect(r.c.isActive, isFalse);
      expect(r.w.log, isEmpty);
    });

    test('активен другой профиль: не трогаем, одно уведомление', () async {
      await r.c.saveProfile(powerProfile());
      await r.c.activate(r.c.byId('p1')!);
      await r.settle();
      r.w.process.procs.add(_gameProc);
      await r.c.pollAuto();
      await r.c.pollAuto();
      expect(r.c.activeId, 'p1');
      final infos = r.infos.where((m) => m.contains('Запущена')).toList();
      expect(infos, ['Запущена Игра — профиль не включён, активен Работа']);
    });

    test('после ручного «Вернуть» во время той же игры — не включаем, пока игра не закроется', () async {
      r.w.process.procs.add(_gameProc);
      await r.c.pollAuto();
      await r.settle();
      expect(r.c.activeId, 'g1');
      await r.c.revert();
      await r.settle();
      expect(r.c.isActive, isFalse);
      await r.c.pollAuto();
      await r.c.pollAuto();
      expect(r.c.isActive, isFalse); // игра всё ещё идёт
      // Игра закрылась (опрос это видит), затем запущена снова.
      r.w.process.procs.clear();
      await r.c.pollAuto();
      r.w.process.procs.add(_gameProc);
      await r.c.pollAuto();
      await r.settle();
      expect(r.c.activeId, 'g1');
    });

    test('окно «Что съедает компьютер» в автоматическом режиме не показывается', () async {
      final p = const Profile(id: 'h1', name: 'Тяжёлая', actions: [
        HeavyCloseConfig(),
        LaunchConfig(kind: LaunchKind.exe, target: gameExe),
      ]);
      await r.c.deleteProfile('g1');
      await r.c.saveProfile(p);
      r.w.process.procs.add(_gameProc);
      await r.c.pollAuto();
      await r.settle();
      expect(r.c.activeId, 'h1');
      expect(r.requests.whereType<HeavyAppsRequest>(), isEmpty);
    });

    test('профиль без игры и с waitExit=false сам не включается', () async {
      await r.c.deleteProfile('g1');
      await r.c.saveProfile(powerProfile());
      await r.c.saveProfile(const Profile(id: 'n1', name: 'Без ожидания', actions: [
        LaunchConfig(kind: LaunchKind.exe, target: gameExe, waitExit: false),
      ]));
      r.w.process.procs.add(_gameProc);
      await r.c.pollAuto();
      expect(r.c.isActive, isFalse);
    });

    test('игра Steam: процесс найден по папке игры', () async {
      r.w.steam.folders['730'] = r'C:\Steam\steamapps\common\CS';
      await r.c.saveProfile(const Profile(id: 's1', name: 'CS', actions: [
        LaunchConfig(kind: LaunchKind.steam, target: '730'),
      ]));
      r.w.process.procs.add(const ProcInfo(pid: 9, name: 'cs.exe', path: r'C:\Steam\steamapps\common\CS\bin\cs.exe'));
      await r.c.pollAuto();
      await r.settle();
      expect(r.c.activeId, 's1');
      expect(r.w.shell.opened, isEmpty);
    });

    test('опрос раз в 3 секунды запускается и гасится при dispose', () async {
      Duration? period;
      final rig = Rig();
      // Свой контроллер с записью периода таймера.
      final c = AppController(
        platforms: rig.w.platforms,
        dataDir: rig.dir,
        hotkeys: FakeHotkeys(),
        periodic: (d, f) {
          period = d;
          return Timer(const Duration(days: 1), () {});
        },
      );
      c.startAutoWatch();
      expect(period, const Duration(seconds: 3));
      c.dispose();
      rig.close();
    });
  });

  group('микрофон', () {
    late Rig r;

    setUp(() async {
      r = Rig();
      addTearDown(r.close);
      await r.c.init();
    });

    test('профиль: выход и микрофон переключаются, «Вернуть» возвращает оба', () async {
      const p = Profile(id: 'a', name: 'Гарнитура', actions: [AudioConfig(deviceId: 'headset', micId: 'headmic')]);
      await r.c.saveProfile(p);
      await r.c.activate(p);
      expect(r.w.audio.defaultId, 'headset');
      expect(r.w.audio.defaultMic, 'headmic');
      await r.c.revert();
      await r.settle();
      expect(r.w.audio.defaultId, 'speakers');
      expect(r.w.audio.defaultMic, 'mic');
    });

    test('только микрофон: вывод не трогаем', () async {
      const p = Profile(id: 'a', name: 'Микрофон', actions: [AudioConfig(micId: 'headmic')]);
      await r.c.activate(p);
      expect(r.w.audio.defaultMic, 'headmic');
      expect(r.w.audio.defaultId, 'speakers');
      await r.c.revert();
      await r.settle();
      expect(r.w.audio.defaultMic, 'mic');
    });

    test('микрофон не задан: не меняется и не трогается', () async {
      const p = Profile(id: 'a', name: 'Звук', actions: [AudioConfig(deviceId: 'headset')]);
      await r.c.activate(p);
      await r.c.revert();
      await r.settle();
      expect(r.w.log.where((e) => e == 'audio.mic'), isEmpty);
      expect(r.w.audio.defaultMic, 'mic');
    });

    test('снимок: прежний микрофон отключён — ошибка отката понятная, остальное вернулось', () async {
      const cfg = AudioConfig(deviceId: 'headset', micId: 'headmic');
      final a = AudioAction(cfg, r.w.audio);
      final snap = await a.capture();
      expect(snap['micDefaultId'], 'mic');
      await a.apply(snap);
      r.w.audio.mics = const [AudioDevice('headmic', 'Гарнитура')]; // «Микрофон» выдернут
      await expectLater(a.revert(snap), throwsA(predicate((e) => '$e'.contains('прежний микрофон не подключён'))));
      expect(r.w.audio.defaultId, 'speakers'); // вывод всё равно вернулся
    });

    test('JSON: micId туда и обратно; в старых файлах его нет', () {
      final j = const AudioConfig(deviceId: 'x', volume: 10, micId: 'm').toJson();
      expect(AudioConfig.fromJson(j).micId, 'm');
      expect(AudioConfig.fromJson({'type': 'audio', 'deviceId': 'x'}).micId, '');
    });

    test('быстрый звук со связкой: колонки -> микрофон X, наушники -> микрофон Y', () async {
      await r.c.setMicLink(on: true, speakers: 'mic', headset: 'headmic');
      r.c.switchAudioDevice('headset');
      expect(r.w.audio.defaultId, 'headset');
      expect(r.w.audio.defaultMic, 'headmic');
      r.c.switchAudioDevice('speakers');
      expect(r.w.audio.defaultId, 'speakers');
      expect(r.w.audio.defaultMic, 'mic');
    });

    test('связка выключена или микрофон не выбран: микрофон не меняется', () async {
      r.c.switchAudioDevice('headset');
      expect(r.w.audio.defaultMic, 'mic');
      await r.c.setMicLink(on: true, speakers: '', headset: '');
      r.c.switchAudioDevice('speakers');
      r.c.switchAudioDevice('headset');
      expect(r.w.audio.defaultMic, 'mic');
    });

    test('связка: микрофон не подключён — сообщение, вывод всё равно переключён', () async {
      final rig = Rig();
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.setMicLink(on: true, headset: 'gone');
      rig.c.switchAudioDevice('headset');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(rig.w.audio.defaultId, 'headset');
      expect(rig.w.audio.defaultMic, 'mic');
      expect(rig.infos, contains('Микрофон из связки не подключён'));
    });

    test('связка сохраняется между запусками', () async {
      await r.c.setMicLink(on: true, speakers: 'mic', headset: 'headmic');
      final r2 = Rig(dir: r.dir);
      addTearDown(r2.c.dispose);
      await r2.c.init();
      expect(r2.c.settings.micLink, isTrue);
      expect(r2.c.settings.micHeadset, 'headmic');
      expect(r2.c.settings.micSpeakers, 'mic');
    });

    testWidgets('настройки: переключатель связки показывает выбор микрофонов', (t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      await t.pumpWidget(MaterialApp(home: SettingsScreen(controller: rig.c)));
      await t.pump();
      expect(find.byKey(const Key('mic-link')), findsOneWidget);
      expect(find.byKey(const Key('mic-speakers')), findsNothing);
      await t.tap(find.byKey(const Key('mic-link')));
      await t.pump();
      expect(find.byKey(const Key('mic-speakers')), findsOneWidget);
      expect(find.byKey(const Key('mic-headset')), findsOneWidget);
      expect(rig.c.settings.micLink, isTrue);
      expect(t.takeException(), isNull);
    });
  });
}

