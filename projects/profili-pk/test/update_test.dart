import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/core/update.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/state/update_network.dart';
import 'package:profili_pk/ui/app.dart';

import 'support.dart';

const _base = 'https://github.com/dom1konty-byte/ai-studio/releases/download';

Map<String, Object?> rel(String tag, {bool draft = false, bool pre = false, bool assets = true}) => {
      'tag_name': tag,
      'draft': draft,
      'prerelease': pre,
      'assets': assets
          ? [
              {'name': 'ProfiliPK-setup.exe', 'browser_download_url': '$_base/$tag/ProfiliPK-setup.exe'},
              {'name': 'ProfiliPK-setup.exe.sha256', 'browser_download_url': '$_base/$tag/ProfiliPK-setup.exe.sha256'},
            ]
          : [],
    };

class FakeNet implements UpdateNetwork {
  FakeNet(this.latest, {this.payload = const [0x4D, 0x5A, 3], this.sum});
  UpdateInfo? latest;
  bool fail = false;
  int calls = 0;
  final List<int> payload;
  String? sum;

  @override
  Future<UpdateInfo?> fetchLatest() async {
    calls++;
    if (fail) throw const SocketException('нет сети');
    return latest;
  }

  @override
  Future<String> fetchText(Uri url) async => '${sum ?? sha256.convert(payload)}  ProfiliPK-setup.exe\n';

  @override
  Future<void> download(Uri url, File dest, void Function(int, int) onProgress) async {
    await dest.parent.create(recursive: true);
    await dest.writeAsBytes(payload);
    onProgress(payload.length, payload.length);
  }
}

UpdateInfo info(String v) => UpdateInfo(
      version: v,
      installerUrl: Uri.parse('$_base/profili-pk-v$v/ProfiliPK-setup.exe'),
      checksumUrl: Uri.parse('$_base/profili-pk-v$v/ProfiliPK-setup.exe.sha256'),
    );

