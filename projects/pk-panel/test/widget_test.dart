import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pk_panel/main.dart';
import 'package:pk_panel/models/pc.dart';
import 'package:pk_panel/screens/buttons_page.dart';
import 'package:pk_panel/screens/connect_screen.dart';
import 'package:pk_panel/screens/menu_screen.dart';
import 'package:pk_panel/screens/panel_page.dart';
import 'package:pk_panel/screens/shell.dart';
import 'package:pk_panel/services/connection.dart';
import 'package:pk_panel/services/pc_store.dart';
import 'package:pk_panel/state/panel_controller.dart';

import 'support/fakes.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(740, 360);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Поднимает App с уже сопряжённым ПК и «живым» фейковым агентом.
Future<(FakeNet, FakeTransport)> _openConnected(WidgetTester tester, {int tiles = 7, bool missingLast = false, Map<String, Object> prefs = const {}}) async {
  _phone(tester);
  final net = FakeNet();
  final services = await makeServices(net: net, prefs: prefs);
  await tester.pumpWidget(App(services: services));
  await tester.pump();
  await tester.pump();
  final t = net.last;
  t.say(helloMsg());
  t.say(catalogMsg(tiles: tiles, missingLast: missingLast));
  t.say(statsMsg());
  await tester.pump();
  await tester.pump();
  return (net, t);
}

