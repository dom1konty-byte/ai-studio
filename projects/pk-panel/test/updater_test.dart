import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pk_panel/services/updater.dart';

const _apk =
    'https://github.com/dom1konty-byte/ai-studio/releases/download/pk-panel-app-v7/PK-panel.apk';
const _sha = '$_apk.sha256';

Map<String, Object?> release(
  String tag, {
  bool draft = false,
  bool withSha = true,
  String? apkUrl,
}) => {
  'tag_name': tag,
  'draft': draft,
  'assets': [
    {'name': 'PK-panel.apk', 'browser_download_url': apkUrl ?? _apk},
    if (withSha) {'name': 'PK-panel.apk.sha256', 'browser_download_url': _sha},
  ],
};

class FakeInstaller implements ApkInstaller {
  FakeInstaller(this.dir, {this.allowed = true});
  final String dir;
  bool allowed;
  final installed = <String>[];
  int settingsOpened = 0;
  @override
  Future<bool> canInstall() async => allowed;
  @override
  Future<String> cacheDir() async => dir;
  @override
  Future<void> install(String path) async => installed.add(path);
  @override
  Future<void> openInstallSettings() async => settingsOpened++;
}

void main() {
  group('выбор релиза', () {
    test('тег pk-panel-app-v<число>', () {
      expect(buildFromTag('pk-panel-app-v12'), 12);
      expect(buildFromTag('pk-panel-app-v'), isNull);
      expect(buildFromTag('pk-panel-app-v1.2'), isNull);
      expect(buildFromTag('pk-panel-agent-v9'), isNull);
      expect(buildFromTag('pk-panel-v80'), 80);
      expect(buildFromTag('pk-panel-v'), isNull);
      expect(buildFromTag('pk-panel-test'), isNull);
      expect(buildFromTag('xpk-panel-app-v3'), isNull);
    });

    test(
      'берёт максимальный номер > своего; чужие теги и черновики пропускает',
      () {
        final json = [
          release('pk-panel-agent-v99'),
          release('pk-panel-app-v5'),
          release('pk-panel-app-v9', draft: true),
          release('pk-panel-app-v7'),
          release('pk-panel-app-v6'),
        ];
        expect(pickUpdate(json, 4)!.build, 7);
        expect(pickUpdate(json, 7), isNull);
        expect(pickUpdate(json, 100), isNull);
        expect(pickUpdate('мусор', 1), isNull);
        expect(pickUpdate([5, null, {}], 1), isNull);
      },
    );

    test('нет файла sha256 или чужой хост — релиз не подходит', () {
      expect(
        pickUpdate([release('pk-panel-app-v7', withSha: false)], 1),
        isNull,
      );
      expect(
        pickUpdate([
          release('pk-panel-app-v7', apkUrl: 'https://evil.com/PK-panel.apk'),
        ], 1),
        isNull,
      );
      expect(
        pickUpdate([
          release('pk-panel-app-v7', apkUrl: 'http://github.com/PK-panel.apk'),
        ], 1),
        isNull,
      );
    });

    test('разрешены только https и хосты GitHub', () {
      expect(isAllowedUrl(Uri.parse('https://github.com/a')), isTrue);
      expect(
        isAllowedUrl(Uri.parse('https://objects.githubusercontent.com/a')),
        isTrue,
      );
      expect(
        isAllowedUrl(
          Uri.parse('https://release-assets.githubusercontent.com/a'),
        ),
        isTrue,
      );
      expect(isAllowedUrl(Uri.parse('http://github.com/a')), isFalse);
      expect(isAllowedUrl(Uri.parse('https://github.com.evil.com/a')), isFalse);
      expect(isAllowedUrl(Uri.parse('https://api.github.com/a')), isFalse);
    });

    test('sha256: «hex  имя», заглавные, мусор', () {
      final h = sha256.convert([1, 2, 3]).toString();
      expect(parseSha256('$h  PK-panel.apk\n'), h);
      expect(parseSha256(h.toUpperCase()), h);
      expect(parseSha256('не хеш'), isNull);
      expect(parseSha256('abc'), isNull);
    });
  });

  group('UpdateService', () {
    late Directory tmp;
    late FakeInstaller inst;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('upd');
      inst = FakeInstaller('${tmp.path}/updates');
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    UpdateService svc(MockClient c, {int build = 1}) => UpdateService(
      client: c,
      installer: inst,
      currentBuild: () async => build,
    );

    test('check: находит обновление по ответу GitHub', () async {
      final calls = <Uri>[];
      final s = svc(
        MockClient((r) async {
          calls.add(r.url);
          return http.Response(jsonEncode([release('pk-panel-app-v7')]), 200);
        }),
      );
      final u = await s.check();
      expect(u!.build, 7);
      expect(calls.single.toString(), releasesUrl);
      expect(
        await svc(
          MockClient((r) async => http.Response('[]', 200)),
          build: 7,
        ).check(),
        isNull,
      );
    });

    test('check: понятные ошибки', () async {
      Future<String> msg(MockClient c) async {
        try {
          await svc(c).check();
        } on UpdateException catch (e) {
          return e.message;
        }
        return '';
      }

      expect(
        await msg(MockClient((r) async => http.Response('', 403))),
        contains('подождать'),
      );
      expect(
        await msg(MockClient((r) async => http.Response('', 500))),
        contains('500'),
      );
      expect(
        await msg(MockClient((r) async => http.Response('not json', 200))),
        contains('непонятный'),
      );
      expect(
        await msg(MockClient((r) async => throw http.ClientException('x'))),
        'Нет интернета',
      );
    });

    final bytes = List<int>.generate(5000, (i) => i % 251);
    final good = sha256.convert(bytes).toString();

    MockClient downloadClient({
      String? sha,
      List<Uri>? seen,
      Map<String, http.Response>? override,
    }) => MockClient.streaming((req, body) async {
      seen?.add(req.url);
      if (req.url.host != 'api.github.com') {
        expect(req.followRedirects, isFalse);
      }
      final path = req.url.toString();
      if (override != null && override.containsKey(path)) {
        final o = override[path]!;
        return http.StreamedResponse(
          Stream.value(o.bodyBytes),
          o.statusCode,
          headers: o.headers,
          contentLength: o.bodyBytes.length,
        );
      }
      if (path == _sha) {
        final b = utf8.encode('${sha ?? good}  PK-panel.apk');
        return http.StreamedResponse(Stream.value(b), 200);
      }
      return http.StreamedResponse(
        Stream.fromIterable([bytes.sublist(0, 2000), bytes.sublist(2000)]),
        200,
        contentLength: bytes.length,
      );
    });

    final info = UpdateInfo(
      build: 7,
      apkUrl: Uri.parse(_apk),
      shaUrl: Uri.parse(_sha),
    );

    test('download: скачивает, сверяет sha256, пишет прогресс', () async {
      final progress = <double>[];
      final path = await svc(downloadClient())
          .download(info, onProgress: progress.add);
      expect(File(path).readAsBytesSync(), bytes);
      expect(path, startsWith(tmp.path));
      expect(progress.first, closeTo(0.4, 0.001));
      expect(progress.last, 1);
    });

    test('download: хеш не совпал — файл удалён, ошибка', () async {
      final s = svc(downloadClient(sha: 'a' * 64));
      await expectLater(
        s.download(info),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'm',
            contains('контрольная сумма'),
          ),
        ),
      );
      expect(File('${tmp.path}/updates/PK-panel.apk').existsSync(), isFalse);
    });

    test('download: редирект на разрешённый хост проходит', () async {
      final seen = <Uri>[];
      final cdn = 'https://objects.githubusercontent.com/x/PK-panel.apk';
      final c = downloadClient(
        seen: seen,
        override: {
          _apk: http.Response('', 302, headers: {'location': cdn}),
        },
      );
      // после редиректа CDN отдаёт тот же файл (по умолчанию ветка «байты»)
      final path = await svc(c).download(info);
      expect(File(path).lengthSync(), bytes.length);
      expect(
        seen.map((u) => u.host),
        contains('objects.githubusercontent.com'),
      );
    });

    test(
      'download: редирект на чужой хост или http — отказ, файл не создан',
      () async {
        for (final loc in [
          'https://evil.com/a.apk',
          'http://github.com/a.apk',
        ]) {
          final c = downloadClient(
            override: {
              _apk: http.Response('', 302, headers: {'location': loc}),
            },
          );
          await expectLater(
            svc(c).download(info),
            throwsA(
              isA<UpdateException>().having(
                (e) => e.message,
                'm',
                contains('небезопасна'),
              ),
            ),
          );
          expect(
            File('${tmp.path}/updates/PK-panel.apk').existsSync(),
            isFalse,
          );
        }
      },
    );

    test('download: бесконечные редиректы и ошибка сервера', () async {
      final loop = downloadClient(
        override: {
          _apk: http.Response('', 302, headers: {'location': _apk}),
        },
      );
      await expectLater(
        svc(loop).download(info),
        throwsA(isA<UpdateException>()),
      );
      final c404 = downloadClient(override: {_apk: http.Response('', 404)});
      await expectLater(
        svc(c404).download(info),
        throwsA(
          isA<UpdateException>().having((e) => e.message, 'm', contains('404')),
        ),
      );
    });

    test(
      'UpdateController: нет разрешения — просит настройку, потом ставит',
      () async {
        final c = UpdateController(
          svc(
            downloadClient(
              override: {
                releasesUrl: http.Response(
                  jsonEncode([release('pk-panel-app-v7')]),
                  200,
                ),
              },
            ),
          ),
        );
        expect(await c.check(), isTrue);
        expect(c.phase, UpdatePhase.available);
        inst.allowed = false;
        await c.install();
        expect(c.phase, UpdatePhase.needPermission);
        expect(inst.installed, isEmpty);
        await c.openPermissionSettings();
        expect(inst.settingsOpened, 1);
        inst.allowed = true;
        await c.install();
        expect(inst.installed, hasLength(1));
        expect(c.phase, UpdatePhase.available);
        c.dispose();
      },
    );
  });
}
