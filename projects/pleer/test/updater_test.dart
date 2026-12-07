import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pleer/update/updater.dart';

Map<String, Object> rel(String tag, List<String> names) => {
  'tag_name': tag,
  'assets': [
    for (final n in names) {'name': n, 'browser_download_url': 'https://github.com/d/$tag/$n', 'size': 10},
  ],
};

String release(List<String> names, {int build = 12}) => jsonEncode([
  rel('pleer-app-v$build', names),
  rel('pleer-app-v${build - 1}', ['pleer.apk', 'pleer.apk.sha256']),
  rel('pleer-test', ['pleer.apk']),
  rel('other-app-v99', ['pleer.apk', 'pleer.apk.sha256']),
]);

Updater updaterWith(http.Response Function(http.Request) h) => Updater(MockClient((r) async => h(r)));

void main() {
  test('новее: есть обновление, запрос с нужным заголовком', () async {
    late http.Request req;
    final u = updaterWith((r) {
      req = r;
      return http.Response(release(['pleer.apk', 'pleer.apk.sha256']), 200);
    });
    final res = await u.check(11);
    expect(res.outcome, CheckOutcome.available);
    expect(res.info!.build, 12);
    expect(res.info!.url, 'https://github.com/d/pleer-app-v12/pleer.apk');
    expect(res.info!.shaUrl, 'https://github.com/d/pleer-app-v12/pleer.apk.sha256');
    expect(req.url.toString(), releaseApiUrl);
    expect(req.headers['Accept'], 'application/vnd.github+json');
  });

  test('та же или старее: последняя версия', () async {
    final u = updaterWith((_) => http.Response(release(['pleer.apk', 'pleer.apk.sha256']), 200));
    expect((await u.check(12)).outcome, CheckOutcome.upToDate);
    expect((await u.check(30)).outcome, CheckOutcome.upToDate);
  });

  test('нет подходящего файла', () async {
    // у v12 нет .sha256 → берётся v11
    final u = updaterWith((_) => http.Response(release(['pleer.apk']), 200));
    final r = await u.check(1);
    expect(r.info!.build, 11);
    final none = updaterWith((_) => http.Response(jsonEncode([rel('pleer-test', ['pleer.apk'])]), 200));
    expect((await none.check(1)).outcome, CheckOutcome.failed);
  });

  test('битый JSON и не-JSON', () async {
    expect(parseRelease('{не json'), isNull);
    expect(parseRelease('[]'), isNull);
    expect(parseRelease('{"assets": 5}'), isNull);
    expect(parseSha('ABC'), isNull);
    expect(parseSha('${'a' * 64}  pleer.apk'), 'a' * 64);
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
