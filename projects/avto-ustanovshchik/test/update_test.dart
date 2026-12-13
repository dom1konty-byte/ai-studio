import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:avto_ustanovshchik/core/direct.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:avto_ustanovshchik/core/update.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _base = 'https://github.com/dom1konty-byte/ai-studio/releases/download';

Map<String, Object?> rel(String tag, {bool draft = false, bool pre = false, bool sum = true, Object? digest}) {
  final v = tag.split('-v').last;
  final name = 'AvtoUstanovshchik-$v.zip';
  return {
    'tag_name': tag,
    'draft': draft,
    'prerelease': pre,
    'assets': [
      {'name': name, 'browser_download_url': '$_base/$tag/$name', if (digest != null) 'digest': digest},
      if (sum) {'name': '$name.sha256', 'browser_download_url': '$_base/$tag/$name.sha256'},
    ],
  };
}

class UpNet implements Net {
  UpNet(this.releases, this.zip, this.sum);
  final String releases;
  final List<int> zip;
  final String sum;
  @override
  Future<String> getText(Uri url, {Set<String>? hosts}) async => releases;
  @override
  Future<Uri> download(Uri url, File to,
      {Set<String>? hosts, int? maxBytes, void Function(int, int)? onProgress}) async {
    if (url.path.endsWith('.sha256')) {
      await to.writeAsString(sum);
    } else {
      await to.writeAsBytes(zip);
    }
    return url;
  }
}

List<int> makeZip(Map<String, String> files) {
  final a = Archive();
  files.forEach((n, c) => a.addFile(ArchiveFile.bytes(n, utf8.encode(c))));
  return ZipEncoder().encode(a);
}