void main() {
  test('appVersion совпадает с pubspec', () {
    final m = RegExp(r'^version:\s*([0-9.]+)', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(appVersion, m!.group(1));
  });

  group('выбор релиза', () {
    test('prerelease принимается; draft, чужой префикс и без ассетов — нет', () {
      final r = pickLatestRelease([
        rel('profili-pk-v1.0.0'),
        rel('profili-pk-v1.2.0', pre: true),
        rel('profili-pk-v9.0.0', draft: true),
        rel('chistka-pk-v8.0.0'),
        rel('v7.0.0'),
        rel('profili-pk-v6.0.0', assets: false),
        rel('profili-pk-vмусор'),
      ]);
      expect(r?.version, '1.2.0');
      expect(r?.installerUrl.path, endsWith('ProfiliPK-setup.exe'));
      expect(r?.checksumUrl.path, endsWith('.sha256'));
    });
    test('только чужое или draft: null', () {
      expect(pickLatestRelease([rel('chistka-pk-v2.0.0'), rel('profili-pk-v3.0.0', draft: true)]), isNull);
      expect(pickLatestFromBody(jsonEncode([rel('profili-pk-v2.0.0', pre: true)]))?.version, '2.0.0');
      expect(pickLatestFromBody('не json'), isNull);
    });
    test('адрес ассета из чужого тега отбрасывает релиз', () {
      final r = rel('profili-pk-v2.0.0');
      ((r['assets'] as List)[0] as Map)['browser_download_url'] = '$_base/profili-pk-v1.0.0/ProfiliPK-setup.exe';
      expect(pickLatestRelease([r]), isNull);
    });
  });

  test('разбор sha256 и MZ', () {
    expect(parseSha256('${'A' * 64}  ProfiliPK-setup.exe\n'), 'a' * 64);
    expect(parseSha256('abc'), isNull);
    expect(looksLikeExe([0x4D, 0x5A, 0]), isTrue);
    expect(looksLikeExe([0x50, 0x4B]), isFalse);
  });

  test('раз в сутки', () {
    final now = DateTime(2026, 1, 2, 12);
    expect(isUpdateCheckDue(null, now), isTrue);
    expect(isUpdateCheckDue(now.subtract(const Duration(hours: 23)), now), isFalse);
    expect(isUpdateCheckDue(now.subtract(const Duration(hours: 24)), now), isTrue);
    expect(isUpdateCheckDue(now.add(const Duration(hours: 1)), now), isTrue);
  });

  group('контроллер', () {
    var now = DateTime(2026, 5, 1, 10);
    setUp(() => now = DateTime(2026, 5, 1, 10));

    test('автопроверка раз в сутки', () async {
      final net = FakeNet(info('9.0.0'));
      final rig = Rig(net: net, clock: () => now);
      addTearDown(rig.close);
      await rig.c.autoCheckUpdates();
      expect(net.calls, 1);
      expect(rig.c.availableUpdate?.version, '9.0.0');
      await rig.c.autoCheckUpdates();
      expect(net.calls, 1);
      now = now.add(const Duration(hours: 25));
      await rig.c.autoCheckUpdates();
      expect(net.calls, 2);
    });

    test('сеть упала: отметка не ставится', () async {
      final net = FakeNet(null)..fail = true;
      final rig = Rig(net: net, clock: () => now);
      addTearDown(rig.close);
      await rig.c.autoCheckUpdates();
      expect(rig.c.settings.lastUpdateCheck, isNull);
      expect(await rig.c.checkForUpdates(), UpdateCheck.error);
    });

    test('та же версия: обновления нет', () async {
      final rig = Rig(net: FakeNet(info(appVersion)));
      addTearDown(rig.close);
      expect(await rig.c.checkForUpdates(), UpdateCheck.upToDate);
      expect(rig.c.showUpdateBanner, isFalse);
    });

    test('установка: хеш совпал — флаги Inno и тихий выход', () async {
      final log = <String>[];
      final rig = Rig(net: FakeNet(info('9.0.0')), launch: (exe, a) async => log.add('$exe ${a.join(' ')}'));
      addTearDown(rig.close);
      var exited = false;
      rig.c.onExit = () async => exited = true;
      await rig.c.checkForUpdates();
      expect(await rig.c.installUpdate(), isNull);
      expect(log.single, contains('ProfiliPK-setup-9.0.0.exe /SILENT /SUPPRESSMSGBOXES /NORESTART'));
      expect(exited, isTrue);
    });

    test('установка: хеш не совпал и не MZ — не запускается', () async {
      final log = <String>[];
      final bad = Rig(net: FakeNet(info('9.0.0'), sum: '0' * 64), launch: (e, a) async => log.add(e));
      addTearDown(bad.close);
      await bad.c.checkForUpdates();
      expect(await bad.c.installUpdate(), 'Файл повреждён, попробуйте позже.');
      final notExe = Rig(net: FakeNet(info('9.0.0'), payload: [1, 2, 3]), launch: (e, a) async => log.add(e));
      addTearDown(notExe.close);
      await notExe.c.checkForUpdates();
      expect(await notExe.c.installUpdate(), 'Файл повреждён, попробуйте позже.');
      expect(log, isEmpty);
      expect(notExe.c.updateRoot.listSync(), isEmpty);
    });
  });

  testWidgets('плашка обновления появляется, «Позже» скрывает', (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = Rig(listen: false, net: FakeNet(info('9.9.9')));
    addTearDown(rig.close);
    await tester.pumpWidget(ProfiliApp(controller: rig.c));
    await tester.pump();
    expect(find.byKey(const Key('update-banner')), findsNothing);
    await tester.runAsync(rig.c.checkForUpdates);
    await tester.pump();
    expect(find.text('Доступна версия 9.9.9'), findsOneWidget);
    expect(find.text('Обновить'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update-later')));
    await tester.pump();
    expect(find.byKey(const Key('update-banner')), findsNothing);
  });
}
