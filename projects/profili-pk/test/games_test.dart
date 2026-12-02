import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/actions/close_apps_action.dart';
import 'package:profili_pk/actions/launch_action.dart';
import 'package:profili_pk/engine/profile_runner.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/group.dart';
import 'package:profili_pk/models/templates.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/game_scan.dart';
import 'package:profili_pk/platform/safe_paths.dart';
import 'package:profili_pk/state/cover_service.dart';
import 'package:profili_pk/ui/app.dart';
import 'package:profili_pk/ui/found_games_dialog.dart';
import 'package:profili_pk/ui/profile_editor.dart';
import 'package:profili_pk/ui/settings_screen.dart';

import 'support.dart';

String _acf(String id, String name, String dir, {int flags = 4}) =>
    '"AppState"\n{\n\t"appid"\t\t"$id"\n\t"name"\t\t"$name"\n\t"StateFlags"\t\t"$flags"\n\t"installdir"\t\t"$dir"\n}\n';

const _lib = r'D:\SteamLibrary';
const _steam = r'C:\Steam';

Map<String, String> _steamFiles() => {
      '$_steam\\steamapps\\libraryfolders.vdf':
          '"libraryfolders"\n{\n"0"\n{\n"path"\t"C:\\\\Steam"\n}\n"1"\n{\n"path"\t"D:\\\\SteamLibrary"\n}\n}\n',
      '$_steam\\steamapps\\appmanifest_730.acf': _acf('730', 'Counter-Strike 2', 'CS2'),
      '$_steam\\steamapps\\appmanifest_228980.acf': _acf('228980', 'Steamworks Common Redistributables', 'Redist'),
      '$_steam\\steamapps\\appmanifest_1493710.acf': _acf('1493710', 'Proton Experimental', 'Proton'),
      '$_steam\\steamapps\\appmanifest_250820.acf': _acf('250820', 'SteamVR', 'SteamVR'),
      '$_steam\\steamapps\\appmanifest_1.acf': _acf('1', 'Some Soundtrack', 'Snd'),
      '$_steam\\steamapps\\appmanifest_2.acf': _acf('2', 'Game Dedicated Server', 'Ded'),
      '$_steam\\steamapps\\appmanifest_3.acf': _acf('3', 'Updating Game', 'Upd', flags: 2),
      '$_steam\\steamapps\\appmanifest_4.acf': _acf('4', 'Evil', r'..\..\Windows'),
      '$_steam\\steamapps\\appmanifest_5.acf': _acf('5', 'No Folder', 'Missing'),
      '$_lib\\steamapps\\appmanifest_1091500.acf': _acf('1091500', 'Cyberpunk 2077', 'Cyberpunk 2077'),
      '$_lib\\steamapps\\appmanifest_730.acf': _acf('730', 'Counter-Strike 2 (dup)', 'CS2'),
    };

const _dirs = {
  '$_steam\\steamapps\\common\\CS2',
  '$_steam\\steamapps\\common\\Redist',
  '$_steam\\steamapps\\common\\Proton',
  '$_steam\\steamapps\\common\\SteamVR',
  '$_steam\\steamapps\\common\\Snd',
  '$_steam\\steamapps\\common\\Ded',
  '$_steam\\steamapps\\common\\Upd',
  '$_lib\\steamapps\\common\\Cyberpunk 2077',
  '$_lib\\steamapps\\common\\CS2',
};

List<String> _listOf(Map<String, String> files, String dir) {
  final d = dir.toLowerCase();
  return [
    for (final k in files.keys)
      if (k.toLowerCase().startsWith('$d\\') && !k.substring(dir.length + 1).contains('\\')) k.substring(dir.length + 1),
  ];
}

