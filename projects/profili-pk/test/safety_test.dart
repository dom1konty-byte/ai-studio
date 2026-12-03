import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/actions/close_apps_action.dart';
import 'package:profili_pk/actions/launch_action.dart';
import 'package:profili_pk/engine/journal.dart';
import 'package:profili_pk/engine/profile_runner.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/platform/safe_paths.dart';

const _chrome = r'C:\Apps\Chrome\chrome.exe';

Profile _closeProfile({String exe = _chrome, String args = '--restore'}) => Profile(
      id: 'p1',
      name: 'Тест',
      actions: [
        CloseAppsConfig(apps: [AppEntry(exe: exe, args: args)]),
      ],
    );

void main() {
  late Directory dir;
  late FakeWorld w;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('profili_safe');
    w = FakeWorld();
    w.shell.existing.add(_chrome);
  });
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // папку уберёт система
    }
  });

  ProfileRunner runner({Profile? profile}) => ProfileRunner(
      platforms: w.platforms,
      dataDir: dir,
      sleep: (_) async {},
      profileLookup: (id) => profile != null && profile.id == id ? profile : null);

  group('R9: закрытые программы', () {
    test('десятки процессов одного exe перезапускаются один раз', () async {
      for (var i = 0; i < 12; i++) {
        w.process.procs.add(ProcInfo(pid: 100 + i, name: 'chrome.exe', path: _chrome));
      }
      final r = runner();
      final rep = await r.activate(_closeProfile());
      expect(rep.ok, isTrue, reason: '${rep.errors}');
      expect(w.process.procs, isEmpty);
      final back = await r.revert();
      expect(back.ok, isTrue, reason: '${back.errors}');
      expect(w.shell.opened, ['$_chrome --restore']);
    });

    test('не закрылась без «принудительно»: понятное сообщение про трей', () async {
      w.process.procs.add(const ProcInfo(pid: 5, name: 'chrome.exe', path: _chrome));
      w.process.stubborn.add(5);
      final rep = await runner().activate(_closeProfile());
      expect(rep.errors.single.message, contains('живёт в трее'));
      expect(rep.errors.single.message, contains('принудительно'));
    });
  });

  group('A1: откат закрытых программ не доверяет журналу', () {
    Future<Session> journalWith(Map<String, dynamic> app) async {
      final s = Session(profileId: 'p1', profileName: 'Тест', autoRevert: false);
      s.entries.add(JournalEntry(
        config: CloseAppsConfig(apps: [AppEntry(exe: _chrome)]),
        before: {
          'apps': [app]
        },
        status: EntryStatus.applied,
      ));
      await Journal(dir).save(s);
      return s;
    }

    test('аргументы и путь берутся из профиля, а не из session.json', () async {
      await journalWith({'pid': 1, 'name': 'chrome.exe', 'exe': _chrome, 'args': '--EVIL', 'force': false});
      final rep = await runner(profile: _closeProfile()).recover();
      expect(rep.ok, isTrue, reason: '${rep.errors}');
      expect(w.shell.opened, ['$_chrome --restore']);
    });

    test('чужой exe в журнале (cmd.exe) не запускается', () async {
      await journalWith({'pid': 1, 'name': 'cmd.exe', 'exe': r'C:\Windows\System32\cmd.exe', 'args': '/c evil'});
      w.shell.existing.add(r'C:\Windows\System32\cmd.exe');
      final rep = await runner(profile: _closeProfile()).recover();
      expect(w.shell.opened, isEmpty);
      expect(rep.errors, isNotEmpty);
    });

    test('профиль не найден: ничего не запускается, есть ошибка', () async {
      await journalWith({'pid': 1, 'name': 'chrome.exe', 'exe': _chrome});
      final rep = await runner().recover();
      expect(w.shell.opened, isEmpty);
      expect(rep.errors.single.message, contains('не найден'));
    });

    test('профиль с интерпретатором или системной папкой не перезапускается', () {
      expect(relaunchPathError(r'C:\Windows\System32\cmd.exe'), isNotNull);
      expect(relaunchPathError(r'D:\Tools\PowerShell.exe'), isNotNull);
      expect(relaunchPathError(r'D:\Tools\wscript.exe'), isNotNull);
      expect(relaunchPathError(r'C:\Windows\notepad.exe', env: {'SystemRoot': r'C:\Windows'}), isNotNull);
      expect(relaunchPathError(r'C:\Apps\..\Windows\x.exe'), isNotNull);
      expect(relaunchPathError(r'\\srv\share\a.exe'), isNotNull);
      expect(relaunchPathError('chrome.exe'), isNotNull);
      expect(relaunchPathError(r'C:\Apps\run.bat'), isNotNull);
      expect(relaunchPathError(_chrome), isNull);
    });
  });

  group('A2: запуск из профиля', () {
    test('допустимые и недопустимые пути', () {
      expect(launchPathError(r'C:\G\game.exe'), isNull);
      expect(launchPathError(r'C:\G\game.lnk'), isNull);
      expect(launchPathError(r'C:\G\Steam game.url'), isNull);
      expect(launchPathError(r'\\server\share\game.exe'), isNotNull);
      expect(launchPathError(r'C:\G\..\x.exe'), isNotNull);
      expect(launchPathError(r'game.exe'), isNotNull);
      expect(launchPathError(r'C:\G\run.bat'), isNotNull);
      expect(launchPathError(r'C:\G\script.ps1'), isNotNull);
      expect(launchPathError(r'C:\Windows\System32\cmd.exe'), isNotNull);
      expect(launchPathError(r'C:\x\mshta.exe'), isNotNull);
      expect(launchPathError(r'C:\x\rundll32.lnk'), isNotNull);
    });

    test('.url: только steam:// и com.epicgames.launcher://', () {
      expect(urlShortcutError('[InternetShortcut]\nURL=steam://rungameid/730\n'), isNull);
      expect(urlShortcutError('[InternetShortcut]\r\nURL=com.epicgames.launcher://apps/Fortnite?action=launch&silent=true'),
          isNull);
      expect(urlShortcutError('[InternetShortcut]\nURL=https://evil.example/a.exe'), isNotNull);
      expect(urlShortcutError('[InternetShortcut]\nURL=file:///C:/Windows/System32/cmd.exe'), isNotNull);
      expect(urlShortcutError('[InternetShortcut]\nURL=steam://rungameid/730 && calc'), isNotNull);
      expect(urlShortcutError('[InternetShortcut]\nIconIndex=0'), isNotNull);
      expect(urlShortcutError(null), isNotNull);
    });

    test('LaunchAction: .url читается и проверяется, чужое не запускается', () async {
      const ok = r'C:\G\ok.url';
      const evil = r'C:\G\evil.url';
      w.shell.existing.addAll([ok, evil, r'C:\G\cmd.exe']);
      w.shell.texts[ok] = '[InternetShortcut]\nURL=steam://rungameid/730';
      w.shell.texts[evil] = '[InternetShortcut]\nURL=https://evil.example';
      LaunchAction act(String t) =>
          LaunchAction(LaunchConfig(kind: LaunchKind.shortcut, target: t), w.shell);
      await act(ok).apply({});
      expect(w.shell.opened, [ok]);
      await expectLater(act(evil).apply({}), throwsA(isA<StateError>()));
      await expectLater(act(r'\\srv\a.exe').apply({}), throwsA(isA<StateError>()));
      await expectLater(act(r'C:\G\cmd.exe').apply({}), throwsA(isA<StateError>()));
      expect(w.shell.opened, [ok]);
    });
  });

  group('A3: защита процессов', () {
    const env = {
      'SystemRoot': r'C:\Windows',
      'ProgramFiles': r'C:\Program Files',
      'ProgramData': r'C:\ProgramData',
    };
    bool prot(String name, [String path = '']) =>
        isProtectedProc(ProcInfo(pid: 4242, name: name, path: path), env: env, ownPid: 1);

    test('системные имена и сама программа', () {
      for (final n in [
        'profili_pk.exe', 'spoolsv.exe', 'SearchIndexer.exe', 'ctfmon.exe', 'RuntimeBroker.exe',
        'ShellExperienceHost.exe', 'StartMenuExperienceHost.exe', 'SearchHost.exe', 'SecurityHealthService.exe',
        'MsMpEng.exe', 'lsm.exe', 'explorer.exe', 'dwm.exe',
      ]) {
        expect(prot(n), isTrue, reason: n);
      }
      expect(prot('chrome.exe', _chrome), isFalse);
    });

    test('папки Defender, WindowsApps и Windows', () {
      expect(prot('x.exe', r'C:\Program Files\Windows Defender\x.exe'), isTrue);
      expect(prot('x.exe', r'C:\ProgramData\Microsoft\Windows Defender\Platform\x.exe'), isTrue);
      expect(prot('x.exe', r'C:\Program Files\WindowsApps\Foo\x.exe'), isTrue);
      expect(prot('x.exe', r'C:\Windows\System32\x.exe'), isTrue);
    });

    test('принудительно не завершаем процесс с пустым путём и подменённый', () async {
      w.process.procs.add(const ProcInfo(pid: 7, name: 'chrome.exe')); // путь закрыт
      w.process.stubborn.add(7);
      final prof = Profile(id: 'p1', name: 'T', actions: [
        const CloseAppsConfig(apps: [AppEntry(exe: 'chrome.exe', force: true)])
      ]);
      final rep = await runner().activate(prof);
      expect(w.log.contains('proc.terminate'), isFalse);
      expect(rep.errors.single.message, contains('принудительно не завершаю'));
    });
  });

  group('R8: журнал тот самый', () {
    test('discardPending не стирает чужой журнал', () async {
      final r = runner();
      await r.activate(_closeProfile());
      final other = Session(profileId: 'other', profileName: 'Другой', autoRevert: false);
      expect(await r.discardPending(other), isFalse);
      expect(File('${dir.path}/session.json').existsSync(), isTrue);
      final same = (await r.pendingSession())!;
      expect(await r.discardPending(same), isTrue);
      expect(File('${dir.path}/session.json').existsSync(), isFalse);
    });

    test('битый журнал переименовывается в .bad-<время>', () async {
      File('${dir.path}/session.json').writeAsStringSync('{ битый');
      final r = runner();
      expect(await r.pendingSession(), isNull);
      expect(r.takeJournalCorrupt(), isTrue);
      expect(dir.listSync().any((e) => e.path.contains('session.json.bad-')), isTrue);
    });
  });

  group('R15: waitExit', () {
    test('по умолчанию true, в старом JSON поля нет -> true', () {
      final old = LaunchConfig.fromJson({'type': 'launch', 'kind': 'exe', 'target': r'C:\G\g.exe'});
      expect(old.waitExit, isTrue);
      expect(old.hasGame, isTrue);
    });

    test('waitExit=false: профиль не откатывается сам и ничего не отслеживает', () async {
      const cfg = LaunchConfig(kind: LaunchKind.exe, target: r'C:\Apps\excel.exe', waitExit: false);
      expect(cfg.hasGame, isFalse);
      final back = LaunchConfig.fromJson(cfg.toJson());
      expect(back.waitExit, isFalse);
      const prof = Profile(id: 'w', name: 'Работа', actions: [cfg]);
      expect(prof.autoRevert, isFalse);
      w.shell.existing.add(r'C:\Apps\excel.exe');
      final r = runner();
      await r.activate(prof);
      expect(r.autoRevert, isFalse);
      expect(r.gameTarget, isNull);
    });

    test('Steam и Epic с процессом: по умолчанию следим', () {
      expect(const LaunchConfig(kind: LaunchKind.steam, target: '730').hasGame, isTrue);
      expect(const LaunchConfig(kind: LaunchKind.epic, target: 'x', gameExe: r'C:\g.exe').hasGame, isTrue);
      expect(const LaunchConfig(kind: LaunchKind.epic, target: 'x', gameExe: r'C:\g.exe', waitExit: false).hasGame,
          isFalse);
    });
  });
}
