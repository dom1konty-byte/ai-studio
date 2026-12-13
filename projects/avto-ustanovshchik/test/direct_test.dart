import 'dart:io';

import 'package:avto_ustanovshchik/core/direct.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Asset a(String n) => Asset(n, 'https://x/$n');

class FakeNet implements Net {
  FakeNet(this.json);
  final String json;
  final List<Uri> downloads = [];
  Uri? finalUrl;
  @override
  Future<String> getText(Uri url) async => json;
  @override
  Future<Uri> download(Uri url, File to, {Set<String>? hosts}) async {
    downloads.add(url);
    await to.writeAsString('x');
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
}