String _item({
  String name = 'Rocket League',
  String install = r'C:\Epic\RL',
  String exe = r'Binaries\RL.exe',
  String app = 'Sugar',
  String ns = 'ns1',
  String item = 'it1',
  bool incomplete = false,
}) =>
    jsonEncode({
      'DisplayName': name,
      'InstallLocation': install,
      'LaunchExecutable': exe,
      'AppName': app,
      'CatalogNamespace': ns,
      'CatalogItemId': item,
      'bIsIncompleteInstall': incomplete,
    });

bool _epicFile(String p) => const {r'C:\Epic\RL\Binaries\RL.exe', r'C:\Epic\Ok\game.exe'}.contains(p);
bool _epicDir(String p) => const {r'C:\Epic\RL', r'C:\Epic\Ok', r'C:\ProgramData'}.contains(p);

FoundGame? _epic(String json) => parseEpicItem(json, fileExists: _epicFile, dirExists: _epicDir);

const _steamGame =
    FoundGame(source: GameSource.steam, id: '730', name: 'Counter-Strike 2', folder: r'C:\Steam\steamapps\common\CS2');
const _epicGame = FoundGame(
    source: GameSource.epic, id: 'Sugar', name: 'Rocket League', folder: r'C:\Epic\RL', epicTarget: 'ns1%3Ait1%3ASugar');

