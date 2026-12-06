import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pleer/update/updater.dart';

String release(List<String> names) => jsonEncode({
  'assets': [
    for (final n in names) {'name': n, 'browser_download_url': 'https://x/$n', 'size': 10},
  ],
});

Updater updaterWith(http.Response Function(http.Request) h) => Updater(MockClient((r) async => h(r)));

void main() {
  test('новее: есть обновление, запрос с нужным заголовком', () async {
    late http.Request req;
    final u = updaterWith((r) {
      req = r;
      return http.Response(release(['pleer-12.apk']), 200);
    });
    final res = await u.check(11);
    expect(res.outcome, CheckOutcome.available);
    expect(res.info!.build, 12);
    expect(res.info!.url, 'https://x/pleer-12.apk');
    expect(req.url.toString(), releaseApiUrl);
    expect(req.headers['Accept'], 'application/vnd.github+json');
  });

  test('та же или старее: последняя версия', () async {
    final u = updaterWith((_) => http.Response(release(['pleer-12.apk']), 200));
    expect((await u.check(12)).outcome, CheckOutcome.upToDate);
    expect((await u.check(30)).outcome, CheckOutcome.upToDate);
  });

  test('нет подходящего файла', () async {
    final u = updaterWith((_) => http.Response(release(['other.apk', 'pleer-abc.apk']), 200));
    expect((await u.check(1)).outcome, CheckOutcome.failed);
  });

  test('битый JSON и не-JSON', () async {
    expect(parseRelease('{не json'), isNull);
    expect(parseRelease('[]'), isNull);
    expect(parseRelease('{"assets": 5}'), isNull);
    final u = updaterWith((_) => http.Response('{oops', 200));
    expect((await u.check(1)).outcome, CheckOutcome.failed);
  });

  test('ошибка сети и HTTP 404 — молча failed', () async {
    final u1 = Updater(MockClient((_) async => throw Exception('нет сети')));
    expect((await u1.check(1)).outcome, CheckOutcome.failed);
    final u2 = updaterWith((_) => http.Response('', 404));
    expect((await u2.check(1)).outcome, CheckOutcome.failed);
  });
}
