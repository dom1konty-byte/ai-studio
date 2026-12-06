import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pk_panel/models/messages.dart';
import 'package:pk_panel/models/pc.dart';
import 'package:pk_panel/services/protocol.dart';

void main() {
  group('HMAC и сообщения', () {
    test('HMAC-SHA256 совпадает с эталонным вектором', () {
      expect(hmacHex('key', 'The quick brown fox jumps over the lazy dog'), 'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8');
    });

    test('auth: токен по сети не уходит, есть mac от nonce', () {
      final m = jsonDecode(authMessage(device: 'Samsung', token: 'SECRET', nonce: 'n1')) as Map;
      expect(m['t'], 'auth');
      expect(m['device'], 'Samsung');
      expect(m['mac'], hmacHex('SECRET', 'n1'));
      expect(jsonEncode(m).contains('SECRET'), isFalse);
    });

    test('cmd и pair', () {
      expect(jsonDecode(cmdMessage(3, 'volume_set', {'value': 40})), {'t': 'cmd', 'n': 3, 'action': 'volume_set', 'args': {'value': 40}});
      expect(jsonDecode(cmdMessage(4, 'lock')), {'t': 'cmd', 'n': 4, 'action': 'lock'});
      expect(jsonDecode(pairMessage(pin: '123456', device: 'S8')), {'t': 'pair', 'pin': '123456', 'device': 'S8'});
    });

    test('подтверждение выключения: mac = HMAC(token, "shutdown:"+nonce)', () {
      final m = jsonDecode(confirmCmdMessage(n: 9, action: 'shutdown', nonce: 'abc', token: 'T')) as Map;
      expect(m['action'], 'shutdown_confirm');
      expect(m['nonce'], 'abc');
      expect(m['mac'], hmacHex('T', 'shutdown:abc'));
    });

    test('паузы переподключения 1→2→5→10 с', () {
      expect(reconnectDelays.map((d) => d.inSeconds), [1, 2, 5, 10]);
    });
  });

  group('разбор сообщений агента', () {
    test('hello', () {
      final m = parseServerMessage('{"t":"hello","proto":1,"agent":"1.0.0","name":"PC","nonce":"xx"}');
      expect(m, isA<HelloMsg>());
      expect((m as HelloMsg).nonce, 'xx');
      expect(m.name, 'PC');
    });

    test('stats: null-датчики остаются null', () {
      final m = parseServerMessage(jsonEncode({
        't': 'stats',
        'cpu': {'load': 12, 'temp': null},
        'gpu': {'load': null, 'temp': null, 'memUsed': null, 'memTotal': null},
        'ram': {'used': 8, 'total': 16},
        'disks': [
          {'name': 'C:', 'active': 5, 'free': 1, 'total': 2},
        ],
        'net': {'down': 1000000, 'up': null},
      })) as StatsMsg;
      expect(m.stats.cpuLoad, 12);
      expect(m.stats.cpuTemp, isNull);
      expect(m.stats.gpuLoad, isNull);
      expect(m.stats.ramPercent, 50);
      expect(m.stats.disks.single.name, 'C:');
      expect(m.stats.netUp, isNull);
    });

    test('catalog: плитки и звук, битые элементы пропускаются', () {
      final m = parseServerMessage(jsonEncode({
        't': 'catalog',
        'tiles': [
          {'id': 'a', 'name': 'Dota', 'kind': 'steam', 'iconPng': base64Encode([1, 2, 3])},
          {'id': 'b', 'name': 'Сайт', 'kind': 'url'},
          {'name': 'без id'},
          'мусор',
        ],
        'audio': {
          'devices': [
            {'id': 'd1', 'name': 'Колонки'},
          ],
          'current': 'd1',
          'volume': 150,
          'muted': true,
        },
      })) as CatalogMsg;
      expect(m.catalog.tiles.map((t) => t.id), ['a', 'b']);
      expect(m.catalog.tiles.first.icon, [1, 2, 3]);
      expect(m.catalog.tiles.last.icon, isNull);
      expect(m.catalog.audio.currentName, 'Колонки');
      expect(m.catalog.audio.volume, 100);
      expect(m.catalog.audio.muted, isTrue);
    });

    test('result, confirm, paired, error', () {
      expect(parseServerMessage('{"t":"result","n":2,"ok":false,"error":"x"}'), isA<ResultMsg>().having((r) => r.ok, 'ok', false).having((r) => r.n, 'n', 2));
      expect(parseServerMessage('{"t":"confirm","n":5,"nonce":"q","ttl":15}'), isA<ConfirmMsg>().having((c) => c.ttl, 'ttl', 15));
      expect(parseServerMessage('{"t":"paired","token":"tok"}'), isA<PairedMsg>());
      expect(parseServerMessage('{"t":"error","code":"bad_pin"}'), isA<ErrorMsg>().having((e) => e.code, 'code', 'bad_pin'));
    });

    test('мусор не роняет разбор', () {
      for (final s in ['', 'не json', '[]', '{}', '{"t":"stats","cpu":5}', '{"t":"result"}', '{"t":"zzz"}']) {
        expect(() => parseServerMessage(s), returnsNormally, reason: s);
      }
      expect(parseServerMessage('не json'), isA<UnknownMsg>());
    });
  });

  group('поиск и хранение', () {
    test('ответ на UDP-поиск', () {
      final pc = DiscoveredPc.fromReply('{"agentId":"a","name":"PC","port":47800,"proto":1}', '192.168.1.5')!;
      expect(pc.ip, '192.168.1.5');
      expect(pc.port, 47800);
      expect(DiscoveredPc.fromReply('{"agentId":"a","name":"PC","port":47800,"proto":2}', '1.1.1.1'), isNull);
      expect(DiscoveredPc.fromReply('мусор', '1.1.1.1'), isNull);
    });

    test('PairedPc туда и обратно', () {
      const pc = PairedPc(agentId: 'a', name: 'PC', ip: '10.0.0.2', port: 47800, certSha256: 'ff', token: 't');
      final back = PairedPc.fromJson(jsonDecode(jsonEncode(pc.toJson())))!;
      expect(back.token, 't');
      expect(back.certSha256, 'ff');
      expect(PairedPc.fromJson({'name': 'x'}), isNull);
    });
  });
}