void main() {
  _uiTests();
  group('Steam: автопоиск', () {
    test('служебные, неустановленные и небезопасные пропускаются, дубли убираются', () {
      final files = _steamFiles();
      final res = scanSteamGames(
        steamPath: _steam,
        readFile: (p) => files[p],
        listDir: (d) => _listOf(files, d),
        dirExists: _dirs.contains,
      );
      expect(res.map((g) => g.id), ['730', '1091500']);
      expect(res.first.name, 'Counter-Strike 2');
      expect(res.first.folder, r'C:\Steam\steamapps\common\CS2');
      expect(res.last.folder, r'D:\SteamLibrary\steamapps\common\Cyberpunk 2077');
    });

    test('небезопасный путь Steam -> пусто', () {
      for (final bad in [r'\\srv\steam', r'C:\a\..\b', 'steam', '']) {
        expect(
            scanSteamGames(steamPath: bad, readFile: (_) => null, listDir: (_) => ['appmanifest_1.acf'], dirExists: (_) => true),
            isEmpty);
      }
    });

    test('isSteamServiceApp', () {
      expect(isSteamServiceApp('228980', 'Anything'), isTrue);
      expect(isSteamServiceApp('9', 'Proton 8.0'), isTrue);
      expect(isSteamServiceApp('9', 'Half-Life'), isFalse);
    });
  });

  group('Epic: автопоиск', () {
    test('InstallLocation — корень диска или папка 1 уровня: без папки, только exe', () {
      FoundGame? shallow(String install, String exe) => parseEpicItem(_item(install: install, exe: exe),
          fileExists: (_) => true, dirExists: (_) => true);
      final g = shallow(r'C:\Games', 'a.exe')!;
      expect(g.folder, isEmpty);
      expect(g.exe, r'C:\Games\a.exe');
      expect(shallow(r'C:\', 'A.exe')!.folder, isEmpty);
      expect(shallow(r'C:\Games\X', 'a.exe')!.folder, r'C:\Games\X');
    });

    test('нормальный .item', () {
      final g = _epic(_item())!;
      expect(g.source, GameSource.epic);
      expect(g.name, 'Rocket League');
      expect(g.folder, r'C:\Epic\RL');
      expect(g.target, 'ns1%3Ait1%3ASugar');
      expect(g.key, 'epic:ns1%3Ait1%3ASugar');
    });

    test('неполная установка, мусор и недоверенные пути', () {
      expect(_epic(_item(incomplete: true)), isNull);
      expect(_epic('не json'), isNull);
      expect(_epic('[]'), isNull);
      expect(_epic(_item(install: r'\\srv\share\RL')), isNull);
      expect(_epic(_item(install: r'C:\Epic\..\Epic\RL')), isNull);
      expect(_epic(_item(install: r'Epic\RL')), isNull);
      expect(_epic(_item(install: r'C:\Epic\Missing')), isNull);
      expect(_epic(_item(exe: r'..\evil.exe')), isNull);
      expect(_epic(_item(exe: r'C:\Windows\x.exe')), isNull);
      expect(_epic(_item(exe: r'Binaries\Missing.exe')), isNull);
      expect(_epic(_item(exe: r'Binaries\RL.dll')), isNull);
      expect(_epic(_item(exe: '')), isNull);
      expect(_epic(_item(ns: 'a/b')), isNull);
      expect(_epic(_item(item: '..')), isNull);
      expect(_epic(_item(app: 'a b')), isNull);
      expect(_epic(_item(name: '  ')), isNull);
    });

    test('сканирование: %ProgramData% проверяется, не .item и дубли пропускаются', () {
      final dir = r'C:\ProgramData\Epic\EpicGamesLauncher\Data\Manifests';
      final files = {
        '$dir\\a.item': _item(),
        '$dir\\b.item': _item(),
        '$dir\\c.txt': _item(app: 'Other'),
        '$dir\\d.item': _item(name: 'Ok Game', install: r'C:\Epic\Ok', exe: 'game.exe', app: 'Ok'),
      };
      List<FoundGame> scan(String pd) => scanEpicGames(
          programData: pd,
          readFile: (p) => files[p],
          listDir: (d) => d == dir ? ['a.item', 'b.item', 'c.txt', 'd.item'] : const [],
          fileExists: _epicFile,
          dirExists: _epicDir);
      expect(scan(r'C:\ProgramData').map((g) => g.name), ['Ok Game', 'Rocket League']);
      expect(scan(r'\\srv\ProgramData'), isEmpty);
      expect(scan(r'C:\..\ProgramData'), isEmpty);
      expect(scan('ProgramData'), isEmpty);
      expect(scan(''), isEmpty);
    });

    test('ссылка запуска Epic', () {
      final url = epicLaunchUrl('ns1', 'it1', 'Sugar')!;
      expect(url, 'com.epicgames.launcher://apps/ns1%3Ait1%3ASugar?action=launch&silent=true');
      expect(epicUrlPattern.hasMatch(url), isTrue);
      expect(launchTarget(const LaunchConfig(kind: LaunchKind.epic, target: 'ns1%3Ait1%3ASugar')), url);
      expect(epicLaunchUrl('ns1', 'it1', 'a/b'), isNull);
      expect(epicLaunchUrl('..', 'it1', 'x'), isNull);
      expect(epicLaunchUrl('ns', 'it', 'x&y'), isNull);
      expect(isSafeEpicTarget('ns1%3Ait1%3ASugar'), isTrue);
      expect(isSafeEpicTarget('ns1%3Ait1'), isFalse);
      expect(isSafeEpicTarget('ns1%3A..%3Ax'), isFalse);
      // строгость общей проверки: «..» в ссылке не пропускается
      expect(epicUrlPattern.hasMatch('com.epicgames.launcher://apps/a..b'), isFalse);
      expect(launchTarget(const LaunchConfig(kind: LaunchKind.epic, target: 'a..b')), isNull);
    });
  });

  group('подбор обложки Epic', () {
    const hits = [
      SteamHit(id: '1', name: 'Rocket League: Soundtrack'),
      SteamHit(id: '2', name: 'Rocket League®'),
      SteamHit(id: '3', name: 'Totally Different'),
    ];
    test('точное, близкое, нет', () {
      expect(bestSteamMatch('Rocket League', hits)!.id, '2');
      expect(bestSteamMatch('Rocket', const [SteamHit(id: '9', name: 'Rocket League Deluxe Edition Pack')]), isNull);
      expect(bestSteamMatch('Rocket League', const [SteamHit(id: '8', name: 'Rocket League Deluxe')])!.id, '8');
      expect(bestSteamMatch('Fortnite', hits), isNull);
      expect(bestSteamMatch('', hits), isNull);
    });
  });

  group('добавление найденных игр', () {
    late Rig rig;
    late FakeCoverNet net;
    setUp(() {
      net = FakeCoverNet();
      rig = Rig(coverNet: net);
    });
    tearDown(() => rig.close());

    test('копия общих настроек вкладки, запуск, ждать выход; без дублей', () async {
      final c = rig.c;
      await c.init();
      final games = c.groupById(gamesGroupId)!;
      final res = await c.addFoundGames([_steamGame, _epicGame, _steamGame]);
      expect(res.length, 2);
      expect(res.map((p) => p.id).toSet().length, 2);
      final steam = res.first;
      expect(steam.name, 'Counter-Strike 2');
      expect(steam.groupId, gamesGroupId);
      final launch = steam.launch!;
      expect(launch.kind, LaunchKind.steam);
      expect(launch.target, '730');
      expect(launch.waitExit, isTrue);
      expect(steam.autoRevert, isTrue);
      // общие настройки вкладки скопированы (кроме запуска)
      final types = steam.actions.map((a) => a.type).toList();
      expect(types, ['launch', 'power', 'closeApps', 'priority', 'dnd']);
      expect(steam.actions.whereType<PowerConfig>().single.guid, games.defaults.whereType<PowerConfig>().single.guid);
      final epic = res.last.launch!;
      expect(epic.kind, LaunchKind.epic);
      expect(epic.target, 'ns1%3Ait1%3ASugar');
      expect(epic.gameFolder, r'C:\Epic\RL');
      expect(launchTarget(epic), startsWith('com.epicgames.launcher://apps/'));
      // повторное добавление — ничего нового
      expect(await c.addFoundGames([_steamGame, _epicGame]), isEmpty);
      expect(c.profiles.where((p) => p.launch?.kind == LaunchKind.steam).length, 1);
      // сохранено на диск
      final back = await c.store.load();
      expect(back.profiles.where((p) => p.groupId == gamesGroupId).length, 2);
      expect(c.addedGameKeys(), {'steam:730', 'epic:ns1%3Ait1%3ASugar'});
    });

    test('небезопасные игры не добавляются', () async {
      await rig.c.init();
      const bad = FoundGame(source: GameSource.epic, id: 'x', name: 'Bad', folder: r'C:\x', epicTarget: 'a/b%3Ac%3Ad');
      const bad2 = FoundGame(source: GameSource.steam, id: '../1', name: 'Bad2', folder: r'C:\x');
      expect(await rig.c.addFoundGames([bad, bad2]), isEmpty);
    });

    test('обложки скачиваются в фоне: Steam по appid, Epic по поиску', () async {
      final c = rig.c;
      await c.init();
      net.data[coverUrls('730')[0].toString()] = fakeJpeg();
      net.data[coverUrls('77')[0].toString()] = fakeJpeg();
      net.data[searchUrl('Rocket League').toString()] =
          utf8.encode('{"items":[{"id":77,"name":"Rocket League"},{"id":5,"name":"Other"}]}');
      final res = await c.addFoundGames([_steamGame, _epicGame]);
      await until(() => res.every((p) => c.byId(p.id)!.cover.isNotEmpty));
      expect(c.byId(res.first.id)!.cover, endsWith('.jpg'));
      expect(c.byId(res.last.id)!.cover, endsWith('.jpg'));
      // превью для окна берётся из кэша
      expect(await c.previewCover(_epicGame), isNotNull);
    });
  });

  group('общий список закрытия', () {
    late Rig rig;
    const chat = r'C:\Apps\chat.exe';
    const music = r'C:\Apps\music.exe';
    setUp(() => rig = Rig());
    tearDown(() => rig.close());

    Profile profile({bool shared = true, List<AppEntry> own = const []}) => Profile(
          id: 'p1',
          name: 'Игра',
          closeShared: shared,
          actions: [PowerConfig(guid: highPower), CloseAppsConfig(apps: own)],
        );

    void run(int pid, String path) =>
        rig.w.process.procs.add(ProcInfo(pid: pid, name: path.split('\\').last, path: path));

    test('объединяется со списком профиля без дублей и возвращается после «Вернуть»', () async {
      final c = rig.c;
      await c.init();
      await c.addCloseAll([const ProcInfo(pid: 1, name: 'chat.exe', path: chat), const ProcInfo(pid: 2, name: 'music.exe', path: music)]);
      // дубль не добавляется
      await c.addCloseAll([const ProcInfo(pid: 1, name: 'chat.exe', path: chat)]);
      expect(c.settings.closeAll.length, 2);
      run(1, chat);
      run(2, music);
      rig.w.shell.existing.addAll([chat, music]);
      final p = profile(own: [const AppEntry(exe: chat, args: '--min')]);
      final eff = c.runner.effectiveClose(p)!;
      expect(eff.apps.map((a) => a.exe), [chat, music]);
      expect(eff.apps.first.args, '--min'); // запись профиля главнее
      await c.saveProfile(p);
      await c.activate(p);
      expect(rig.w.process.procs, isEmpty);
      await c.revert();
      // обе программы запущены заново (аргументы профиля у первой)
      expect(rig.w.shell.opened, ['$chat --min', music]);
    });

    test('снимок общего списка: убрали программу во время игры — после «Вернуть» всё равно перезапущена', () async {
      final c = rig.c;
      await c.init();
      await c.addCloseAll([const ProcInfo(pid: 1, name: 'chat.exe', path: chat)]);
      run(1, chat);
      rig.w.shell.existing.add(chat);
      final p = profile();
      await c.saveProfile(p);
      await c.activate(p);
      expect(rig.w.process.procs, isEmpty);
      await c.removeCloseAll(chat);
      expect(c.settings.closeAll, isEmpty);
      await c.revert();
      expect(rig.w.shell.opened, [chat]);
    });

    test('лаунчеры нельзя добавить в общий список ни окном, ни из файла настроек', () async {
      final c = rig.c;
      await c.init();
      const steam = r'C:\Steam\steam.exe';
      await c.addCloseAll([
        for (final n in ['steam', 'EpicGamesLauncher', 'Battle.net', 'EADesktop', 'UbisoftConnect', 'upc', 'GalaxyClient'])
          ProcInfo(pid: 0, name: '$n.exe', path: 'C:\\L\\$n.exe'),
        const ProcInfo(pid: 0, name: 'chat.exe', path: chat),
      ]);
      expect(c.settings.closeAll.map((a) => a.exe), [chat]);
      File('${rig.dir.path}/settings.json').writeAsStringSync(
          jsonEncode({'closeAll': [{'exe': steam}, {'exe': chat}]}));
      final c2 = AppController(
          platforms: rig.w.platforms, dataDir: rig.dir, hotkeys: FakeHotkeys(), sleep: (_) async {});
      addTearDown(c2.dispose);
      await c2.init();
      expect(c2.settings.closeAll.map((a) => a.exe), [chat]);
    });

    test('при совпадении имени exe предпочитается запись с полным путём', () {
      final m = mergeCloseApps([const AppEntry(exe: 'chat.exe')], [const AppEntry(exe: chat), const AppEntry(exe: r'C:\Other\chat.exe')]);
      expect(m.map((a) => a.exe), [chat, r'C:\Other\chat.exe']);
      expect(mergeCloseApps([const AppEntry(exe: chat)], [const AppEntry(exe: 'CHAT.exe')]).map((a) => a.exe), [chat]);
    });

    test('профиль без своего закрытия тоже закрывает общий список; переключатель выключает', () async {
      final c = rig.c;
      await c.init();
      await c.addCloseAll([const ProcInfo(pid: 1, name: 'chat.exe', path: chat)]);
      const bare = Profile(id: 'b', name: 'Без закрытия', actions: [PowerConfig(guid: highPower)]);
      expect(c.runner.effectiveClose(bare)!.apps.single.exe, chat);
      expect(c.runner.effectiveClose(bare.copyWith(closeShared: false)), isNull);
      run(1, chat);
      await c.activate(bare.copyWith(closeShared: false));
      expect(rig.w.process.procs.length, 1);
      await c.revert();
      await c.activate(bare);
      expect(rig.w.process.procs, isEmpty);
    });

    test('защищённые программы по-прежнему не закрываются', () async {
      final c = rig.c;
      await c.init();
      // исполняемые из списка настроек проверяются в close_apps: explorer защищён
      c.settings = c.settings.copyWith(closeAll: const [AppEntry(exe: r'C:\Windows\explorer.exe')]);
      rig.w.process.procs.add(const ProcInfo(pid: 9, name: 'explorer.exe', path: r'C:\Windows\explorer.exe'));
      await c.activate(profile());
      expect(rig.w.process.procs.length, 1);
    });

    test('список запущенных: только окна, без защищённых и уже выбранных', () async {
      final c = rig.c;
      final pr = rig.w.process;
      pr.procs.addAll(const [
        ProcInfo(pid: 1, name: 'chat.exe', path: chat),
        ProcInfo(pid: 2, name: 'music.exe', path: music),
        ProcInfo(pid: 3, name: 'svc.exe', path: r'C:\Apps\svc.exe'), // без окна
        ProcInfo(pid: 4, name: 'explorer.exe', path: r'C:\Windows\explorer.exe'),
        ProcInfo(pid: 5, name: 'noaccess.exe'), // путь закрыт
        ProcInfo(pid: 6, name: 'chat.exe', path: chat), // дубль
        ProcInfo(pid: 7, name: 'cmd.exe', path: r'C:\Tools\cmd.exe'),
      ]);
      pr.windowed.addAll([1, 2, 4, 5, 6, 7]);
      expect((await c.windowApps()).map((a) => a.name), ['chat.exe', 'music.exe']);
      await c.addCloseAll([pr.procs.first]);
      expect((await c.windowApps()).map((a) => a.name), ['music.exe']);
      await c.removeCloseAll(chat);
      expect(c.settings.closeAll, isEmpty);
    });

    test('настройки сохраняются; старый settings.json читается без потерь', () async {
      final c = rig.c;
      await c.init();
      await c.addCloseAll([const ProcInfo(pid: 1, name: 'chat.exe', path: chat)]);
      await c.setCloseAllForce(chat, true);
      await c.setMinimizeToTray(false);
      final c2 = Rig(dir: rig.dir).c;
      await c2.init();
      expect(c2.settings.closeAll.single.exe, chat);
      expect(c2.settings.closeAll.single.force, isTrue);
      expect(c2.settings.minimizeToTray, isFalse);
      // старый файл версии 1.1.0
      File('${rig.dir.path}/settings.json').writeAsStringSync(
          jsonEncode({'revertHotkey': 'Ctrl+Alt+R', 'askOnGameExit': true, 'lastGroupId': 'g-work'}));
      final c3 = Rig(dir: rig.dir).c;
      await c3.init();
      expect(c3.settings.revertHotkey, 'Ctrl+Alt+R');
      expect(c3.settings.askOnGameExit, isTrue);
      expect(c3.settings.lastGroupId, 'g-work');
      expect(c3.settings.closeAll, isEmpty);
      expect(c3.settings.minimizeToTray, isTrue);
      expect(c3.settings.gamesOffered, isFalse);
      // небезопасные записи в файле отбрасываются
      File('${rig.dir.path}/settings.json').writeAsStringSync(jsonEncode({
        'closeAll': [
          {'exe': r'\\srv\a.exe'},
          {'exe': r'C:\x\cmd.exe'},
          {'exe': chat, 'force': true},
          5,
        ],
      }));
      final c4 = Rig(dir: rig.dir).c;
      await c4.init();
      expect(c4.settings.closeAll.map((a) => a.exe), [chat]);
    });

    test('старые профили без closeShared читаются: общий список включён', () {
      final old = Profile.fromJson({'id': 'x', 'name': 'Старый', 'actions': []});
      expect(old.closeShared, isTrue);
      final off = Profile.fromJson({...old.copyWith(closeShared: false).toJson()});
      expect(off.closeShared, isFalse);
    });
  });

  group('сворачивание в трей', () {
    late Rig rig;
    setUp(() => rig = Rig());
    tearDown(() => rig.close());

    test('после запуска профиля окно прячется; выключено или ошибка — нет', () async {
      final c = rig.c;
      await c.init();
      var hidden = 0;
      c.hideWindow = () async => hidden++;
      await c.activate(powerProfile());
      expect(hidden, 1);
      await c.revert();
      await c.setMinimizeToTray(false);
      await c.activate(powerProfile());
      expect(hidden, 1);
      await c.revert();
      await c.setMinimizeToTray(true);
      rig.w.failOn.add('power.set');
      await c.activate(powerProfile());
      expect(hidden, 1); // ошибка — окно остаётся, чтобы был виден отчёт
    });

    test('вопросы и ошибки показывают окно из трея; сообщения — нет', () async {
      final c = rig.c;
      await c.init();
      var shown = 0;
      c.showWindow = () async => shown++;
      c.emit(InfoRequest('просто'));
      expect(shown, 0);
      final g = GameExitRequest('Игра');
      c.emit(g);
      c.emit(ErrorsRequest('Ошибка', const [ActionError('app', 'x')]));
      expect(shown, 2);
      c.showWindow = () async => throw StateError('нет окна');
      c.emit(QuitRequest('Игра')); // сбой показа не ломает
      await Future<void>.delayed(Duration.zero);
      expect(rig.requests.whereType<QuitRequest>().length, 1);
    });

    test('сбой окна не ломает запуск', () async {
      await rig.c.init();
      rig.c.hideWindow = () async => throw StateError('нет окна');
      await rig.c.activate(powerProfile());
      expect(rig.c.isActive, isTrue);
    });
  });

  group('окно «Найденные игры»', () {
    final many = [
      for (var i = 0; i < 12; i++)
        FoundGame(
            source: i.isEven ? GameSource.steam : GameSource.epic,
            id: i.isEven ? '${100 + i}' : 'App$i',
            name: 'Очень длинное название игры номер $i для проверки переполнения строки',
            folder: r'C:\G',
            epicTarget: i.isEven ? '' : 'ns%3Ait$i%3AApp$i'),
    ];

    Future<Rig> open(WidgetTester t, Size size, List<FoundGame> games) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      rig.w.games.games = games;
      await t.pumpWidget(ProfiliApp(controller: rig.c));
      await t.pump();
      final ctx = t.element(find.byType(Scaffold).first);
      showFoundGames(ctx, rig.c);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      return rig;
    }

    testWidgets('900x600: список, счётчик, без переполнения', (t) async {
      final rig = await open(t, const Size(900, 600), many);
      expect(find.text('Найденные игры'), findsOneWidget);
      expect(find.text('Обновить список'), findsOneWidget);
      expect(find.text('Нет в списке? Указать вручную'), findsOneWidget);
      expect(find.text('Добавить выбранные (0)'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('found-add'))).onPressed, isNull);
      await t.tap(find.byKey(ValueKey('found-${many[0].key}')));
      await t.pump();
      await t.tap(find.byKey(ValueKey('found-${many[1].key}')));
      await t.pump();
      expect(find.text('Добавить выбранные (2)'), findsOneWidget);
      await t.tap(find.byKey(const Key('found-select-all')));
      await t.pump();
      expect(find.text('Добавить выбранные (12)'), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(rig.w.games.scans, 1);
      await t.tap(find.byKey(const Key('found-refresh')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.w.games.scans, 2);
      expect(t.takeException(), isNull);
    });

    testWidgets('уже добавленные помечены и неактивны; добавление выбранных', (t) async {
      final rig = await open(t, const Size(900, 600), [_steamGame, _epicGame]);
      await t.runAsync(() => rig.c.addFoundGames([_steamGame]));
      rig.c.notifyListeners();
      await t.pump();
      expect(find.textContaining('уже добавлена'), findsOneWidget);
      await t.tap(find.byKey(ValueKey('found-${_steamGame.key}')));
      await t.pump();
      expect(find.text('Добавить выбранные (0)'), findsOneWidget);
      await t.tap(find.byKey(ValueKey('found-${_epicGame.key}')));
      await t.pump();
      expect(find.text('Добавить выбранные (1)'), findsOneWidget);
      await t.tap(find.byKey(const Key('found-add')));
      for (var i = 0; i < 40 && find.text('Найденные игры').evaluate().isNotEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Найденные игры'), findsNothing);
      expect(rig.c.addedGameKeys().length, 2);
      expect(t.takeException(), isNull);
    });

    testWidgets('пусто: понятное сообщение; «Указать вручную» закрывает окно', (t) async {
      await open(t, const Size(900, 600), const []);
      expect(find.textContaining('не найдены'), findsOneWidget);
      await t.tap(find.byKey(const Key('found-manual')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Найденные игры'), findsNothing);
    });
  });

  group('главная', () {
    testWidgets('первое открытие пустой вкладки «Игры» предлагает найденные игры один раз', (t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      rig.w.games.games = [_steamGame];
      await t.pumpWidget(ProfiliApp(controller: rig.c));
      // init() в виджет-тесте не зовём (фейковое время): помечаем «загружено» вручную.
      rig.c.loaded = true;
      rig.c.notifyListeners();
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Найденные игры'), findsOneWidget);
      expect(rig.c.settings.gamesOffered, isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('плитка «Добавить игру» открывает окно', (t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      await t.pumpWidget(ProfiliApp(controller: rig.c));
      await t.pump();
      await t.tap(find.text('Добавить игру'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Найденные игры'), findsOneWidget);
    });
  });
}

// Настройки и редактор: общий список закрытия.
void _uiTests() {
  testWidgets('настройки 900x600: список закрытия и трей без переполнения', (t) async {
    t.view.physicalSize = const Size(900, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    rig.c.settings = rig.c.settings.copyWith(closeAll: [
      for (var i = 0; i < 6; i++) AppEntry(exe: 'C:\\Very\\Long\\Folder\\Name\\$i\\program_with_long_name_$i.exe'),
    ]);
    await t.pumpWidget(MaterialApp(home: SettingsScreen(controller: rig.c)));
    await t.pump();
    expect(find.text('Сворачивать окно в трей при запуске профиля'), findsOneWidget);
    expect(find.byKey(const Key('auto-profile')), findsOneWidget);
    expect(t.widget<Switch>(find.descendant(of: find.byKey(const Key('minimize-tray')), matching: find.byType(Switch))).value, isTrue);
    await t.scrollUntilVisible(find.text('Закрывать при запуске любого профиля'), 200);
    expect(find.text('Закрывать при запуске любого профиля'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('close-all-add')), 200);
    expect(find.text('program_with_long_name_5.exe'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('редактор: переключатель «Закрывать общий список» сохраняется в профиле', (t) async {
    t.view.physicalSize = const Size(1000, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    rig.c.groups = defaultGroups(withDefaults: false);
    rig.c.profiles = [powerProfile()];
    await t.pumpWidget(MaterialApp(home: ProfileEditor(controller: rig.c, profile: rig.c.byId('p1'))));
    await t.pump();
    final sw = find.descendant(of: find.byKey(const Key('close-shared')), matching: find.byType(Switch));
    expect(t.widget<Switch>(sw).value, isTrue);
    await t.tap(sw);
    await t.pump();
    await t.runAsync(() => t.tap(find.text('Сохранить')));
    for (var i = 0; i < 100 && find.text('Сохранить').evaluate().isNotEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(rig.c.byId('p1')!.closeShared, isFalse);
  });
}
