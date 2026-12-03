import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/actions/open_apps_action.dart';
import 'package:profili_pk/engine/game_watcher.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/browser.dart';
import 'package:profili_pk/platform/fake/fakes.dart';

import 'support.dart';

const chromePath = r'C:\Program Files\Google\Chrome\Application\chrome.exe';
const firefoxPath = r'C:\Program Files\Mozilla Firefox\firefox.exe';

OpenAppsConfig _sites({bool closeAfter = false, List<OpenEntry> extra = const []}) => OpenAppsConfig(
      closeAfter: closeAfter,
      apps: [
        const OpenEntry(name: 'A', kind: OpenKind.url, target: 'https://a.example.com/'),
        const OpenEntry(name: 'B', kind: OpenKind.url, target: 'https://b.example.com/x?y=1'),
        ...extra,
      ],
    );

/// Мир: Chrome по умолчанию; запуск chrome.exe создаёт окно 500 у процесса 70.
FakeWorld _world({String path = chromePath, String progId = 'ChromeHTML'}) {
  final w = FakeWorld();
  w.browser.progId = progId;
  w.browser.commands[progId] = '"$path" --single-argument %1';
  w.shell.existing.add(path);
  w.windows.windows.add(const WinInfo(hwnd: 100, pid: 70, path: chromePath)); // старое окно пользователя
  w.shell.onOpen = (t) {
    if (t == path) w.windows.windows.add(WinInfo(hwnd: 500, pid: 70, path: path));
  };
  return w;
}

OpenAppsAction _act(FakeWorld w, OpenAppsConfig c) =>
    OpenAppsAction(c, w.process, w.shell, (_) async {}, browser: w.browser, windows: w.windows);

