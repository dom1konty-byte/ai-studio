import 'package:damir_trade/services/updater.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> rel(String tag, List<String> names,
    {String host = 'github.com', String scheme = 'https', bool draft = false}) {
  return {
    'tag_name': tag,
    'draft': draft,
    'assets': [
      for (final n in names)
        {
          'name': n,
          'browser_download_url':
              '$scheme://$host/dom1konty-byte/ai-studio/releases/download/$tag/$n',
        },
    ],
  };
}

const apk = ['damir-trade.apk', 'damir-trade.apk.sha256'];
const ipa = ['damir-trade.ipa'];

void main() {
  const a = UpdatePlatform.android;
  const i = UpdatePlatform.ios;

  test('теги своей платформы', () {
    expect(a.buildFromTag('damir-trade-app-v12'), 12);
    expect(a.buildFromTag('damir-trade-ios-v12'), isNull);
    expect(a.buildFromTag('damir-trade-test'), isNull);
    expect(a.buildFromTag('damir-trade-app-v12x'), isNull);
    expect(i.buildFromTag('damir-trade-ios-v7'), 7);
    expect(i.buildFromTag('pk-panel-v7'), isNull);
  });

  test('Android: берёт максимальный номер новее текущего', () {
    final json = [
      rel('damir-trade-app-v5', apk),
      rel('damir-trade-app-v9', apk),
      rel('damir-trade-app-v7', apk),
    ];
    final u = pickUpdate(json, 5, a)!;
    expect(u.build, 9);
    expect(u.version, '1.0.9');
    expect(pickUpdate(json, 9, a), isNull);
  });

  test('другая платформа не подходит', () {
    final json = [rel('damir-trade-ios-v9', ipa)];
    expect(pickUpdate(json, 1, a), isNull);
    expect(pickUpdate(json, 1, i)!.build, 9);
    expect(pickUpdate([rel('damir-trade-app-v9', apk)], 1, i), isNull);
  });

  test('нет файлов: без apk, без sha256, без assets', () {
    expect(pickUpdate([rel('damir-trade-app-v9', [])], 1, a), isNull);
    expect(
      pickUpdate([rel('damir-trade-app-v9', ['damir-trade.apk'])], 1, a),
      isNull,
    );
    expect(
      pickUpdate([rel('damir-trade-app-v9', ['damir-trade.apk.sha256'])], 1, a),
      isNull,
    );
    expect(pickUpdate([{'tag_name': 'damir-trade-ios-v9'}], 1, i), isNull);
  });

  test('iOS: sha256 не нужен', () {
    expect(pickUpdate([rel('damir-trade-ios-v3', ipa)], 1, i)!.shaUrl, isNull);
  });

  test('не https и чужой хост отбрасываются', () {
    expect(
      pickUpdate([rel('damir-trade-app-v9', apk, scheme: 'http')], 1, a),
      isNull,
    );
    expect(
      pickUpdate([rel('damir-trade-app-v9', apk, host: 'evil.example')], 1, a),
      isNull,
    );
    expect(
      pickUpdate(
        [rel('damir-trade-app-v9', apk, host: 'objects.githubusercontent.com')],
        1,
        a,
      ),
      isNotNull,
    );
  });

  test('чёрновик и мусор игнорируются; падает назад на валидный релиз', () {
    expect(pickUpdate('x', 1, a), isNull);
    expect(pickUpdate([1, null, {'tag_name': 5}], 1, a), isNull);
    final json = [
      rel('damir-trade-app-v9', apk, draft: true),
      rel('damir-trade-app-v8', apk, host: 'evil.example'),
      rel('damir-trade-app-v6', apk),
    ];
    expect(pickUpdate(json, 1, a)!.build, 6);
  });

  test('sha256 и ссылки AltStore', () {
    final h = 'a' * 64;
    expect(parseSha256('$h  damir-trade.apk\n'), h);
    expect(parseSha256('abc'), isNull);
    final ipaUrl = Uri.parse('https://github.com/x/y/releases/download/t/f.ipa');
    expect(
      altStoreInstallUri(ipaUrl).toString(),
      'altstore://install?url=https%3A%2F%2Fgithub.com%2Fx%2Fy%2Freleases%2Fdownload%2Ft%2Ff.ipa',
    );
    expect(altStoreSourceUri().scheme, 'altstore');
    expect(altStoreSourceUri().queryParameters['url'], altStoreSourceUrl);
  });
}
