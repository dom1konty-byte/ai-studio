import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pk_panel/models/messages.dart';
import 'package:pk_panel/models/pc.dart';
import 'package:pk_panel/services/connection.dart';
import 'package:pk_panel/services/pairing.dart';
import 'package:pk_panel/services/protocol.dart';
import 'package:pk_panel/state/connect_controller.dart';
import 'package:pk_panel/state/panel_controller.dart';

import 'support/fakes.dart';

PcConnection _conn(FakeNet net) =>
    PcConnection(pc: testPc, factory: net.connect, deviceName: 'S8');

void main() {
  test(
    'вход: после hello уходит auth с HMAC, отпечаток передаётся в фабрику',
    () {
      fakeAsync((fa) {
        final net = FakeNet();
        final c = _conn(net)..start();
        fa.flushMicrotasks();
        expect(net.calls.single.pinned, 'abc123');
        expect(net.calls.single.host, '192.168.1.10');
        net.last.say(helloMsg('N1'));
        fa.flushMicrotasks();
        expect(net.last.sent.single, {
          't': 'auth',
          'device': 'S8',
          'mac': hmacHex('tok-secret', 'N1'),
        });
        expect(c.status, LinkStatus.connecting);
        net.last.say(catalogMsg());
        fa.flushMicrotasks();
        expect(c.status, LinkStatus.online);
        c.dispose();
      });
    },
  );

  test('вход: {t:"authed"} переводит в онлайн ещё до каталога', () {
    fakeAsync((fa) {
      final net = FakeNet();
      final c = _conn(net)..start();
      fa.flushMicrotasks();
      net.last.say(helloMsg('N1'));
      net.last.say({'t': 'authed'});
      fa.flushMicrotasks();
      expect(c.status, LinkStatus.online);
      c.dispose();
    });
  });

  test(
    'сертификат изменился: unauthorized «подключите заново», повторов нет',
    () {
      fakeAsync((fa) {
        final net = FakeNet()..cert = 'другой';
        final c = _conn(net)..start();
        fa.flushMicrotasks();
        expect(c.status, LinkStatus.unauthorized);
        expect(c.problem, LinkProblem.certificate);
        expect(net.transports, isEmpty);
        fa.elapse(const Duration(minutes: 1));
        expect(net.calls.length, 1);
        c.dispose();
      });
    },
  );

  test('версия протокола не совпала: unauthorized/protocol, auth не шлём', () {
    fakeAsync((fa) {
      final net = FakeNet();
      final c = _conn(net)..start();
      fa.flushMicrotasks();
      net.last.say({...helloMsg(), 'proto': 2});
      fa.flushMicrotasks();
      expect(c.status, LinkStatus.unauthorized);
      expect(c.problem, LinkProblem.protocol);
      expect(net.last.sent, isEmpty);
      c.dispose();
    });
  });

  group('смена IP ПК', () {
    const moved = DiscoveredPc(
      agentId: 'a1',
      name: 'DAMIR-PC',
      ip: '192.168.1.77',
      port: 47800,
    );

    test('после 3 неудач — UDP-поиск по agentId, новый ip сохраняется и идёт подключение', () {
      fakeAsync((fa) {
        final net = FakeNet()..failNext = 3;
        final disc = FakeDiscovery()
          ..reply = [
            const DiscoveredPc(
              agentId: 'чужой',
              name: 'X',
              ip: '10.9.9.9',
              port: 1,
            ),
            moved,
          ];
        PairedPc? saved;
        final c = PcConnection(
          pc: testPc,
          factory: net.connect,
          deviceName: 'S8',
          discovery: disc,
          onPcMoved: (p) async => saved = p,
        )..start();
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 1)); // попытка 2
        fa.elapse(
          const Duration(seconds: 2),
        ); // попытка 3 — третья неудача запускает поиск
        fa.flushMicrotasks();
        expect(disc.searches, 1);
        expect(saved!.ip, '192.168.1.77');
        expect(saved!.token, 'tok-secret');
        expect(saved!.certSha256, 'abc123');
        expect(
          net.calls.last.host,
          '192.168.1.77',
          reason: 'подключились по новому адресу',
        );
        net.last.say(helloMsg());
        net.last.say(statsMsg());
        fa.flushMicrotasks();
        expect(c.status, LinkStatus.online);
        c.dispose();
      });
    });

    test('до 3 неудач поиска нет; тот же адрес — ничего не сохраняем', () {
      fakeAsync((fa) {
        final net = FakeNet()..failNext = 100;
        final disc = FakeDiscovery()..reply = [testDiscovered];
        var saves = 0;
        final c = PcConnection(
          pc: testPc,
          factory: net.connect,
          deviceName: 'S8',
          discovery: disc,
          onPcMoved: (p) async => saves++,
        )..start();
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 1));
        expect(disc.searches, 0);
        fa.elapse(const Duration(seconds: 2));
        fa.flushMicrotasks();
        expect(disc.searches, 1);
        expect(saves, 0);
        c.dispose();
      });
    });
  });

  test(
    'переподключение: паузы 1, 2, 5, 10, 10 с; после успеха отсчёт заново',
    () {
      fakeAsync((fa) {
        final net = FakeNet()..failNext = 100;
        final c = _conn(net)..start();
        fa.flushMicrotasks();
        expect(net.calls.length, 1);
        void expectAfter(int seconds, int calls) {
          fa.elapse(
            Duration(seconds: seconds) - const Duration(milliseconds: 1),
          );
          expect(
            net.calls.length,
            calls - 1,
            reason: 'раньше $seconds с попытки нет',
          );
          fa.elapse(const Duration(milliseconds: 1));
          expect(net.calls.length, calls);
        }

        expectAfter(1, 2);
        expectAfter(2, 3);
        expectAfter(5, 4);
        expectAfter(10, 5);
        expectAfter(10, 6);
        // связь появилась
        net.failNext = 0;
        fa.elapse(const Duration(seconds: 10));
        net.last.say(helloMsg());
        net.last.say(statsMsg());
        fa.flushMicrotasks();
        expect(c.status, LinkStatus.online);
        // новый обрыв — снова с 1 с
        net.last.drop();
        fa.flushMicrotasks();
        expect(c.status, LinkStatus.offline);
        final before = net.calls.length;
        fa.elapse(const Duration(seconds: 1));
        expect(net.calls.length, before + 1);
        c.dispose();
      });
    },
  );

  test('«Повторить» подключает сразу, не дожидаясь паузы', () {
    fakeAsync((fa) {
      final net = FakeNet()..failNext = 1;
      final c = _conn(net)..start();
      fa.flushMicrotasks();
      expect(c.status, LinkStatus.offline);
      c.retryNow();
      fa.flushMicrotasks();
      expect(net.calls.length, 2);
      c.dispose();
    });
  });

  test('агент не узнал токен (error до входа): unauthorized, повторов нет', () {
    fakeAsync((fa) {
      final net = FakeNet();
      final c = _conn(net)..start();
      fa.flushMicrotasks();
      net.last.say(helloMsg());
      net.last.say({'t': 'error', 'error': 'auth_failed'});
      fa.flushMicrotasks();
      expect(c.status, LinkStatus.unauthorized);
      fa.elapse(const Duration(minutes: 1));
      expect(net.calls.length, 1);
      c.dispose();
    });
  });

  test('команда: номер растёт, ответ result находит свой запрос', () {
    fakeAsync((fa) {
      final net = FakeNet();
      final c = _conn(net)..start();
      fa.flushMicrotasks();
      net.last.say(helloMsg());
      net.last.say(catalogMsg());
      fa.flushMicrotasks();
      ServerMessage? r1;
      ServerMessage? r2;
      c.request('lock').then((v) => r1 = v);
      c.request('volume_set', {'value': 5}).then((v) => r2 = v);
      fa.flushMicrotasks();
      final cmds = net.last.sent.where((m) => m['t'] == 'cmd').toList();
      expect(cmds.map((m) => m['n']), [1, 2]);
      net.last.say({'t': 'result', 'n': 2, 'ok': true});
      fa.flushMicrotasks();
      expect(r1, isNull);
      expect(r2, isA<ResultMsg>());
      net.last.say({'t': 'result', 'n': 1, 'ok': false});
      fa.flushMicrotasks();
      expect((r1! as ResultMsg).ok, isFalse);
      c.dispose();
    });
  });

  test('команда без связи и без ответа: RequestFailed', () {
    fakeAsync((fa) {
      final net = FakeNet();
      final c = _conn(net);
      Object? err;
      c.request('lock').catchError((Object e) {
        err = e;
        return const UnknownMsg();
      });
      fa.flushMicrotasks();
      expect(err, isA<RequestFailed>());

      c.start();
      fa.flushMicrotasks();
      net.last.say(helloMsg());
      net.last.say(catalogMsg());
      fa.flushMicrotasks();
      err = null;
      c.request('lock').catchError((Object e) {
        err = e;
        return const UnknownMsg();
      });
      fa.elapse(const Duration(seconds: 9));
      expect(err, isA<RequestFailed>());
      c.dispose();
    });
  });

  group('PanelController', () {
    test(
      'двухшаговое выключение: shutdown → confirm → shutdown_confirm с mac',
      () {
        fakeAsync((fa) {
          final net = FakeNet();
          final c = _conn(net)..start();
          final p = PanelController(connection: c);
          fa.flushMicrotasks();
          net.last.say(helloMsg());
          net.last.say(catalogMsg());
          fa.flushMicrotasks();
          PowerConfirm? pc;
          p.requestPower('shutdown').then((v) => pc = v);
          fa.flushMicrotasks();
          final n = net.last.lastCmd('shutdown')!['n'];
          expect(
            net.last.lastCmd('shutdown_confirm'),
            isNull,
            reason: 'без подтверждения не выключаем',
          );
          net.last.say({'t': 'confirm', 'n': n, 'nonce': 'NN', 'ttl': 15});
          fa.flushMicrotasks();
          expect(pc!.nonce, 'NN');
          expect(pc!.ttl, const Duration(seconds: 15));
          p.confirmPower(pc!);
          fa.flushMicrotasks();
          final cmd = net.last.lastCmd('shutdown_confirm')!;
          expect(cmd['mac'], hmacHex('tok-secret', 'shutdown:NN'));
          p.dispose();
          c.dispose();
        });
      },
    );

    test('произвольное действие через requestPower не проходит', () {
      fakeAsync((fa) {
        final net = FakeNet();
        final c = _conn(net)..start();
        final p = PanelController(connection: c);
        fa.flushMicrotasks();
        net.last.say(helloMsg());
        net.last.say(catalogMsg());
        fa.flushMicrotasks();
        PowerConfirm? pc = const PowerConfirm(
          action: 'x',
          nonce: 'x',
          ttl: Duration.zero,
        );
        p.requestPower('format_c').then((v) => pc = v);
        fa.flushMicrotasks();
        expect(pc, isNull);
        expect(net.last.sent.where((m) => m['t'] == 'cmd'), isEmpty);
        p.dispose();
        c.dispose();
      });
    });

    test('audio обновляет звук; громкость держится оптимистично до audio с тем же значением', () {
      fakeAsync((fa) {
        final net = FakeNet();
        final c = _conn(net)..start();
        final p = PanelController(connection: c);
        fa.flushMicrotasks();
        net.last.say(helloMsg());
        net.last.say(catalogMsg());
        fa.flushMicrotasks();
        expect(p.audio.volume, 62);
        net.last.say({
          't': 'audio',
          'volume': 10,
          'muted': true,
          'current': 'd2',
          'devices': [
            {'id': 'd1', 'name': 'Колонки'},
            {'id': 'd2', 'name': 'Наушники'},
          ],
        });
        fa.flushMicrotasks();
        expect(p.audio.volume, 10);
        expect(p.audio.muted, isTrue);
        expect(p.audio.currentName, 'Наушники');
        expect(p.tiles.length, 7, reason: 'плитки не теряются');

        p.setVolume(80);
        fa.flushMicrotasks();
        expect(p.audio.volume, 80, reason: 'сразу показываем отправленное');
        net.last.say({
          't': 'audio',
          'volume': 30,
          'muted': true,
          'current': 'd2',
          'devices': [],
        });
        fa.flushMicrotasks();
        expect(
          p.audio.volume,
          80,
          reason: 'устаревший audio не откатывает ползунок',
        );
        net.last.say({
          't': 'audio',
          'volume': 80,
          'muted': true,
          'current': 'd2',
          'devices': [],
        });
        fa.flushMicrotasks();
        expect(p.audio.volume, 80);
        net.last.say({
          't': 'audio',
          'volume': 45,
          'muted': true,
          'current': 'd2',
          'devices': [],
        });
        fa.flushMicrotasks();
        expect(
          p.audio.volume,
          45,
          reason: 'после подтверждения снова верим агенту',
        );
        p.dispose();
        c.dispose();
      });
    });

    test('громкость: без подтверждения откат через 2,5 с; ok результата обновляет локально; ошибка снимает', () {
      fakeAsync((fa) {
        final net = FakeNet();
        final c = _conn(net)..start();
        final p = PanelController(connection: c);
        final errors = <String>[];
        p.errors.listen(errors.add);
        fa.flushMicrotasks();
        net.last.say(helloMsg());
        net.last.say(catalogMsg());
        fa.flushMicrotasks();
        p.setVolume(20);
        fa.flushMicrotasks();
        expect(p.audio.volume, 20);
        net.last.say({
          't': 'result',
          'n': net.last.lastCmd('volume_set')!['n'],
          'ok': true,
        });
        fa.flushMicrotasks();
        expect(
          p.catalog!.audio.volume,
          20,
          reason: 'ok → локальное состояние обновлено',
        );
        fa.elapse(const Duration(milliseconds: 2600));
        expect(p.audio.volume, 20);

        p.toggleMute();
        fa.flushMicrotasks();
        expect(p.audio.muted, isTrue);
        expect(net.last.lastCmd('volume_mute')!['args'], {'muted': true});
        net.last.say({
          't': 'result',
          'n': net.last.lastCmd('volume_mute')!['n'],
          'ok': false,
          'error': 'failed',
        });
        fa.flushMicrotasks();
        expect(p.audio.muted, isFalse, reason: 'отказ — возвращаем как было');
        expect(errors, hasLength(1));

        // без ответа вообще: через 2,5 с показываем то, что говорит агент
        net.last.say({
          't': 'audio',
          'volume': 20,
          'muted': false,
          'current': 'd1',
          'devices': [],
        });
        p.setVolume(70);
        fa.flushMicrotasks();
        expect(p.audio.volume, 70);
        fa.elapse(const Duration(milliseconds: 2500));
        expect(p.audio.volume, 20);
        p.dispose();
        c.dispose();
      });
    });

    test(
      'ошибка result → «Не удалось: …»; показатели не чаще заданной частоты',
      () {
        fakeAsync((fa) {
          var now = DateTime(2026);
          final net = FakeNet();
          final c = _conn(net)..start();
          final p = PanelController(
            connection: c,
            refresh: const Duration(seconds: 2),
            now: () => now,
          );
          final errors = <String>[];
          p.errors.listen(errors.add);
          fa.flushMicrotasks();
          net.last.say(helloMsg());
          net.last.say(statsMsg(cpu: 10));
          fa.flushMicrotasks();
          expect(p.stats!.cpuLoad, 10);
          now = now.add(const Duration(seconds: 1));
          net.last.say(statsMsg(cpu: 20));
          fa.flushMicrotasks();
          expect(
            p.stats!.cpuLoad,
            10,
            reason: 'при 2 с секундное обновление пропускается',
          );
          now = now.add(const Duration(seconds: 1));
          net.last.say(statsMsg(cpu: 30));
          fa.flushMicrotasks();
          expect(p.stats!.cpuLoad, 30);

          p.lock();
          fa.flushMicrotasks();
          net.last.say({
            't': 'result',
            'n': net.last.lastCmd('lock')!['n'],
            'ok': false,
          });
          fa.flushMicrotasks();
          expect(errors, ['Не удалось: заблокировать ПК']);
          p.dispose();
          c.dispose();
        });
      },
    );
  });

  group('сопряжение', () {
    test(
      'cb = HMAC-SHA256(ключ = PIN, отпечаток сертификата): контрольный вектор',
      () {
        // pin 123456, отпечаток = 32 байта 0xab (hex lower, без двоеточий). Совпадает с python hmac.new(pin, fp, sha256).
        expect(
          pairBinding('123456', 'ab' * 32),
          '00916d626b1e3e4d27a2c058586b72f6a9c84a3e9f05849a96af9283db5b2d53',
        );
      },
    );

    test('pair содержит cb от отпечатка, который увидел телефон', () {
      fakeAsync((fa) {
        final net = FakeNet()..cert = 'fp-1';
        pairWithPc(
          host: 'h',
          port: 1,
          pin: '654321',
          deviceName: 'S8',
          factory: net.connect,
        ).then((_) {}, onError: (Object _) {});
        fa.flushMicrotasks();
        expect(net.last.sent.single['cb'], pairBinding('654321', 'fp-1'));
      });
    });

    test('успех: запоминает отпечаток и токен', () {
      fakeAsync((fa) {
        final net = FakeNet()..cert = 'fp-1';
        PairedPcResult? out;
        pairWithPc(
          host: '10.0.0.5',
          port: 47800,
          pin: '654321',
          deviceName: 'S8',
          factory: net.connect,
          agentId: 'ag',
          name: 'PC',
        ).then((v) => out = PairedPcResult(v.token, v.certSha256, v.ip));
        fa.flushMicrotasks();
        expect(
          net.calls.single.pinned,
          isNull,
          reason: 'при сопряжении отпечаток ещё неизвестен',
        );
        expect(net.last.sent.single, {
          't': 'pair',
          'pin': '654321',
          'device': 'S8',
          'cb': pairBinding('654321', 'fp-1'),
        });
        net.last.say({'t': 'paired', 'token': 'TT'});
        fa.flushMicrotasks();
        expect(out!.token, 'TT');
        expect(out!.fp, 'fp-1');
        expect(out!.ip, '10.0.0.5');
      });
    });

    test('неверный PIN, закрытие канала и нет сети', () {
      fakeAsync((fa) {
        final net = FakeNet();
        PairFailure? f;
        void run() =>
            pairWithPc(
              host: 'h',
              port: 1,
              pin: '1',
              deviceName: 'd',
              factory: net.connect,
            ).then(
              (_) {},
              onError: (Object e) {
                f = (e as PairException).failure;
              },
            );
        run();
        fa.flushMicrotasks();
        net.last.say({'t': 'error', 'error': 'bad_pin'});
        fa.flushMicrotasks();
        expect(f, PairFailure.badPin);

        f = null;
        run();
        fa.flushMicrotasks();
        net.last.drop();
        fa.flushMicrotasks();
        expect(
          f,
          PairFailure.noReply,
          reason: 'закрытие без ответа — не «неверный PIN»',
        );

        f = null;
        net.failNext = 1;
        run();
        fa.flushMicrotasks();
        expect(f, PairFailure.network);
      });
    });

    test('ConnectController: 5 неверных PIN → пауза 30 с', () {
      fakeAsync((fa) {
        final net = FakeNet();
        final disc = FakeDiscovery();
        final cc = ConnectController(
          discovery: disc,
          factory: net.connect,
          deviceName: 'd',
          onPaired: (_) async {},
        )..startSearch();
        disc.controller.add(testDiscovered);
        fa.flushMicrotasks();
        for (var i = 0; i < 5; i++) {
          '123456'.split('').forEach(cc.addDigit);
          cc.submit();
          fa.flushMicrotasks();
          net.last.say({'t': 'error', 'error': 'bad_pin'});
          fa.flushMicrotasks();
        }
        expect(cc.locked, isTrue);
        expect(cc.lockLeft, 30);
        '123456'.split('').forEach(cc.addDigit);
        expect(cc.pin, isEmpty, reason: 'во время паузы цифры не принимаются');
        fa.elapse(const Duration(seconds: 30));
        expect(cc.locked, isFalse);
        cc.dispose();
      });
    });
  });
}

class PairedPcResult {
  PairedPcResult(this.token, this.fp, this.ip);
  final String token;
  final String fp;
  final String ip;
}
