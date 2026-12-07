import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pk_panel/models/messages.dart';
import 'package:pk_panel/models/pc.dart';
import 'package:pk_panel/models/studio.dart';
import 'package:pk_panel/state/connect_controller.dart';
import 'package:pk_panel/services/protocol.dart';

String hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('HMAC и сообщения', () {
    // Векторы посчитаны C#-реализацией агента (AgentCrypto.KeyFromToken / Mac в Agent.Core/Crypto.cs) и совпали с Python.
    test('ключ = SHA-256(UTF-8 токена), не сам токен', () {
      expect(
        hex(macKey('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        hex(macKey('tok-secret')),
        'b45db811118693be2874ea36745d7271d15466e9c1f228c06bc72052d175975b',
      );
    });

    test('mac входа совпадает с вектором агента (hex нижнего регистра, 64 символа)', () {
      expect(
        hmacHex('tok-secret', 'N1'),
        'e359d6f03eea636d532961486485f89531eb26efc9ce461432ef77e9b4b05445',
      );
      expect(
        hmacHex('abc', '00112233445566778899aabbccddeeff'),
        '6e1c07739e256cd6c1a60247813ac7f67754f0fcb29c7ab31b017f5a8a844ce5',
      );
    });

    test('mac подтверждения сна совпадает с вектором агента, сообщение "sleep:"+nonce', () {
      final m = jsonDecode(
        confirmCmdMessage(
          n: 7,
          action: 'sleep',
          nonce: '00112233445566778899aabbccddeeff',
          token: 'abc',
        ),
      ) as Map;
      expect(m, {
        't': 'cmd',
        'n': 7,
        'action': 'sleep_confirm',
        'nonce': '00112233445566778899aabbccddeeff',
        'mac':
            '7c7c91f5aa23ca3c981101b84e111328d86019ef69d1bbdc94131f1a3499e7e3',
      });
    });

    test('auth: токен по сети не уходит, есть mac от nonce', () {
      final m = jsonDecode(
        authMessage(device: 'Samsung', token: 'SECRET', nonce: 'n1'),
      ) as Map;
      expect(m['t'], 'auth');
      expect(m['device'], 'Samsung');
      expect(m['mac'], hmacHex('SECRET', 'n1'));
      expect(jsonEncode(m).contains('SECRET'), isFalse);
    });

    test('audio: разбор громкости, mute, устройства и списка', () {
      final m = parseServerMessage(
        '{"t":"audio","volume":41.6,"muted":true,"current":"d2","devices":[{"id":"d1","name":"A"},{"id":"d2","name":"B"},{"id":3}]}',
      ) as AudioMsg;
      expect(m.audio.volume, 42);
      expect(m.audio.muted, isTrue);
      expect(m.audio.currentName, 'B');
      expect(m.audio.devices.length, 2);
    });

    test('cmd и pair', () {
      expect(jsonDecode(cmdMessage(3, 'volume_set', {'value': 40})), {
        't': 'cmd',
        'n': 3,
        'action': 'volume_set',
        'args': {'value': 40},
      });
      expect(jsonDecode(cmdMessage(4, 'lock')), {
        't': 'cmd',
        'n': 4,
        'action': 'lock',
      });
      expect(
        jsonDecode(pairMessage(pin: '123456', device: 'S8', certSha256: 'ff')),
        {
          't': 'pair',
          'pin': '123456',
          'device': 'S8',
          'cb': pairBinding('123456', 'ff'),
        },
      );
    });

    test('подтверждение выключения: mac = HMAC(token, "shutdown:"+nonce)', () {
      final m = jsonDecode(
        confirmCmdMessage(n: 9, action: 'shutdown', nonce: 'abc', token: 'T'),
      ) as Map;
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
      final m = parseServerMessage(
        '{"t":"hello","proto":1,"agent":"1.0.0","name":"PC","nonce":"xx"}',
      );
      expect(m, isA<HelloMsg>());
      expect((m as HelloMsg).nonce, 'xx');
      expect(m.name, 'PC');
    });

    test('stats: null-датчики остаются null', () {
      final m = parseServerMessage(
        jsonEncode({
          't': 'stats',
          'cpu': {'load': 12, 'temp': null},
          'gpu': {
            'load': null,
            'temp': null,
            'memUsed': null,
            'memTotal': null,
          },
          'ram': {'used': 8, 'total': 16},
          'disks': [
            {'name': 'C:', 'active': 5, 'free': 1, 'total': 2},
          ],
          'net': {'down': 1000000, 'up': null},
        }),
      ) as StatsMsg;
      expect(m.stats.cpuLoad, 12);
      expect(m.stats.cpuTemp, isNull);
      expect(m.stats.gpuLoad, isNull);
      expect(m.stats.ramPercent, 50);
      expect(m.stats.disks.single.name, 'C:');
      expect(m.stats.netUp, isNull);
    });

    test('catalog: плитки и звук, битые элементы пропускаются', () {
      final m = parseServerMessage(
        jsonEncode({
          't': 'catalog',
          'tiles': [
            {
              'id': 'a',
              'name': 'Dota',
              'kind': 'steam',
              'iconPng': base64Encode([1, 2, 3]),
            },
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
        }),
      ) as CatalogMsg;
      expect(m.catalog.tiles.map((t) => t.id), ['a', 'b']);
      expect(m.catalog.tiles.first.icon, [1, 2, 3]);
      expect(m.catalog.tiles.last.icon, isNull);
      expect(m.catalog.audio.currentName, 'Колонки');
      expect(m.catalog.audio.volume, 100);
      expect(m.catalog.audio.muted, isTrue);
    });

    test('result, confirm, paired, error', () {
      expect(
        parseServerMessage('{"t":"result","n":2,"ok":false,"error":"x"}'),
        isA<ResultMsg>()
            .having((r) => r.ok, 'ok', false)
            .having((r) => r.n, 'n', 2),
      );
      expect(
        parseServerMessage('{"t":"confirm","n":5,"nonce":"q","ttl":15}'),
        isA<ConfirmMsg>().having((c) => c.ttl, 'ttl', 15),
      );
      expect(
        parseServerMessage('{"t":"paired","token":"tok"}'),
        isA<PairedMsg>(),
      );
      expect(
        parseServerMessage('{"t":"error","error":"bad_pin"}'),
        isA<ErrorMsg>().having((e) => e.code, 'code', 'bad_pin'),
      );
      expect(parseServerMessage('{"t":"authed"}'), isA<AuthedMsg>());
    });

    test('media: {media:{...}} — трек, can*, обложка; media:null → тишина', () {
      final m = parseServerMessage(
        jsonEncode({
          't': 'media',
          'media': {
            'title': 'Blinding Lights',
            'artist': 'The Weeknd',
            'app': 'Spotify',
            'playing': true,
            'position': 12.5,
            'duration': 200,
            'canPrev': true,
            'canNext': false,
            'canPlayPause': true,
            'canSeek': false,
            'coverPng': base64Encode([9, 8, 7]),
          },
        }),
      ) as MediaMsg;
      final x = m.media!;
      expect(x.title, 'Blinding Lights');
      expect(x.subtitle, 'The Weeknd · Spotify');
      expect(x.playing, isTrue);
      expect(x.position, 12.5);
      expect(x.duration, 200);
      expect(
        [x.canPrev, x.canNext, x.canPlayPause, x.canSeek],
        [true, false, true, false],
      );
      expect(x.cover, [9, 8, 7]);
      expect(m.coverIncluded, isTrue);
      expect(
        (parseServerMessage('{"t":"media","media":null}') as MediaMsg).media,
        isNull,
      );
    });

    test(
      'media: нет coverPng — обложка прежняя; coverPng:null — обложки нет',
      () {
        final same = parseServerMessage(
          '{"t":"media","media":{"title":"X"}}',
        ) as MediaMsg;
        expect(same.coverIncluded, isFalse);
        expect(same.media!.canPrev, isFalse);
        final none = parseServerMessage(
          '{"t":"media","media":{"title":"X","coverPng":null}}',
        ) as MediaMsg;
        expect(none.coverIncluded, isTrue);
        expect(none.media!.cover, isNull);
        expect(
          (parseServerMessage('{"t":"media","media":null}') as MediaMsg).media,
          isNull,
        );
        expect(
          (parseServerMessage(
            '{"t":"media","media":{"title":"X","coverPng":"@@не base64"}}',
          ) as MediaMsg).media!.cover,
          isNull,
        );
      },
    );

    test('studio: сборки, проекты, сессии; gh.ok=false с текстом ошибки', () {
      final m = parseServerMessage(
        jsonEncode({
          't': 'studio',
          'gh': {
            'ok': true,
            'runs': [
              {
                'project': 'p',
                'name': 'сборка',
                'branch': 'b',
                'status': 'completed',
                'conclusion': 'failure',
                'startedAt': '2026-12-06T10:00:00Z',
                'updatedAt': '2026-12-06T10:05:00Z',
              },
              {
                'project': 'q',
                'name': 'тесты',
                'branch': 'q',
                'status': 'in_progress',
                'conclusion': null,
                'startedAt': '2026-12-06T10:00:00Z',
                'updatedAt': null,
              },
              5,
            ],
          },
          'projects': [
            {
              'slug': 'pleer',
              'name': 'Плеер',
              'stage': 'Дизайн',
              'waitingYes': true,
            },
          ],
          'sessions': [
            {
              'project': 'pleer',
              'title': 'дизайн',
              'where': 'pc',
              'activeMinutes': 3,
              'idleMinutes': 1,
            },
          ],
        }),
      ) as StudioMsg;
      final s = m.studio;
      expect(s.ghOk, isTrue);
      expect(s.runs, hasLength(2));
      expect(s.runs.first.failed, isTrue);
      expect(s.runs.last.running, isTrue);
      expect(s.runs.first.startedAt, DateTime.utc(2026, 12, 6, 10));
      expect(s.projects.single.waitingYes, isTrue);
      expect(s.sessions.single.activeMinutes, 3);
      expect(s.sessions.single.idleMinutes, 1);
      expect(s.sessions.single.whereLabel, 'Claude Code на ПК');

      expect(s.accounts, isNull); // старый агент без поля
      expect(s.sessions.single.account, '');

      final acc = (parseServerMessage(
        jsonEncode({
          't': 'studio',
          'accounts': [
            {
              'name': 'main',
              'status': 'ok',
              'fiveHour': {'used': 85, 'resetsAt': '2026-12-06T13:40:00Z'},
              'week': {'used': 30.5, 'resetsAt': '2026-12-07T04:00:00Z'},
              'weekModel': {
                'name': 'Opus',
                'used': 120,
                'resetsAt': '2026-12-07T04:00:00Z',
              },
            },
            {'name': 'a2', 'status': 'expired', 'fiveHour': null},
            {'name': 'a3', 'status': 'error', 'message': 'сеть'},
            {'name': 'a4', 'status': 'no_login'},
            {
              'name': 'a5',
              'status': 'ok',
              'fiveHour': {'used': 'x'},
            },
            7,
          ],
          'sessions': [
            {'project': 'p', 'account': 'main'},
          ],
        }),
      ) as StudioMsg).studio;
      expect(acc.accounts, hasLength(5));
      final a = acc.accounts!;
      expect(a[0].ok, isTrue);
      expect(a[0].fiveHour!.used, 85);
      expect(a[0].fiveHour!.resetsAt, DateTime.utc(2026, 12, 6, 13, 40));
      expect(a[0].week!.used, 30.5);
      expect(a[0].weekModel!.name, 'Opus');
      expect(a[0].weekModel!.used, 100); // зажато до 0–100
      expect(a[1].problemText, 'Вход устарел — открой Claude Code');
      expect(a[1].fiveHour, isNull);
      expect(a[2].problemText, 'сеть');
      expect(a[3].problemText, 'Нет входа');
      expect(a[4].fiveHour, isNull); // мусор в used
      expect(
        const ClaudeAccount(name: 'x', status: 'error').problemText,
        'Лимиты недоступны',
      );
      expect(acc.sessions.single.account, 'main');

      final bad = (parseServerMessage(
        '{"t":"studio","gh":{"ok":false,"error":"not logged in"},"projects":[],"sessions":[]}',
      ) as StudioMsg).studio;
      expect(bad.ghOk, isFalse);
      expect(bad.ghError, 'not logged in');
      expect(bad.runs, isEmpty);
    });

    test('относительное время: мин, ч, вчера', () {
      final now = DateTime.utc(2026, 12, 6, 12);
      expect(ago(now.subtract(const Duration(seconds: 20)), now), 'только что');
      expect(
        ago(now.subtract(const Duration(minutes: 14)), now),
        '14 мин назад',
      );
      expect(
        ago(now.subtract(const Duration(minutes: 2)), now, suffix: false),
        '2 мин',
      );
      expect(ago(now.subtract(const Duration(hours: 3)), now), '3 ч назад');
      expect(ago(now.subtract(const Duration(hours: 30)), now), 'вчера');
      expect(ago(now.subtract(const Duration(days: 5)), now), '5 дн назад');
      expect(ago(null, now), '');
    });

    test('коды result.error → причина по-русски', () {
      for (final c in [
        'unknown_action',
        'bad_args',
        'unknown_tile',
        'tile_unavailable',
        'unknown_device',
        'confirm_failed',
        'rate_limited',
      ]) {
        expect(resultErrorReason(c), isNotEmpty, reason: c);
      }
      expect(resultErrorReason('failed'), '');
      expect(resultErrorReason(null), '');
    });

    test('коды ошибок сопряжения', () {
      for (final c in [
        'pin_burned',
        'pin_expired',
        'pairing_closed',
        'too_many_devices',
      ]) {
        expect(pairErrorText(c), isNot('ПК отклонил сопряжение'), reason: c);
      }
    });

    test('мусор не роняет разбор', () {
      for (final s in [
        '',
        'не json',
        '[]',
        '{}',
        '{"t":"stats","cpu":5}',
        '{"t":"result"}',
        '{"t":"zzz"}',
      ]) {
        expect(() => parseServerMessage(s), returnsNormally, reason: s);
      }
      expect(parseServerMessage('не json'), isA<UnknownMsg>());
    });
  });

  group('поиск и хранение', () {
    test('ответ на UDP-поиск', () {
      final pc = DiscoveredPc.fromReply(
        '{"agentId":"a","name":"PC","port":47800,"proto":1}',
        '192.168.1.5',
      )!;
      expect(pc.ip, '192.168.1.5');
      expect(pc.port, 47800);
      expect(
        DiscoveredPc.fromReply(
          '{"agentId":"a","name":"PC","port":47800,"proto":2}',
          '1.1.1.1',
        ),
        isNull,
      );
      expect(DiscoveredPc.fromReply('мусор', '1.1.1.1'), isNull);
    });

    test('PairedPc туда и обратно', () {
      const pc = PairedPc(
        agentId: 'a',
        name: 'PC',
        ip: '10.0.0.2',
        port: 47800,
        certSha256: 'ff',
        token: 't',
      );
      final back = PairedPc.fromJson(jsonDecode(jsonEncode(pc.toJson())))!;
      expect(back.token, 't');
      expect(back.certSha256, 'ff');
      expect(PairedPc.fromJson({'name': 'x'}), isNull);
    });
  });
}
