import 'package:avto_ustanovshchik/core/direct.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:avto_ustanovshchik/core/winget.dart';
import 'package:flutter_test/flutter_test.dart';

String row(String a, String b, String c, String d, String e) =>
    '${a.padRight(24)}${b.padRight(28)}${c.padRight(12)}${d.padRight(10)}$e';

void main() {
  group('parseWingetList', () {
    test('установлена', () {
      const out = 'Name  Id  Version\n-----\nGit  Git.Git  2.45\n';
      expect(parseWingetList(0, out, 'Git.Git'), isTrue);
    });
    test('нет: код ошибки', () {
      expect(parseWingetList(0x8A150014, 'No installed package found', 'Git.Git'), isFalse);
    });
    test('нет: код 0, но id в выводе нет', () {
      expect(parseWingetList(0, 'что-то другое', 'Git.Git'), isFalse);
    });
  });

  group('parseWingetSearch', () {
    final table = [
      row('Name', 'Id', 'Version', 'Match', 'Source'),
      '-' * 84,
      row('Notepad++', 'Notepad++.Notepad++', '8.6.2', '', 'winget'),
      row('Блокнот Плюс', 'Test.Блокнот', '1.0', 'Tag: x', 'winget'),
      row('日本語アプリ', 'Jp.App', '2.0', '', 'winget'),
    ].join('\r\n');

    test('несколько строк и кириллица', () {
      final r = parseWingetSearch(table);
      expect(r.map((e) => e.id), ['Notepad++.Notepad++', 'Test.Блокнот', 'Jp.App']);
      expect(r[0].name, 'Notepad++');
      expect(r[0].version, '8.6.2');
      expect(r[1].name, 'Блокнот Плюс');
    });

    test('мусор прогресса в начале', () {
      final r = parseWingetSearch('   -\r   \\\r   |\r                \r\n   █▒▒▒\r\n$table');
      expect(r.length, 3);
      expect(r.first.id, 'Notepad++.Notepad++');
    });

    test('No package found', () {
      expect(parseWingetSearch('No package found matching input criteria.\n'), isEmpty);
    });

    test('id с «…» пропускается', () {
      final t = [
        row('Name', 'Id', 'Version', 'Match', 'Source'),
        '-' * 84,
        row('Long', 'Very.Long.Package.Na…', '1', '', 'winget'),
        row('Ok', 'Ok.App', '1', '', 'winget'),
      ].join('\n');
      expect(parseWingetSearch(t).map((e) => e.id), ['Ok.App']);
    });

    test('пусто', () => expect(parseWingetSearch(''), isEmpty));
  });

  group('Winget', () {
    test('install: коды успеха и «уже стоит»', () async {
      Future<InstallOutcome> run(int code) =>
          Winget((e, a, {timeout, cwd}) async => ProcResult(code, 'out')).install('X.Y');
      expect(await run(0), InstallOutcome.installed);
      expect(await run(3010), InstallOutcome.installed);
      expect(await run(1641), InstallOutcome.installed);
      expect(await run(0x8A150109), InstallOutcome.installed);
      expect(await run(0x8A15010A), InstallOutcome.installed);
      expect(await run(0x8A150061), InstallOutcome.alreadyInstalled);
      expect(await run(0x8A15002B), InstallOutcome.alreadyInstalled);
      expect(run(5), throwsA(isA<InstallException>()));
    });

    test('неверный id — ошибка без запуска', () async {
      var called = false;
      final w = Winget((e, a, {timeout, cwd}) async {
        called = true;
        return const ProcResult(0, '');
      });
      await expectLater(w.install('X --force'), throwsA(isA<InstallException>()));
      expect(called, isFalse);
    });

    test('аргументы install', () async {
      late List<String> args;
      await Winget((e, a, {timeout, cwd}) async {
        args = a;
        return const ProcResult(0, '');
      }).install('X.Y');
      expect(args, containsAll(['install', '--id', 'X.Y', '--exact', '--silent']));
      expect(args, contains('--accept-source-agreements'));
      expect(args, containsAllInOrder(['--source', 'winget']));
    });

    test('search: код «ничего не найдено» — пустой список', () async {
      final w = Winget((e, a, {timeout, cwd}) async => const ProcResult(0x8A150014, 'No package found'));
      expect(await w.search('zzz'), isEmpty);
    });
  });
}
