import 'dart:io';

import 'package:avto_ustanovshchik/core/catalog.dart';
import 'package:avto_ustanovshchik/core/direct.dart';
import 'package:avto_ustanovshchik/core/installer.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:avto_ustanovshchik/core/settings_backup.dart';
import 'package:avto_ustanovshchik/core/storage.dart';
import 'package:avto_ustanovshchik/main.dart';
import 'package:avto_ustanovshchik/ui/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'home_test.dart' show FakeWinget;

void main() {
  late Directory tmp;
  late Map<String, String> env;
  late List<List<String>> calls;
  late List<String> log;
  final sep = Platform.pathSeparator;

  Future<ProcResult> fake(String exe, List<String> args, {Duration? timeout, String? cwd}) async {
    calls.add(args);
    if (args.contains('--list-extensions')) {
      return const ProcResult(0, 'ms-python.python\nbad id;rm\n\nesbenp.prettier-vscode\n');
    }
    if (args.first == 'export') {
      if (!args[1].contains('7-Zip')) return const ProcResult(1, 'нет ключа');
      File(args[2]).writeAsStringSync('Windows Registry Editor Version 5.00\n\n[HKEY_CURRENT_USER\\Software\\7-Zip\\FM]\n"a"="b"\n');
    }
    return const ProcResult(0, '');
  }

  SettingsBackup make() => SettingsBackup(run: fake, env: env, log: log.add);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('sb');
    calls = [];
    log = [];
    final roaming = Directory('${tmp.path}${sep}roam')..createSync();
    final local = Directory('${tmp.path}${sep}local')..createSync();
    final home = Directory('${tmp.path}${sep}home')..createSync();
    env = {'APPDATA': roaming.path, 'LOCALAPPDATA': local.path, 'USERPROFILE': home.path, 'PROGRAMDATA': '${tmp.path}${sep}pd'};
    Directory('${roaming.path}${sep}Code${sep}User${sep}snippets').createSync(recursive: true);
    File('${roaming.path}${sep}Code${sep}User${sep}settings.json').writeAsStringSync('{"a":1}');
    File('${roaming.path}${sep}Code${sep}User${sep}snippets${sep}x.json').writeAsStringSync('s');
    File('${home.path}$sep.gitconfig').writeAsStringSync('[user]');
    final cmd = File('${local.path}${sep}Programs${sep}Microsoft VS Code${sep}bin${sep}code.cmd')
      ..createSync(recursive: true);
    expect(cmd.existsSync(), true);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('parseExtensions отбрасывает плохие id', () {
    expect(parseExtensions('a.b\n x.y-z \n;bad\n.x.y\nnodot\nok-1.n_2\r\n'), ['a.b', 'x.y-z', 'ok-1.n_2']);
  });

  test('сбор: что есть — сохранено, остальное пропущено и в логе', () async {
    final dest = Directory('${tmp.path}${sep}out')..createSync();
    final r = await make().save(dest);
    expect(r.names, ['VS Code', 'Git', '7-Zip']);
    expect(r.total, settingsApps.length);
    final vs = '${dest.path}${sep}settings${sep}vscode';
    expect(File('$vs${sep}files${sep}APPDATA${sep}Code${sep}User${sep}settings.json').existsSync(), true);
    expect(File('$vs${sep}files${sep}APPDATA${sep}Code${sep}User${sep}snippets${sep}x.json').existsSync(), true);
    expect(File('$vs${sep}extensions.txt').readAsStringSync(), 'ms-python.python\nesbenp.prettier-vscode\n');
    expect(File('${dest.path}${sep}settings${sep}7zip${sep}reg${sep}1.reg').existsSync(), true);
    expect(Directory('${dest.path}${sep}settings${sep}windhawk').existsSync(), false);
    expect(log.any((l) => l.contains('Windhawk')), true);
  });

  test('возврат: файлы перезаписываются, reg import и расширения, N из M', () async {
    final dest = Directory('${tmp.path}${sep}out')..createSync();
    await make().save(dest);
    final settings = '${env['APPDATA']}${sep}Code${sep}User${sep}settings.json';
    File(settings).writeAsStringSync('changed');
    File('${env['USERPROFILE']}$sep.gitconfig').deleteSync();
    calls.clear();
    final r = await make().restore(dest);
    expect(File(settings).readAsStringSync(), '{"a":1}');
    expect(File('${env['USERPROFILE']}$sep.gitconfig').readAsStringSync(), '[user]');
    expect(r.ok, 3);
    expect(r.total, 3);
    expect(calls.where((a) => a.first == 'import').length, 1);
    final inst = calls.where((a) => a.contains('--install-extension')).map((a) => a.last).toList();
    expect(inst, ['ms-python.python', 'esbenp.prettier-vscode']);
  });

  test('возврат не пишет за пределы списка программы и не ставит плохие id', () async {
    final dest = Directory('${tmp.path}${sep}out')..createSync();
    final evil = File('${dest.path}${sep}settings${sep}git${sep}files${sep}APPDATA${sep}evil.txt')
      ..createSync(recursive: true);
    final ext = File('${dest.path}${sep}settings${sep}vscode${sep}extensions.txt')..createSync(recursive: true);
    ext.writeAsStringSync('good.ext\nbad;id\n');
    final r = await make().restore(dest);
    expect(evil.existsSync(), true);
    expect(File('${env['APPDATA']}${sep}evil.txt').existsSync(), false);
    expect(calls.where((a) => a.contains('--install-extension')).map((a) => a.last), ['good.ext']);
    expect(r.total, 2);
    expect(r.ok, 1);
  });

  test('возврат: .reg с чужим ключом или удалением пропускается', () async {
    final dest = Directory('${tmp.path}${sep}out')..createSync();
    final reg = Directory('${dest.path}${sep}settings${sep}7zip${sep}reg')..createSync(recursive: true);
    File('${reg.path}${sep}1.reg').writeAsStringSync('[HKEY_CURRENT_USER\\Software\\Evil]\n');
    File('${reg.path}${sep}2.reg').writeAsStringSync('[-HKEY_CURRENT_USER\\Software\\7-Zip]\n');
    File('${reg.path}${sep}3.reg').writeAsStringSync('[HKCU\\Software\\7-Zip]\n[HKCU\\Software\\7-Zip2]\n');
    final r = await make().restore(dest);
    expect(calls.where((a) => a.first == 'import'), isEmpty);
    expect(r.ok, 0);
    File('${reg.path}${sep}1.reg').deleteSync();
    File('${reg.path}${sep}2.reg').deleteSync();
    File('${reg.path}${sep}3.reg').writeAsStringSync('[HKCU\\SOFTWARE\\7-zip\\FM]\n');
    expect((await make().restore(dest)).ok, 1);
    expect(calls.where((a) => a.first == 'import').length, 1);
  });

  test('сбор: если ничего не сохранилось, старая копия остаётся', () async {
    final dest = Directory('${tmp.path}${sep}out')..createSync();
    await make().save(dest);
    File('${env['USERPROFILE']}$sep.gitconfig').deleteSync();
    await make().save(dest);
    expect(File('${dest.path}${sep}settings${sep}git${sep}files${sep}USERPROFILE$sep.gitconfig').existsSync(), true);
    expect(Directory('${dest.path}${sep}settings${sep}git.new').existsSync(), false);
  });

  test('symlink не копируется', () async {
    final target = Directory('${tmp.path}${sep}secret')..createSync();
    File('${target.path}${sep}s.txt').writeAsStringSync('x');
    final snip = '${env['APPDATA']}${sep}Code${sep}User${sep}snippets';
    try {
      Link('$snip${sep}link').createSync(target.path);
    } catch (_) {
      return; // нельзя создать ссылку на этой системе
    }
    final dest = Directory('${tmp.path}${sep}out')..createSync();
    await make().save(dest);
    final base = '${dest.path}${sep}settings${sep}vscode${sep}files${sep}APPDATA${sep}Code${sep}User${sep}snippets';
    expect(File('$base${sep}x.json').existsSync(), true);
    expect(FileSystemEntity.typeSync('$base${sep}link', followLinks: false), FileSystemEntityType.notFound);
  });

  test('режим флешки: programs.json рядом → флаг', () {
    expect(isFlashDir(tmp.path), false);
    File('${tmp.path}${sep}programs.json').writeAsStringSync('[]');
    expect(isFlashDir(tmp.path), true);
  });

  testWidgets('режим флешки: отсчёт 10 с и «Отмена»', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    File('${tmp.path}${sep}programs.json').writeAsStringSync(encodePrograms([]));

    var runs = 0;
    final queue = InstallQueue(_Count(() => runs++));
    await tester.pumpWidget(App(
      home: HomePage(
        winget: FakeWinget(),
        storage: Storage('${tmp.path}${sep}none.json'),
        queue: queue,
        openLog: () async => false,
        flashDir: tmp.path,
      ),
    ));
    await settle(tester);
    expect(find.textContaining('Через 10 с'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining('Через 7 с'), findsOneWidget);
    await tester.tap(find.text('Отмена').first);
    await tester.pump();
    expect(find.textContaining('Через'), findsNothing);
    await tester.pump(const Duration(seconds: 15));
    expect(runs, 0);
    expect(find.text('Установить (${catalog.length - 2})'), findsOneWidget);
  });

  testWidgets('режим флешки: без отмены установка стартует', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    File('${tmp.path}${sep}programs.json').writeAsStringSync(encodePrograms([]));
    var runs = 0;
    await tester.pumpWidget(App(
      home: HomePage(
        winget: FakeWinget(),
        storage: Storage('${tmp.path}${sep}none.json'),
        queue: InstallQueue(_Count(() => runs++)),
        openLog: () async => false,
        flashDir: tmp.path,
        backup: make(),
      ),
    ));
    await settle(tester);
    await tester.pump(const Duration(seconds: 11));
    await settle(tester);
    expect(runs, catalog.length - 2);
  });
}

/// Реальный файловый ввод-вывод идёт вне «поддельных» часов теста.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();
  }
}

class _Count implements Executor {
  _Count(this.onRun);
  final void Function() onRun;
  @override
  Future<InstallOutcome> install(Program p) async {
    onRun();
    return InstallOutcome.installed;
  }
}