void main() {
  test('appVersion = версия из pubspec', () {
    final m = RegExp(r'^version:\s*([0-9.]+)', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(appVersion, m!.group(1));
  });

  test('сравнение версий', () {
    expect(compareVersions('1.10.0', '1.9.0'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0'), 0);
    expect(compareVersions('0.9.9', '1.0.0'), lessThan(0));
    expect(parseVersion('1.0'), isNull);
    expect(parseVersion('1.x.0'), isNull);
  });

  group('pickLatestRelease', () {
    test('берёт самый свежий свой релиз', () {
      final r = pickLatestRelease([
        rel('avto-ustanovshchik-v1.0.0'),
        rel('avto-ustanovshchik-v1.10.0'),
        rel('avto-ustanovshchik-v1.2.0'),
        rel('chistka-pk-v9.0.0'),
      ]);
      expect(r?.version, '1.10.0');
      expect(r?.zipUrl.toString(), '$_base/avto-ustanovshchik-v1.10.0/AvtoUstanovshchik-1.10.0.zip');
    });
    test('draft, prerelease, чужие теги, мусор, нет sha256 — отбрасываются', () {
      expect(
          pickLatestRelease([
            rel('avto-ustanovshchik-v2.0.0', draft: true),
            rel('avto-ustanovshchik-v2.0.1', pre: true),
            rel('avto-ustanovshchik-test'),
            rel('avto-ustanovshchik-v2.0.x'),
            rel('avto-ustanovshchik-v2.0.2-beta'),
            rel('avto-ustanovshchik-v2.0.3', sum: false),
            rel('other-v5.0.0'),
          ]),
          isNull);
    });
    test('чужой адрес файла и непонятный digest — отбрасываются', () {
      final bad = rel('avto-ustanovshchik-v2.0.0');
      ((bad['assets'] as List)[0] as Map)['browser_download_url'] = 'https://evil.com/a.zip';
      expect(pickLatestRelease([bad, rel('avto-ustanovshchik-v3.0.0', digest: 'md5:abc')]), isNull);
      expect(pickLatestRelease('мусор'), isNull);
    });
  });

  test('safeEntryPath', () {
    expect(safeEntryPath('data/a.dll'), 'data/a.dll');
    expect(safeEntryPath('../x'), isNull);
    expect(safeEntryPath('a/../../x'), isNull);
    expect(safeEntryPath('/abs'), isNull);
    expect(safeEntryPath(r'C:\x'), isNull);
    expect(safeEntryPath(r'..\x'), isNull);
  });

  test('скрипт: PID, кавычки, % экранируется', () {
    final s = buildUpdateScript(
        pid: 4321, src: r'C:\T mp\new', dst: r'C:\Tools\Avto 100%', exe: r'C:\Tools\Avto 100%\a.exe', work: r'C:\T mp', logPath: r'C:\Logs\log.txt');
    expect(s, contains('"PID eq 4321"'));
    expect(s, contains('find " 4321 "'));
    expect(s, contains(r'robocopy "C:\T mp\new" "C:\Tools\Avto 100%%" /E'));
    expect(s, contains(r'start "" /D "C:\Tools\Avto 100%%" "C:\Tools\Avto 100%%\a.exe"'));
    expect(s, contains(r'rmdir /S /Q "C:\T mp"'));
    expect(s.indexOf('chcp 65001'), lessThan(s.indexOf(r'cd /d "%SystemRoot%\System32"')));
    expect(s.indexOf(r'cd /d'), lessThan(s.indexOf('tasklist')));
    expect(s, contains('if errorlevel 8 ('));
    expect(s.indexOf('if errorlevel 8'), greaterThan(s.indexOf('robocopy')));
    expect(s.indexOf('if errorlevel 8'), lessThan(s.indexOf('start ""')));
    expect(s, contains(r'>> "C:\Logs\log.txt"'));
    expect(s, contains('GEQ $waitAttempts'));
    expect(waitAttempts, 60);
    expect(s, contains('exit /b 1'));
  });

  test('скрипт: завершающий \\ у корня диска убирается', () {
    final s = buildUpdateScript(pid: 1, src: r'C:\n', dst: r'D:\', exe: r'D:\a.exe', work: r'C:\w', logPath: r'C:\l');
    expect(s, contains(r'"D:" '));
    expect(s, isNot(contains(r'\"')));
  });

  test('лимит распакованного размера', () {
    final zip = makeZip({'a.exe': 'MZ', 'b.bin': '12345'});
    final d = Directory.systemTemp.createTempSync('avto_ex');
    addTearDown(() => d.deleteSync(recursive: true));
    expect(() => extractZip(zip, d, maxBytes: 6), throwsA(isA<InstallException>()));
    expect(d.listSync(), isEmpty);
    extractZip(zip, d, maxBytes: 7);
    expect(File('${d.path}/b.bin').existsSync(), isTrue);
    expect(maxUnpackedBytes, 1024 * 1024 * 1024);
  });

  group('Updater', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('avto_upd_test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    final json = jsonEncode([rel('avto-ustanovshchik-v1.5.0')]);
    final info = pickLatestRelease(jsonDecode(json))!;

    final icacls = <List<String>>[];
    var icaclsCode = 0;
    setUp(() {
      icacls.clear();
      icaclsCode = 0;
    });

    Updater make(UpNet net, List<List<String>> launched, List<int> quit) => Updater(
        net: net,
        run: (e, a, {timeout, cwd}) async {
          icacls.add([e, ...a]);
          return ProcResult(icaclsCode, '');
        },
        temp: tmp,
        exePath: '${tmp.path}/app/a.exe',
        pid: 77,
        launch: (e, a, cwd) async => launched.add([...a, cwd]),
        quit: quit.add);

    test('check: новее / не новее', () async {
      final u = make(UpNet(json, [], ''), [], []);
      expect((await u.check('1.0.0'))?.version, '1.5.0');
      expect(await u.check('1.5.0'), isNull);
    });

    test('успех: скрипт запущен, программа завершена', () async {
      final zip = makeZip({'a.exe': 'MZ', 'data/x.dll': 'x'});
      final launched = <List<String>>[], quit = <int>[];
      await make(UpNet(json, zip, '${sha256.convert(zip)}  AvtoUstanovshchik-1.5.0.zip'), launched, quit)
          .apply(info);
      expect(quit, [0]);
      expect(icacls.single.first, endsWith('icacls.exe'));
      expect(icacls.single, containsAll(['/inheritance:r', '*S-1-5-32-544:(OI)(CI)F', '*S-1-5-18:(OI)(CI)F']));
      expect(launched.single[1], 'update.cmd');
      final script = File(p.join(launched.single[2], 'update.cmd'));
      expect(script.readAsStringSync(), contains('PID eq 77'));
      expect(File('${script.parent.path}/new/data/x.dll').existsSync(), isTrue);
    });

    test('sha256 не совпал — ошибка, ничего не запущено', () async {
      final zip = makeZip({'a.exe': 'MZ'});
      final launched = <List<String>>[], quit = <int>[];
      await expectLater(make(UpNet(json, zip, '${'0' * 64}  x'), launched, quit).apply(info),
          throwsA(isA<InstallException>()));
      expect(launched, isEmpty);
      expect(quit, isEmpty);
      expect(tmp.listSync(), isEmpty);
    });

    test('icacls упал — обновление прервано, ничего не скачано', () async {
      icaclsCode = 5;
      final zip = makeZip({'a.exe': 'MZ'});
      final launched = <List<String>>[], quit = <int>[];
      await expectLater(make(UpNet(json, zip, sha256.convert(zip).toString()), launched, quit).apply(info),
          throwsA(isA<InstallException>()));
      expect(launched, isEmpty);
      expect(quit, isEmpty);
      expect(tmp.listSync(), isEmpty);
    });

    test('zip-slip отклоняется', () async {
      final zip = makeZip({'a.exe': 'MZ', '../evil.txt': 'x'});
      final launched = <List<String>>[];
      await expectLater(make(UpNet(json, zip, sha256.convert(zip).toString()), launched, []).apply(info),
          throwsA(isA<InstallException>()));
      expect(launched, isEmpty);
      expect(File('${tmp.path}/evil.txt').existsSync(), isFalse);
    });

    test('в архиве нет exe — ошибка', () async {
      final zip = makeZip({'b.txt': 'x'});
      await expectLater(make(UpNet(json, zip, sha256.convert(zip).toString()), [], []).apply(info),
          throwsA(isA<InstallException>()));
    });
  });
}
