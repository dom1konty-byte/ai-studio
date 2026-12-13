import 'dart:io';

import 'package:avto_ustanovshchik/core/direct.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Asset a(String n) => Asset(n, 'https://x/$n');

/// releases/latest → 404 (только пред-релизы), список релизов — отдаёт [list].
class PreNet extends FakeNet {
  PreNet(this.list) : super('');
  final String list;
  @override
  Future<String> getText(Uri url, {Set<String>? hosts}) async {
    if (url.path.endsWith('/latest')) throw const HttpException('HTTP 404');
    return list;
  }
}

class FakeNet implements Net {
  FakeNet(this.json);
  final String json;
  final List<Uri> downloads = [];
  Uri? finalUrl;
  String content = 'x';
  @override
  Future<String> getText(Uri url, {Set<String>? hosts}) async => json;
  @override
  Future<Uri> download(Uri url, File to,
      {Set<String>? hosts, int? maxBytes, void Function(int, int)? onProgress}) async {
    downloads.add(url);
    await to.writeAsString(content);
    return finalUrl ?? url;
  }
}

void main() {
  group('pickAsset', () {
    final assets = [
      a('app-arm64.exe'),
      a('app-x64.exe.sig'),
      a('app.sha256'),
      a('app-portable.exe'),
      a('app-x64.msi'),
      a('app-x64.exe'),
      a('app.zip'),
    ];
    test('без маски: x64 .exe', () => expect(pickAsset(assets)?.name, 'app-x64.exe'));
    test('маска', () => expect(pickAsset(assets, mask: '*.MSI')?.name, 'app-x64.msi'));
    test('маска ?', () => expect(pickAsset(assets, mask: 'app-x6?.msi')?.name, 'app-x64.msi'));
    test('маска без совпадений', () => expect(pickAsset(assets, mask: 'zzz*'), isNull));
    test('только arm64 -> нет', () {
      expect(pickAsset([a('app-arm64.exe'), a('app-aarch64.msi')]), isNull);
    });
  });

  test('githubRepo', () {
    expect(githubRepo('https://github.com/o/r'), 'o/r');
    expect(githubRepo('https://github.com/o/r.git'), 'o/r');
    expect(githubRepo('https://github.com/o/r/releases/download/v1/a.exe'), isNull);
    expect(githubRepo('https://github.com/o/r/releases'), 'o/r');
    expect(githubRepo('https://github.com/o/r/releases/latest'), 'o/r');
    expect(githubRepo('https://example.com/o/r'), isNull);
  });

  test('splitArgs', () {
    expect(splitArgs('/VERYSILENT "a b" /NORESTART'), ['/VERYSILENT', 'a b', '/NORESTART']);
  });

  group('DirectInstaller', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('avto_test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('GitHub: только пред-релизы — берёт свежий не-черновик', () async {
      final net = PreNet('[{"draft":true,"assets":[{"name":"d-x64.exe","browser_download_url":"https://github.com/o/p/releases/download/v3/d-x64.exe"}]},'
          '{"draft":false,"prerelease":true,"assets":[{"name":"p-x64.exe","browser_download_url":"https://github.com/o/p/releases/download/v2/p-x64.exe"}]}]');
      final d = DirectInstaller(net: net, temp: tmp, run: (e, ar, {timeout, cwd}) async => const ProcResult(0, ''));
      await d.install(const Program(
          name: 'P', group: 'g', source: Source.github, url: 'https://github.com/o/p', silentArgs: '/S'));
      expect(net.downloads.single.toString(), 'https://github.com/o/p/releases/download/v2/p-x64.exe');
    });

    test('GitHub: берёт asset, запускает exe с ключами, удаляет файл', () async {
      final net = FakeNet('{"assets":[{"name":"p-x64.exe","browser_download_url":"https://github.com/o/p/releases/download/v1/p-x64.exe"},'
          '{"name":"p-arm64.exe","browser_download_url":"https://github.com/o/p/releases/download/v1/p-arm64.exe"}]}');
      String? exe;
      List<String>? args;
      final d = DirectInstaller(net: net, temp: tmp, run: (e, ar, {timeout, cwd}) async {
        exe = e;
        args = ar;
        expect(File(e).existsSync(), isTrue);
        return const ProcResult(0, '');
      });
      final r = await d.install(const Program(
          name: 'P', group: 'g', source: Source.github, url: 'https://github.com/o/p', silentArgs: '/VERYSILENT'));
      expect(r, InstallOutcome.installed);
      expect(net.downloads.single.toString(), 'https://github.com/o/p/releases/download/v1/p-x64.exe');
      expect(args, ['/VERYSILENT']);
      expect(File(exe!).existsSync(), isFalse);
    });

    test('msi -> msiexec', () async {
      String? exe;
      List<String>? args;
      final d = DirectInstaller(net: FakeNet(''), temp: tmp, run: (e, a, {timeout, cwd}) async {
        exe = e;
        args = a;
        return const ProcResult(0, '');
      });
      await d.install(const Program(name: 'P', group: 'g', source: Source.url, url: 'https://h/p.msi'));
      expect(exe, endsWith('msiexec.exe'));
      expect(args!.take(1), ['/i']);
      expect(args, containsAll(['/qn', '/norestart']));
    });

    test('http запрещён, плохое расширение — ошибка', () async {
      final d = DirectInstaller(net: FakeNet(''), temp: tmp, run: (e, a, {timeout, cwd}) async => const ProcResult(0, ''));
      expect(d.install(const Program(name: 'P', group: 'g', source: Source.url, url: 'http://h/p.exe')),
          throwsA(isA<InstallException>()));
      expect(d.install(const Program(name: 'P', group: 'g', source: Source.url, url: 'https://h/p.zip')),
          throwsA(isA<InstallException>()));
    });

    test('GitHub: хост asset вне списка — отказ', () async {
      final net = FakeNet('{"assets":[{"name":"p.exe","browser_download_url":"https://evil.example/p.exe"}]}');
      final d = DirectInstaller(net: net, temp: tmp, run: (e, a, {timeout, cwd}) async => const ProcResult(0, ''));
      await expectLater(
          d.install(const Program(name: 'P', group: 'g', source: Source.github, url: 'https://github.com/o/p')),
          throwsA(isA<InstallException>()));
      expect(net.downloads, isEmpty);
      expect(tmp.listSync(), isEmpty);
    });

    test('тип файла по итоговой ссылке после редиректа', () async {
      final net = FakeNet('')..finalUrl = Uri.parse('https://cdn.example/real/setup.msi');
      String? exe;
      final d = DirectInstaller(net: net, temp: tmp, run: (e, a, {timeout, cwd}) async {
        exe = e;
        return const ProcResult(0, '');
      });
      await d.install(const Program(name: 'P', group: 'g', source: Source.url, url: 'https://h/download?id=1'));
      expect(exe, endsWith('msiexec.exe'));
    });

    test('ненулевой код -> ошибка, файл удалён', () async {
      final d = DirectInstaller(net: FakeNet(''), temp: tmp, run: (e, a, {timeout, cwd}) async => const ProcResult(1603, ''));
      await expectLater(
          d.install(const Program(name: 'P', group: 'g', source: Source.url, url: 'https://h/p.exe')),
          throwsA(isA<InstallException>()));
      expect(tmp.listSync(), isEmpty);
    });
  });

  test('detectSilentArgs по сигнатурам', () {
    List<int> b(String sig, {bool tail = false}) {
      final pad = List.filled(3 * 1024 * 1024, 0);
      final x = sig.codeUnits;
      return tail ? [...pad, ...x] : [...x, ...pad];
    }

    expect(detectSilentArgs(b('Inno Setup Setup Data')), '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-');
    expect(detectSilentArgs('xx Nullsoft Install System'.codeUnits), '/S');
    expect(detectSilentArgs('..\x00.wixburn'.codeUnits), '/quiet /norestart');
    expect(detectSilentArgs('InstallShield'.codeUnits), '/s /v/qn');
    expect(detectSilentArgs('--squirrel-install'.codeUnits), '--silent');
    expect(detectSilentArgs('Squirrel'.codeUnits), '--silent');
    expect(detectSilentArgs([1, 2, 3]), '/S');
  });

  group('автоключи', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('au_t_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<List<String>> run(Program p, String content, List<String> log) async {
      late List<String> args;
      final net = FakeNet('')..content = content;
      await DirectInstaller(
        net: net,
        temp: tmp,
        log: log.add,
        run: (e, a, {timeout, cwd}) async {
          args = a;
          return const ProcResult(0, '');
        },
      ).install(p);
      return args;
    }

    test('пусто -> по файлу, в лог тип', () async {
      final log = <String>[];
      final args = await run(
          const Program(name: 'P', group: 'g', source: Source.url, url: 'https://h/p.exe'), 'Nullsoft', log);
      expect(args, ['/S']);
      expect(log.single, contains('NSIS'));
    });

    test('явные ключи приоритетнее', () async {
      final args = await run(
          const Program(name: 'P', group: 'g', source: Source.url, url: 'https://h/p.exe', silentArgs: '/q'),
          'Nullsoft',
          []);
      expect(args, ['/q']);
    });

    test('JSON без silentArgs -> пусто', () {
      final p = decodePrograms('[{"name":"A","group":"g","source":"url","url":"https://x/a.exe"}]');
      expect(p.single.silentArgs, isEmpty);
    });
  });
}