void main() {
  group('выбор браузера по ProgId', () {
    test('Chromium', () {
      for (final exe in ['chrome.exe', 'msedge.exe', 'brave.exe', 'browser.exe', 'opera.exe', 'vivaldi.exe']) {
        final w = _world(path: 'C:\\Apps\\$exe');
        final b = detectBrowser(w.browser);
        expect(b?.kind, BrowserKind.chromium, reason: exe);
      }
    });
    test('Firefox, команда без кавычек', () {
      final w = _world(progId: 'FirefoxURL-308046B0AF4A39CB');
      w.browser.commands['FirefoxURL-308046B0AF4A39CB'] = '$firefoxPath -osint -url "%1"';
      final b = detectBrowser(w.browser)!;
      expect(b.kind, BrowserKind.firefox);
      expect(b.path, firefoxPath);
    });
    test('неизвестный, небезопасный и пустой -> null', () {
      expect(detectBrowser(_world(path: r'C:\Apps\weird.exe').browser), isNull);
      expect(detectBrowser(_world(path: r'C:\Windows\System32\cmd.exe').browser), isNull);
      expect(detectBrowser(_world(path: r'\\srv\x\chrome.exe').browser), isNull);
      expect(detectBrowser(_world(path: 'chrome.exe').browser), isNull);
      final w = FakeWorld();
      expect(detectBrowser(w.browser), isNull);
      w.browser.progId = r'..\evil';
      expect(detectBrowser(w.browser), isNull);
    });
  });

  group('аргументы', () {
    test('Chromium: один --new-window и все адреса', () {
      expect(browserArgs(BrowserKind.chromium, ['https://a.example.com/', 'https://b.example.com/x']),
          ['--new-window', 'https://a.example.com/', 'https://b.example.com/x']);
    });
    test('Firefox: первый в новое окно, остальные вкладками', () {
      expect(browserArgs(BrowserKind.firefox, ['https://a.example.com/', 'https://b.example.com/']),
          ['-new-window', 'https://a.example.com/', '-new-tab', 'https://b.example.com/']);
    });
    test('инъекции отбрасываются', () {
      final r = browserArgs(BrowserKind.chromium, [
        'https://a.example.com/ --kiosk',
        'https://a.example.com/"--x',
        'http://a.example.com/',
        'file:///C:/x.exe',
        'https://u:p@a.example.com/',
        'https://ok.example.com/',
      ]);
      expect(r, ['--new-window', 'https://ok.example.com/']);
      expect(browserArgs(BrowserKind.chromium, ['javascript:alert(1)']), isNull);
    });
  });

  group('окно сайтов', () {
    test('все сайты одним запуском, новое окно находится среди старых', () async {
      final w = _world();
      final before = <String, dynamic>{};
      await _act(w, _sites()).apply(before);
      expect(w.shell.opened, ['$chromePath --new-window https://a.example.com/ https://b.example.com/x?y=1']);
      expect(before['siteWindow'], {'hwnd': 500, 'pid': 70, 'path': chromePath});
    });

    test('окна нет за 5 с -> ничего не запомнено, без ошибки', () async {
      final w = _world();
      w.shell.onOpen = null;
      final before = <String, dynamic>{};
      await _act(w, _sites()).apply(before);
      expect(before.containsKey('siteWindow'), isFalse);
    });

    test('окно другого exe не принимается за наше', () async {
      final w = _world();
      w.shell.onOpen = (_) => w.windows.windows.add(const WinInfo(hwnd: 600, pid: 9, path: r'C:\Other\app.exe'));
      final before = <String, dynamic>{};
      await _act(w, _sites()).apply(before);
      expect(before.containsKey('siteWindow'), isFalse);
    });

    test('неизвестный браузер: как раньше + заметка в отчёте', () async {
      final w = _world(path: r'C:\Apps\weird.exe');
      final before = <String, dynamic>{};
      await expectLater(_act(w, _sites()).apply(before),
          throwsA(predicate((e) => '$e'.contains('не умеет закрывать вкладки'))));
      expect(w.shell.opened, ['https://a.example.com/', 'https://b.example.com/x?y=1']);
    });

    test('откат закрывает только своё окно', () async {
      final w = _world();
      final a = _act(w, _sites());
      final before = <String, dynamic>{};
      await a.apply(before);
      await a.revert(before);
      expect(w.windows.closed, [500]);
      expect(w.windows.windows.map((x) => x.hwnd), [100]);
    });

    test('окна уже нет — ничего не делаем', () async {
      final w = _world();
      final a = _act(w, _sites());
      final before = <String, dynamic>{};
      await a.apply(before);
      w.windows.windows.removeWhere((x) => x.hwnd == 500);
      await a.revert(before);
      expect(w.windows.closed, isEmpty);
    });

    test('чужой pid, чужой exe, подделанный путь в журнале — не трогаем', () async {
      for (final fake in [
        {'hwnd': 500, 'pid': 71, 'path': chromePath}, // pid другой
        {'hwnd': 500, 'pid': 70, 'path': r'C:\Other\app.exe'}, // путь другой
        {'hwnd': 100, 'pid': 70, 'path': r'C:\Windows\System32\cmd.exe'}, // системный
        {'hwnd': 'x', 'pid': 70, 'path': chromePath},
      ]) {
        final w = _world();
        w.windows.windows.add(const WinInfo(hwnd: 500, pid: 70, path: chromePath));
        await _act(w, _sites()).revert({'siteWindow': fake});
        expect(w.windows.closed, isEmpty, reason: '$fake');
      }
    });

    test('браузер в списке «закрыть после» — окно сайтов всё равно закрываем первым', () async {
      final w = _world();
      final cfg = _sites(
          closeAfter: true, extra: const [OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chromePath)]);
      final a = OpenAppsAction(cfg, w.process, w.shell, (_) async {},
          browser: w.browser, windows: w.windows, envOverride: const {}, ownPid: 1);
      final before = <String, dynamic>{
        'already': [],
        'siteWindow': {'hwnd': 500, 'pid': 70, 'path': chromePath},
      };
      w.windows.windows.add(const WinInfo(hwnd: 500, pid: 70, path: chromePath));
      await a.revert(before);
      expect(w.windows.closed, [500]);
    });
  });

  group('1.5.1: порядок открытия и закрытия', () {
    /// Браузер не запущен; каждый запуск chrome.exe создаёт новое окно (500, 501, ...).
    FakeWorld cold() {
      final w = _world();
      w.windows.windows.clear();
      var n = 500;
      w.shell.onOpen = (t) {
        if (t == chromePath) w.windows.windows.add(WinInfo(hwnd: n++, pid: 70, path: chromePath));
      };
      return w;
    }

    const chromeEntry = OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chromePath);

    test('браузер в списке: сначала браузер, потом сайты; откат: сначала окно сайтов, потом браузер', () async {
      final w = cold();
      final a = _act(w, _sites(closeAfter: true, extra: [chromeEntry]));
      final before = <String, dynamic>{'already': []};
      w.process.procs.add(const ProcInfo(pid: 70, name: 'chrome.exe', path: chromePath));
      await a.apply(before);
      expect(w.shell.opened.first, chromePath);
      expect(w.shell.opened[1], startsWith('$chromePath --new-window'));
      expect((before['siteWindow'] as Map)['hwnd'], 501);
      w.shell.opened.clear();
      w.log.clear();
      await a.revert(before);
      expect(w.log.indexOf('win.close'), lessThan(w.log.indexOf('proc.close')));
      expect(w.windows.closed, [501]);
    });

    test('браузер не в списке и не запущен: сначала запуск без адресов', () async {
      final w = cold();
      final a = _act(w, _sites());
      final before = <String, dynamic>{};
      await a.apply(before);
      expect(w.shell.opened.first, chromePath);
      expect(w.shell.opened[1], startsWith('$chromePath --new-window'));
      expect((before['siteWindow'] as Map)['hwnd'], 501);
    });

    test('браузер уже запущен: без лишнего запуска', () async {
      final w = _world();
      final a = _act(w, _sites());
      await a.apply(<String, dynamic>{});
      expect(w.shell.opened, hasLength(1));
      expect(w.shell.opened.first, contains('--new-window'));
    });

    test('подсказка про «Продолжить с того же места» есть в редакторе', () {
      expect(OpenAppsAction.sessionPause, const Duration(milliseconds: 1500));
    });
  });

  group('профиль целиком', () {
    Profile prof({String id = 'p1'}) => Profile(
          id: id,
          name: 'Сайты',
          actions: [PowerConfig(guid: highPower), _sites()],
        );

    test('повторное нажатие активного профиля ничего не открывает, окно вперёд', () async {
      final r = Rig(world: _world());
      addTearDown(r.close);
      await r.c.init();
      await r.c.saveProfile(prof());
      await r.c.activate(r.c.byId('p1')!);
      expect(r.w.shell.opened, hasLength(1));
      await r.c.activate(r.c.byId('p1')!);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(r.w.shell.opened, hasLength(1));
      expect(r.c.isActive, isTrue);
      expect(r.w.windows.focused, [500]);
      expect(r.infos.any((m) => m.contains('уже включён')), isTrue);
      await r.c.revert();
      expect(r.w.windows.closed, [500]);
      // после возврата нажатие открывает заново
      await r.c.activate(r.c.byId('p1')!);
      expect(r.w.shell.opened, hasLength(2));
    });

    test('автоматический откат после игры закрывает окно сайтов', () async {
      final w = _world();
      final r = Rig(world: w);
      addTearDown(r.close);
      w.process.procs.add(const ProcInfo(pid: 5, name: 'game.exe', path: gameExe));
      await r.c.init();
      await r.c.saveProfile(const Profile(id: 'g1', name: 'Игра', actions: [
        PowerConfig(guid: highPower),
        LaunchConfig(kind: LaunchKind.exe, target: gameExe),
        OpenAppsConfig(apps: [OpenEntry(name: 'A', kind: OpenKind.url, target: 'https://a.example.com/')]),
      ]));
      await r.c.activate(r.c.byId('g1')!);
      expect(w.windows.windows.map((x) => x.hwnd), contains(500));
      final wt = r.c.watcher!;
      await wt.tick();
      w.process.procs.clear();
      for (var i = 0; i < GameWatcher.missLimit; i++) {
        await wt.tick();
      }
      await until(() => !r.c.isActive);
      expect(w.windows.closed, [500]);
      expect(w.windows.windows.map((x) => x.hwnd), [100]);
    });
  });
}