void main() {
  testWidgets('панель: показатели, 7 плиток и плюс, ряд управления, без overflow на 740×360', (tester) async {
    final (_, t) = await _openConnected(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('34%'), findsOneWidget);
    expect(find.text('88%'), findsOneWidget);
    expect(find.text('79°C'), findsOneWidget);
    expect(find.text('20,4 из 32 ГБ'), findsOneWidget);
    expect(find.text('Dota 2'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.text('Блок'), findsOneWidget);
    expect(find.text('Выкл'), findsOneWidget);
    expect(find.text('Колонки ⇄'), findsOneWidget);
    expect(find.text('23:41'), findsOneWidget);
    expect(find.text('воскресенье, 6 декабря'), findsOneWidget);
    expect(find.text('Телефон 87%'), findsOneWidget);
    expect(find.byIcon(Icons.bolt), findsOneWidget);
    expect(find.text('DAMIR-PC · на связи'), findsOneWidget);
    // протокол: после hello ушёл auth с HMAC
    expect(t.sent.first['t'], 'auth');
    expect(find.byType(PanelPage), findsOneWidget);
  });

  testWidgets('нажатие на плитку шлёт tile_open и показывает «запуск…» 2 с', (tester) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.text('Cyberpunk'));
    await tester.pump();
    expect(t.lastCmd('tile_open')!['args'], {'id': 't1'});
    expect(find.text('Steam · запуск…'), findsOneWidget);
    t.say({'t': 'result', 'n': t.lastCmd()!['n'], 'ok': true});
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Steam · запуск…'), findsNothing);
  });

  testWidgets('ошибка действия: снэкбар «Не удалось: …»', (tester) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.text('Блок'));
    await tester.pump();
    t.say({'t': 'result', 'n': t.lastCmd('lock')!['n'], 'ok': false, 'error': 'x'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Не удалось: заблокировать ПК'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Не удалось: заблокировать ПК'), findsNothing);
  });

  testWidgets('выключение: диалог, «Отмена» ничего не шлёт, «Выключить» шлёт shutdown_confirm с mac', (tester) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.text('Выкл'));
    await tester.pump();
    final n = t.lastCmd('shutdown')!['n'];
    t.say({'t': 'confirm', 'n': n, 'nonce': 'abc', 'ttl': 15});
    await tester.pumpAndSettle();
    expect(find.text('Выключить DAMIR-PC?'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(t.lastCmd('shutdown_confirm'), isNull);

    await tester.tap(find.text('Выкл'));
    await tester.pump();
    t.say({'t': 'confirm', 'n': t.lastCmd('shutdown')!['n'], 'nonce': 'xyz', 'ttl': 15});
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Выключить'));
    await tester.pumpAndSettle();
    final c = t.lastCmd('shutdown_confirm')!;
    expect(c['nonce'], 'xyz');
    expect((c['mac'] as String).length, 64);
  });

  testWidgets('нажатие вне окна подтверждения = отмена', (tester) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.text('Сон'));
    await tester.pump();
    t.say({'t': 'confirm', 'n': t.lastCmd('sleep')!['n'], 'nonce': 'q', 'ttl': 15});
    await tester.pumpAndSettle();
    expect(find.text('Отправить DAMIR-PC в сон?'), findsOneWidget);
    await tester.tapAt(const Offset(5, 200));
    await tester.pumpAndSettle();
    expect(find.text('Отправить DAMIR-PC в сон?'), findsNothing);
    expect(t.lastCmd('sleep_confirm'), isNull);
  });

  testWidgets('нет связи: плашка, управление отключено, «Повторить» переподключает', (tester) async {
    final (net, t) = await _openConnected(tester);
    t.drop();
    await tester.pump();
    await tester.pump();
    expect(find.text('Нет связи с DAMIR-PC'), findsOneWidget);
    expect(find.text('DAMIR-PC · нет связи'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.text('Сменить ПК'), findsOneWidget);
    await tester.tap(find.text('Повторить'));
    await tester.pump();
    await tester.pump();
    expect(net.transports.length, 2);
    net.last.say(helloMsg());
    net.last.say(catalogMsg());
    await tester.pump();
    await tester.pump();
    expect(find.text('Нет связи с DAMIR-PC'), findsNothing);
  });

  testWidgets('загрузка: показатели «—», линия прогресса; датчик null → «—»', (tester) async {
    _phone(tester);
    final net = FakeNet();
    await tester.pumpWidget(App(services: await makeServices(net: net)));
    await tester.pump();
    await tester.pump();
    expect(find.text('—'), findsWidgets);
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    net.last.say(helloMsg());
    net.last.say(statsMsg(gpuTemp: null));
    await tester.pump();
    await tester.pump();
    expect(find.text('34%'), findsOneWidget);
    expect(find.text('79°C'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('пустой каталог: одна плитка «+ Добавьте плитки в агенте на ПК»', (tester) async {
    await _openConnected(tester, tiles: 0);
    expect(find.text('+ Добавьте плитки в агенте на ПК'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('плитка «нет на ПК» неактивна', (tester) async {
    final (_, t) = await _openConnected(tester, missingLast: true);
    expect(find.text('нет на ПК'), findsOneWidget);
    await tester.tap(find.text('Проекты'));
    await tester.pump();
    expect(t.lastCmd('tile_open'), isNull);
  });

  testWidgets('кнопки: свайп, сетка 5×3, 20 плиток листаются, без overflow', (tester) async {
    await _openConnected(tester, tiles: 20);
    await tester.fling(find.byType(PanelPage), const Offset(-500, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byType(ButtonsPage), findsOneWidget);
    expect(find.text('Dota 2'), findsWidgets);
    final grid = find.byType(GridView);
    expect(grid, findsOneWidget);
    await tester.drag(grid, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('меню: 3 карточки без «Студии», переход на «Кнопки», страница запоминается', (tester) async {
    await _openConnected(tester);
    await tester.tap(find.text('☰ Меню'));
    await tester.pumpAndSettle();
    expect(find.byType(MenuScreen), findsOneWidget);
    expect(find.text('Панель'), findsOneWidget);
    expect(find.text('Кнопки'), findsOneWidget);
    expect(find.text('Настройки'), findsOneWidget);
    expect(find.text('Студия'), findsNothing);
    await tester.tap(find.text('Кнопки'));
    await tester.pumpAndSettle();
    expect(find.byType(ButtonsPage), findsOneWidget);
    expect(find.byType(MenuScreen), findsNothing);
  });

  testWidgets('приложение стартует с последней открытой страницы', (tester) async {
    await _openConnected(tester, prefs: {'page': 1});
    expect(find.byType(ButtonsPage), findsOneWidget);
  });

  testWidgets('настройки: версия, смена ПК, выход с подтверждением забывает ПК', (tester) async {
    _phone(tester);
    final store = MemoryPcStore(testPc);
    final net = FakeNet();
    await tester.pumpWidget(App(services: await makeServices(net: net, store: store)));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('☰ Меню'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    expect(find.text('192.168.1.10:47800'), findsOneWidget);
    expect(find.textContaining('версия 1.0.0'), findsOneWidget);
    await tester.tap(find.text('2 с'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.widgetWithText(OutlinedButton, 'Выйти'), 100);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Выйти'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Выйти'));
    await tester.pumpAndSettle();
    expect(store.pc, isNull);
    expect(find.byType(ConnectScreen), findsOneWidget);
  });

  testWidgets('первый запуск: экран подключения, найденный ПК, PIN, успех → панель', (tester) async {
    _phone(tester);
    final store = MemoryPcStore();
    final net = FakeNet();
    final disc = FakeDiscovery();
    await tester.pumpWidget(App(services: await makeServices(net: net, store: store, discovery: disc)));
    await tester.pump();
    await tester.pump();
    expect(find.text('Ищем ПК…'), findsOneWidget);
    disc.controller.add(const DiscoveredPc(agentId: 'a1', name: 'DAMIR-PC', ip: '192.168.1.10', port: 47800));
    await tester.pump();
    expect(find.text('192.168.1.10'), findsOneWidget);
    for (final d in '123456'.split('')) {
      await tester.tap(find.text(d));
      await tester.pump();
    }
    await tester.tap(find.text('Войти'));
    await tester.pump();
    await tester.pump();
    final t = net.last;
    expect(t.sent.single, {'t': 'pair', 'pin': '123456', 'device': 'Телефон'});
    t.say({'t': 'paired', 'token': 'new-token'});
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(store.pc!.token, 'new-token');
    expect(store.pc!.certSha256, 'abc123');
    expect(find.byType(Shell), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('неверный PIN: красная строка, после 5 попыток пауза с отсчётом', (tester) async {
    _phone(tester);
    final net = FakeNet();
    final disc = FakeDiscovery();
    await tester.pumpWidget(App(services: await makeServices(net: net, store: MemoryPcStore(), discovery: disc)));
    await tester.pump();
    disc.controller.add(const DiscoveredPc(agentId: 'a1', name: 'DAMIR-PC', ip: '192.168.1.10', port: 47800));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      for (final d in '000000'.split('')) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.text('Войти'));
      await tester.pump();
      await tester.pump();
      net.last.say({'t': 'error', 'code': 'bad_pin'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (i < 4) expect(find.text('Неверный PIN'), findsOneWidget);
    }
    expect(find.textContaining('Подождите 30 с'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.textContaining('Подождите 25 с'), findsOneWidget);
    await tester.pump(const Duration(seconds: 26));
    expect(find.textContaining('Подождите'), findsNothing);
  });

  testWidgets('ПК не найден за 10 с: «Ввести адрес вручную» и «Искать снова»', (tester) async {
    _phone(tester);
    final disc = FakeDiscovery();
    await tester.pumpWidget(App(services: await makeServices(store: MemoryPcStore(), discovery: disc)));
    await tester.pump();
    expect(find.text('Искать снова'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('ПК не найден'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '192.168.1.77');
    await tester.tap(find.text('Использовать адрес'));
    await tester.pump();
    expect(find.text('PIN для 192.168.1.77'), findsOneWidget);
    await tester.tap(find.text('Искать снова'));
    await tester.pump();
    expect(disc.searches, 2);
  });

  testWidgets('экран подключения не переполняется на 740×360', (tester) async {
    _phone(tester);
    final services = await makeServices(store: MemoryPcStore());
    await tester.pumpWidget(MaterialApp(home: ConnectScreen(services: services, onPaired: (_) async {})));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('панель и кнопки напрямую с контроллером (оверфлоу, длинные названия)', (tester) async {
    _phone(tester);
    final net = FakeNet();
    final conn = PcConnection(pc: testPc, factory: net.connect, deviceName: 'T')..start();
    final ctl = PanelController(connection: conn, pcName: 'ОЧЕНЬ-ДЛИННОЕ-ИМЯ-КОМПЬЮТЕРА');
    addTearDown(() {
      ctl.dispose();
      conn.dispose();
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(listenable: ctl, builder: (_, __) => PanelPage(controller: ctl, onPower: (_) {})))));
    await tester.pump();
    await tester.pump();
    net.last.say(helloMsg());
    net.last.say(catalogMsg(tiles: 8));
    net.last.say({...statsMsg(), 'cpu': {'load': 100, 'temp': 99}});
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(conn.status, LinkStatus.online);
  });
}
