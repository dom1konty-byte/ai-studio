import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/installed_apps.dart';
import 'package:profili_pk/ui/close_picker_dialog.dart';

import 'support.dart';

const _env = {'SystemRoot': r'C:\Windows', 'ProgramFiles': r'C:\Program Files'};

InstalledApp _a(String n, String p) => InstalledApp(name: n, path: p);

void main() {
  group('filterInstalled', () {
    test('деинсталляторы, справки, системные, интерпретаторы, UNC, не exe', () {
      final res = filterInstalled([
        _a('Chrome', r'C:\Apps\chrome.exe'),
        _a('Удалить Chrome', r'C:\Apps\x.exe'),
        _a('Uninstall Foo', r'C:\Apps\foo.exe'),
        _a('Bar', r'C:\Apps\unins000.exe'),
        _a('Bar2', r'C:\Apps\Uninstall.exe'),
        _a('Справка Bar', r'C:\Apps\bar_help.exe'),
        _a('Help', r'C:\Apps\help.exe'),
        _a('Notepad', r'C:\Windows\System32\notepad.exe'),
        _a('Terminal', r'C:\Tools\powershell.exe'),
        _a('Cmd', r'C:\Tools\cmd.exe'),
        _a('Share', r'\\srv\share\a.exe'),
        _a('Rel', r'apps\a.exe'),
        _a('Doc', r'C:\Apps\readme.txt'),
        _a('Мы сами', r'C:\App\profili_pk.exe'),
        _a('Defender', r'C:\Program Files\Windows Defender\x.exe'),
      ], env: _env);
      expect(res.map((a) => a.name), ['Chrome']);
    });

    test('дубли по пути: имя из первого (ярлык), сортировка по алфавиту', () {
      final res = filterInstalled([
        _a('zeta', r'C:\Apps\z.exe'),
        _a('Alpha', r'C:\Apps\a.exe'),
        _a('A (реестр)', r'c:\apps\A.EXE'),
        _a('', r'C:\Apps\blank.exe'),
      ], env: _env);
      expect(res.map((a) => a.name), ['Alpha', 'blank', 'zeta']);
    });

    test('реестр: DisplayIcon и InstallLocation', () {
      expect(exeFromUninstall(displayIcon: r'"C:\A\app.exe",0'), r'C:\A\app.exe');
      expect(exeFromUninstall(displayIcon: r'C:\A\app.exe,1'), r'C:\A\app.exe');
      expect(exeFromUninstall(displayIcon: r'C:\A\unins000.exe'), isNull);
      expect(exeFromUninstall(displayIcon: r'C:\A\icon.ico', installLocation: r'C:\A', listExes: (_) => ['one.exe', 'unins000.exe']),
          r'C:\A\one.exe');
      expect(exeFromUninstall(installLocation: r'C:\A', listExes: (_) => ['a.exe', 'b.exe']), isNull);
      expect(exeFromUninstall(), isNull);
    });
  });

  test('%ПЕРЕМЕННЫЕ% в путях реестра раскрываются', () {
    const env = {'ProgramFiles': r'C:\Program Files', 'LocalAppData': r'C:\U\AppData\Local'};
    expect(exeFromUninstall(displayIcon: r'%ProgramFiles%\A\app.exe,0', env: env), r'C:\Program Files\A\app.exe');
    expect(exeFromUninstall(displayIcon: r'"%LOCALAPPDATA%\B\b.exe"', env: env), r'C:\U\AppData\Local\B\b.exe');
    expect(exeFromUninstall(installLocation: r'%ProgramFiles%\C', listExes: (d) => d == r'C:\Program Files\C' ? ['c.exe'] : [], env: env),
        r'C:\Program Files\C\c.exe');
    expect(expandEnvVars(r'%NOPE%\x', env), r'%NOPE%\x');
  });

  group('arrangePick', () {
    final inst = [_a('Zip', r'C:\A\zip.exe'), _a('Alpha', r'C:\A\alpha.exe'), _a('Steam', r'C:\S\steam.exe')];
    const run = [ProcInfo(pid: 1, name: 'zip.exe', path: r'C:\a\ZIP.exe'), ProcInfo(pid: 2, name: 'new.exe', path: r'C:\N\new.exe')];

    test('запущенные сверху, остальные по алфавиту, имя из установленных', () {
      final r = arrangePick(installed: inst, running: run);
      expect(r.map((a) => a.name), ['new', 'Zip', 'Alpha', 'Steam']);
      expect(r.map((a) => a.running), [true, true, false, false]);
    });

    test('поиск по имени и по имени exe', () {
      expect(arrangePick(installed: inst, running: run, query: 'ALP').map((a) => a.name), ['Alpha']);
      expect(arrangePick(installed: inst, running: run, query: 'steam.exe').map((a) => a.name), ['Steam']);
      expect(arrangePick(installed: inst, running: run, query: 'нет такого'), isEmpty);
    });

    test('лаунчеры', () {
      expect(isLauncherPath(r'C:\S\Steam.exe'), isTrue);
      expect(isLauncherPath(r'C:\E\EpicGamesLauncher.exe'), isTrue);
      expect(isLauncherPath(r'C:\A\zip.exe'), isFalse);
    });
  });

  test('контроллер: кэш и «Обновить», выбранные не показываются', () async {
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    rig.w.installed.apps = [_a('Alpha', r'C:\A\alpha.exe'), _a('Beta', r'C:\A\beta.exe')];
    expect((await rig.c.closePickList()).length, 2);
    await rig.c.closePickList();
    expect(rig.w.installed.scans, 1);
    rig.w.installed.apps = [_a('Alpha', r'C:\A\alpha.exe')];
    expect((await rig.c.closePickList(refresh: true)).length, 1);
    expect(rig.w.installed.scans, 2);
    await rig.c.addCloseAll([const ProcInfo(pid: 0, name: 'alpha.exe', path: r'C:\A\alpha.exe')]);
    expect(await rig.c.closePickList(), isEmpty);
  });

  testWidgets('окно выбора 900x600: 200 программ без overflow, поиск, выбор', (t) async {
    t.view.physicalSize = const Size(900, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    rig.w.installed.apps = [
      for (var i = 0; i < 200; i++) _a('Программа ${i.toString().padLeft(3, '0')}', 'C:\\Apps\\p$i\\app$i.exe'),
      _a('Steam', r'C:\S\steam.exe'),
    ];
    rig.w.process.procs.add(const ProcInfo(pid: 5, name: 'app7.exe', path: r'C:\Apps\p7\app7.exe'));
    rig.w.process.windowed.add(5);
    List<ProcInfo>? result;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => result = await showClosePicker(ctx, rig.c),
          child: const Text('open'),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Выбери, что закрывать'), findsOneWidget);
    expect(find.text('Системные программы не показываются'), findsOneWidget);
    expect(find.text('Готово (0)'), findsOneWidget);
    // запущенная — первая
    expect(find.text('запущена'), findsOneWidget);
    expect(find.text('Программа 007'), findsOneWidget);
    await t.tap(find.text('Программа 007'));
    await t.pump();
    expect(find.text('Готово (1)'), findsOneWidget);
    await t.enterText(find.byKey(const Key('pick-search')), 'steam');
    await t.pump();
    expect(find.text('нужен для игр'), findsOneWidget);
    await t.tap(find.text('Steam'));
    await t.pump();
    // лаунчер серый и не выбирается
    expect(find.text('Готово (1)'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('pick-done')));
    await t.pumpAndSettle();
    expect(result!.map((p) => p.path).toSet(), {r'C:\Apps\p7\app7.exe'});
  });
}
