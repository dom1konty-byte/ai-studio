import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pk_panel/models/pc.dart';
import 'package:pk_panel/models/qr_pairing.dart';
import 'package:pk_panel/screens/connect_screen.dart';
import 'package:pk_panel/services/pairing.dart';
import 'package:pk_panel/services/pc_store.dart';
import 'package:pk_panel/services/qr_scanner.dart';
import 'package:pk_panel/services/transport.dart';
import 'package:pk_panel/state/connect_controller.dart';

import 'support/fakes.dart';

final _fp = 'ab' * 32;

String _uri({
  String scheme = 'pkpanel',
  String host = 'pair',
  String v = '1',
  String a = 'agent-1',
  String h = '192.168.1.10,10.0.0.5',
  String p = '47800',
  String? f,
  String n = '123456',
  String name = 'DAMIR-PC%20%D0%94',
}) => '$scheme://$host?v=$v&a=$a&h=$h&p=$p&f=${f ?? _fp}&n=$n&name=$name';

void main() {
  group('разбор QR', () {
    test('верная строка', () {
      final q = QrPairing.parse(_uri())!;
      expect(q.agentId, 'agent-1');
      expect(q.hosts, ['192.168.1.10', '10.0.0.5']);
      expect(q.port, 47800);
      expect(q.certSha256, _fp);
      expect(q.pin, '123456');
      expect(q.name, 'DAMIR-PC Д');
    });

    test('имя необязательно: подставляется первый адрес', () {
      final q = QrPairing.parse(
        'pkpanel://pair?v=1&a=x&h=1.2.3.4&p=1&f=$_fp&n=000000',
      )!;
      expect(q.name, '1.2.3.4');
    });

    test('неверные строки отклоняются', () {
      final bad = <String>[
        '',
        'hello',
        'https://pair?v=1',
        _uri(scheme: 'other'),
        _uri(host: 'pairx'),
        _uri(v: '2'),
        _uri(a: ''),
        _uri(h: ''),
        _uri(h: '1.2.3.4,1.2.3.5,1.2.3.6,1.2.3.7'),
        _uri(h: '999.1.1.1'),
        _uri(h: '1.2.3'),
        _uri(h: 'example.com'),
        _uri(h: '1.2.3.4,1.2.3.4'),
        _uri(p: '0'),
        _uri(p: '65536'),
        _uri(p: 'abc'),
        _uri(f: 'ab' * 31),
        _uri(f: 'AB' * 32),
        _uri(f: 'zz' * 32),
        _uri(n: '12345'),
        _uri(n: '1234567'),
        _uri(n: '12345a'),
        'pkpanel://pair?v=1&a=x&h=1.2.3.4&p=1&n=123456',
      ];
      for (final s in bad) {
        expect(QrPairing.parse(s), isNull, reason: s);
      }
    });
  });

  group('сопряжение по QR', () {
    QrPairing qr() => QrPairing.parse(_uri(f: 'cd' * 32))!;

    test('отпечаток не совпал: PIN не отправляется', () async {
      final net = FakeNet()..cert = 'other';
      // Фабрика, которая не проверяет отпечаток сама: защита должна сработать в pairWithPc.
      final transports = <FakeTransport>[];
      Future<PanelTransport> lax(
        String h,
        int p, {
        String? pinnedSha256,
      }) async {
        final t = FakeTransport(certSha256: 'other');
        transports.add(t);
        return t;
      }

      for (final factory in [net.connect, lax]) {
        await expectLater(
          pairWithPc(
            host: '1.2.3.4',
            port: 1,
            pin: '123456',
            deviceName: 'd',
            factory: factory,
            expectedSha256: _fp,
          ),
          throwsA(
            isA<PairException>().having(
              (e) => e.failure,
              'failure',
              PairFailure.certMismatch,
            ),
          ),
        );
      }
      expect(net.transports, isEmpty);
      expect(transports.single.sent, isEmpty);
      expect(transports.single.closed, isTrue);
      expect(net.calls.single.pinned, _fp);
    });

    test('контроллер: пробует адреса по очереди и сохраняет ПК', () async {
      final fp = 'cd' * 32;
      final net = FakeNet()..cert = fp;
      PairedPc? saved;
      final c = ConnectController(
        discovery: FakeDiscovery(),
        factory: net.connect,
        deviceName: 'S8',
        onPaired: (pc) async => saved = pc,
      );
      net.failNext = 1; // первый адрес недоступен
      final fut = c.pairFromQr(qr());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(net.calls.map((e) => e.host), ['192.168.1.10', '10.0.0.5']);
      expect(net.calls.every((e) => e.pinned == fp), isTrue);
      net.last.say({'t': 'paired', 'token': 'TT'});
      await fut;
      expect(saved!.ip, '10.0.0.5');
      expect(saved!.agentId, 'agent-1');
      expect(saved!.certSha256, fp);
      expect(saved!.token, 'TT');
      expect(net.last.sent.single['pin'], '123456');
      c.dispose();
    });

    test('контроллер: чужой сертификат — ничего не сохраняется', () async {
      final net = FakeNet()..cert = 'evil';
      PairedPc? saved;
      final c = ConnectController(
        discovery: FakeDiscovery(),
        factory: net.connect,
        deviceName: 'S8',
        onPaired: (pc) async => saved = pc,
      );
      await c.pairFromQr(qr());
      expect(saved, isNull);
      expect(net.transports, isEmpty);
      expect(c.error, contains('Сертификат'));
      expect(c.busy, isFalse);
      c.dispose();
    });
  });

  group('экран', () {
    Future<void> open(WidgetTester t, FakeQrScanner scanner) async {
      t.view.physicalSize = const Size(740, 360);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final services = await makeServices(
        store: MemoryPcStore(),
        scanner: scanner,
      );
      await t.pumpWidget(
        MaterialApp(
          home: ConnectScreen(services: services, onPaired: (_) async {}),
        ),
      );
      await t.pump();
    }

    testWidgets('740×360 без overflow, кнопка QR есть', (t) async {
      await open(t, FakeQrScanner());
      expect(find.text('Сканировать QR с ПК'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('чужой QR — понятная ошибка', (t) async {
      final s = FakeQrScanner(
        const QrScanResult(QrScanStatus.scanned, 'https://example.com'),
      );
      await open(t, s);
      await t.tap(find.text('Сканировать QR с ПК'));
      await t.pump();
      expect(s.calls, 1);
      expect(find.text('Это не QR ПК-панели'), findsOneWidget);
    });

    testWidgets('отказ камеры — текст про PIN', (t) async {
      await open(t, FakeQrScanner(const QrScanResult(QrScanStatus.denied)));
      await t.tap(find.text('Сканировать QR с ПК'));
      await t.pump();
      expect(find.textContaining('Нет доступа к камере'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
