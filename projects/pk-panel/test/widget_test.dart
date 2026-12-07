import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pk_panel/main.dart';
import 'package:pk_panel/models/pc.dart';
import 'package:pk_panel/screens/buttons_page.dart';
import 'package:pk_panel/screens/connect_screen.dart';
import 'package:pk_panel/screens/settings_screen.dart';
import 'package:pk_panel/screens/studio_page.dart';
import 'package:pk_panel/screens/panel_page.dart';
import 'package:pk_panel/screens/shell.dart';
import 'package:pk_panel/services/connection.dart';
import 'package:pk_panel/services/pc_store.dart';
import 'package:pk_panel/services/protocol.dart';
import 'package:pk_panel/state/weather_controller.dart';
import 'package:pk_panel/state/panel_controller.dart';

import 'package:pk_panel/theme.dart';

import 'support/fakes.dart';
import 'support/fonts.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(740, 360);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Поднимает App с уже сопряжённым ПК и «живым» фейковым агентом.
Future<(FakeNet, FakeTransport)> _openConnected(
  WidgetTester tester, {
  int tiles = 7,
  bool missingLast = false,
  Map<String, Object> prefs = const {},
  Map<String, Object?>? stats,
}) async {
  _phone(tester);
  final net = FakeNet();
  final services = await makeServices(net: net, prefs: prefs);
  await tester.pumpWidget(App(services: services));
  await tester.pump();
  await tester.pump();
  final t = net.last;
  t.say(helloMsg());
  t.say({'t': 'authed'});
  t.say(catalogMsg(tiles: tiles, missingLast: missingLast));
  t.say(stats ?? statsMsg());
  t.say(mediaMsg());
  t.say(studioMsg());
  await tester.pump();
  await tester.pump();
  return (net, t);
}

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'главная: часы, погода, что играет, 5 показателей, управление, без overflow на 740×360',
    (tester) async {
      final (_, t) = await _openConnected(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(PanelPage), findsOneWidget);
      expect(find.text('23:41'), findsOneWidget);
      expect(find.text('воскресенье, 6 декабря'), findsOneWidget);
      // погода (фейковый Open-Meteo)
      expect(find.text('−4°'), findsOneWidget);
      expect(find.text('Пасмурно'), findsOneWidget);
      expect(find.text('завтра −7° / −2°'), findsOneWidget);
      // что играет
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('The Weeknd · Spotify'), findsOneWidget);
      expect(find.text('+20'), findsOneWidget);
      // показатели
      expect(find.text('34%'), findsOneWidget);
      expect(find.text('88%'), findsOneWidget);
      expect(find.text('79°C'), findsOneWidget);
      expect(find.text('20,4 из 32 ГБ'), findsOneWidget);
      expect(find.text('ДИСК C:'), findsOneWidget);
      expect(find.text('18,4'), findsOneWidget);
      expect(find.text('2,1 Мбит/с '), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      // управление и строка состояния
      expect(find.text('Блок'), findsOneWidget);
      expect(find.text('Выкл'), findsOneWidget);
      expect(find.text('Колонки'), findsOneWidget);
      expect(find.byIcon(Icons.swap_horiz), findsOneWidget);
      expect(find.text('Телефон 87%'), findsOneWidget);
      expect(find.byIcon(Icons.bolt), findsOneWidget);
      expect(find.text('DAMIR-PC · на связи'), findsOneWidget);
      expect(find.byTooltip('Настройки'), findsOneWidget);
      // протокол: после hello ушёл auth с HMAC
      expect(t.sent.first['t'], 'auth');
      // меню нет
      expect(find.text('☰ Меню'), findsNothing);
    },
  );

  testWidgets(
    '«Что играет»: кнопки шлют media_*, can* = false → не нажимается, «Тишина»',
    (tester) async {
      final (_, t) = await _openConnected(tester);
      await tester.tap(find.byTooltip('Следующий'));
      await tester.pump();
      expect(t.lastCmd('media_next'), isNotNull);
      expect(t.lastCmd('media_next')!.containsKey('args'), isFalse);
      await tester.tap(find.byTooltip('Пауза'));
      await tester.pump();
      expect(t.lastCmd('media_playpause'), isNotNull);
      await tester.tap(find.text('+20'));
      await tester.pump();
      expect(t.lastCmd('media_seek_fwd20'), isNotNull);
      expect(t.lastCmd('media_seek_fwd20')!.containsKey('args'), isFalse);

      t.sent.clear();
      t.say(mediaMsg(canSeek: false, canNext: false));
      await tester.pump();
      await tester.tap(find.text('+20'), warnIfMissed: false);
      await tester.tap(find.byTooltip('Следующий'), warnIfMissed: false);
      await tester.pump();
      expect(t.sent, isEmpty);

      t.say(mediaNone());
      await tester.pump();
      expect(find.text('Тишина'), findsOneWidget);
      expect(find.text('Blinding Lights'), findsNothing);
      await tester.tap(find.byTooltip('Играть'), warnIfMissed: false);
      await tester.pump();
      expect(t.sent, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '«Что играет»: обложка приходит один раз на дорожку и сохраняется до смены',
    (tester) async {
      final (_, t) = await _openConnected(tester);
      expect(find.byType(Image), findsNothing);
      t.say(mediaMsg(withCover: true));
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      t.say(mediaMsg()); // поле coverPng нет — обложка прежняя
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      t.say(mediaNone());
      await tester.pump();
      expect(find.byType(Image), findsNothing);
    },
  );

  testWidgets('погода: нет интернета — последнее значение из кеша', (
    tester,
  ) async {
    _phone(tester);
    final net = FakeNet();
    final services = await makeServices(
      net: net,
      weatherClient: fakeWeatherClient(),
    );
    await services.weather.fetch('Конаев'); // кеш от прошлого запуска
    final offline = (await makeServices(
      net: net,
      prefs: {'weather': services.weather.prefs.getString('weather')!},
      weatherClient: failingClient(),
    ));
    await tester.pumpWidget(App(services: offline));
    await tester.pump();
    await tester.pump();
    net.last.say(helloMsg());
    net.last.say(statsMsg());
    await tester.pump();
    await tester.pump();
    expect(find.text('−4°'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('кнопки: сетка 3×2, цветной блок, свайп с главной', (
    tester,
  ) async {
    await _openConnected(tester);
    await tester.fling(find.byType(PanelPage), const Offset(-500, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byType(ButtonsPage), findsOneWidget);
    // 6 из 7 видны сразу, 7-я — после прокрутки
    expect(find.text('Dota 2'), findsOneWidget);
    expect(find.text('Загрузки'), findsOneWidget);
    expect(find.text('Steam'), findsWidgets);
    expect(find.text('Проекты'), findsNothing);
    expect(find.text('DAMIR-PC · на связи'), findsOneWidget);
    expect(
      find.text('23:41'),
      findsOneWidget,
    ); // на «Кнопках» часы в строке состояния
    await tester.drag(find.byType(GridView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Проекты'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('нажатие на кнопку шлёт tile_open и показывает «запуск…» 2 с', (
    tester,
  ) async {
    final (_, t) = await _openConnected(tester, prefs: {'page': 1});
    await tester.tap(find.text('Cyberpunk'));
    await tester.pump();
    expect(t.lastCmd('tile_open')!['args'], {'id': 't1'});
    expect(find.text('Steam · запуск…'), findsOneWidget);
    t.say({'t': 'result', 'n': t.lastCmd()!['n'], 'ok': true});
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Steam · запуск…'), findsNothing);
  });

  testWidgets('кнопка «нет на ПК» приглушена и не нажимается', (tester) async {
    final (_, t) = await _openConnected(
      tester,
      tiles: 6,
      missingLast: true,
      prefs: {'page': 1},
    );
    expect(find.text('нет на ПК'), findsOneWidget);
    await tester.tap(find.text('Загрузки'));
    await tester.pump();
    expect(t.lastCmd('tile_open'), isNull);
  });

  testWidgets('пустой каталог: подсказка про агента', (tester) async {
    await _openConnected(tester, tiles: 0, prefs: {'page': 1});
    expect(find.textContaining('Кнопок пока нет'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('кнопки: 20 штук листаются вниз без overflow', (tester) async {
    await _openConnected(tester, tiles: 20, prefs: {'page': 1});
    await tester.drag(find.byType(GridView), const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'студия: сборки и сессии, значки «идёт / успех / ошибка», «идёт», «ждёт «да»»',
    (tester) async {
      await _openConnected(tester, prefs: {'page': 2});
      expect(find.byType(StudioPage), findsOneWidget);
      expect(find.text('GITHUB · СБОРКИ'), findsOneWidget);
      expect(find.text('ИИ-СЕССИИ И ПРОЕКТЫ'), findsOneWidget);
      expect(find.text('pk-panel'), findsOneWidget);
      expect(find.text('сборка APK · ветка pk-panel'), findsOneWidget);
      expect(find.text('2 мин'), findsOneWidget);
      expect(find.text('14 мин назад'), findsOneWidget);
      expect(find.text('1 ч назад'), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_top), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.text('ПК-панель'), findsOneWidget);
      expect(find.text('идёт'), findsOneWidget);
      expect(find.text('Claude Code на ПК · сделать панель'), findsOneWidget);
      expect(find.text('12 мин назад'), findsOneWidget);
      expect(find.text('ждёт «да»'), findsOneWidget);
      expect(find.text('Плеер'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('студия: gh.ok=false — плашка с текстом ошибки', (tester) async {
    final (_, t) = await _openConnected(tester, prefs: {'page': 2});
    t.say(studioMsg(ghOk: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('gh-error')), findsOneWidget);
    expect(find.textContaining('gh не вошёл в аккаунт'), findsOneWidget);
    expect(find.text('сборка APK · ветка pk-panel'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'плеер: «−20» шлёт media_seek_back20 без args; нет canSeek — не нажимается',
    (tester) async {
      final (_, t) = await _openConnected(tester);
      expect(find.text('−20'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('−20')).dx,
        lessThan(tester.getTopLeft(find.byTooltip('Предыдущий')).dx),
      );
      await tester.tap(find.text('−20'));
      await tester.pump();
      expect(t.lastCmd('media_seek_back20'), isNotNull);
      expect(t.lastCmd('media_seek_back20')!.containsKey('args'), isFalse);
      expect(
        tester.takeException(),
        isNull,
      ); // строка плеера без overflow на 740×360

      t.sent.clear();
      t.say(mediaMsg(canSeek: false));
      await tester.pump();
      await tester.tap(find.text('−20'), warnIfMissed: false);
      await tester.pump();
      expect(t.sent, isEmpty);
    },
  );

  testWidgets('плеер: выключатели скрывают −20/+20 и ⏮/⏭', (tester) async {
    await _openConnected(tester, prefs: {'showSeek': false});
    expect(find.text('−20'), findsNothing);
    expect(find.text('+20'), findsNothing);
    expect(find.byTooltip('Следующий'), findsOneWidget);
    expect(find.byTooltip('Пауза'), findsOneWidget);
  });

  testWidgets('плеер: showSkip=false скрывает предыдущее/следующее', (
    tester,
  ) async {
    await _openConnected(tester, prefs: {'showSkip': false});
    expect(find.byTooltip('Предыдущий'), findsNothing);
    expect(find.byTooltip('Следующий'), findsNothing);
    expect(find.text('+20'), findsOneWidget);
    expect(find.byTooltip('Пауза'), findsOneWidget);
  });

  testWidgets('настройки: выключатели плеера работают и сохраняются', (
    tester,
  ) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('sw-seek')),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    expect(
      tester.widget<Switch>(find.byKey(const Key('sw-seek'))).value,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('sw-seek')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sw-skip')));
    await tester.pump();
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('−20'), findsNothing);
    expect(find.text('+20'), findsNothing);
    expect(find.byTooltip('Следующий'), findsNothing);
    t.say(mediaMsg());
    await tester.pump();
    expect(find.byTooltip('Пауза'), findsOneWidget);
  });

  testWidgets(
    'студия: лимиты Claude — полоски, красный от 80%, статус expired',
    (tester) async {
      final (_, t) = await _openConnected(tester, prefs: {'page': 2});
      t.say(studioMsg(accounts: accountsFixture(), extraSessions: 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text('Лимиты Claude'), findsOneWidget);
      expect(find.text('main'), findsOneWidget);
      expect(find.text('work'), findsOneWidget);
      expect(find.text('Вход устарел — открой Claude Code'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
      expect(find.text('30%'), findsOneWidget);
      expect(find.text('5 ч'), findsOneWidget);
      expect(find.text('неделя'), findsOneWidget);
      final bars = tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .toList();
      expect(bars.first.color, C.error);
      expect(bars.last.color, isNot(C.error));
      // аккаунтов > 1 — сессии подписаны аккаунтом
      expect(find.textContaining('main · Claude Code на ПК'), findsWidgets);
    },
  );

  testWidgets(
    'студия: без поля accounts блока лимитов нет, сессии без аккаунта',
    (tester) async {
      await _openConnected(tester, prefs: {'page': 2});
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Лимиты Claude'), findsNothing);
    },
  );

  testWidgets('студия: один аккаунт — сессии без подписи аккаунта', (
    tester,
  ) async {
    final (_, t) = await _openConnected(tester, prefs: {'page': 2});
    t.say(studioMsg(accounts: [accountsFixture().first]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Лимиты Claude'), findsOneWidget);
    expect(find.textContaining('main · Claude Code'), findsNothing);
  });

  testWidgets('три страницы листаются свайпом, страница запоминается', (
    tester,
  ) async {
    await _openConnected(tester);
    expect(find.byType(PanelPage), findsOneWidget);
    await tester.fling(find.byType(PanelPage), const Offset(-500, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byType(ButtonsPage), findsOneWidget);
    await tester.fling(
      find.byType(ButtonsPage),
      const Offset(-500, 0),
      1000,
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.byType(StudioPage), findsOneWidget);
    await tester.fling(
      find.byType(StudioPage),
      const Offset(500, 0),
      1000,
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ButtonsPage), findsOneWidget);
  });

  testWidgets('приложение стартует с последней открытой страницы', (
    tester,
  ) async {
    await _openConnected(tester, prefs: {'page': 1});
    expect(find.byType(ButtonsPage), findsOneWidget);
  });

  testWidgets('ошибка действия: снэкбар «Не удалось: …» с причиной по коду', (
    tester,
  ) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.text('Блок'));
    await tester.pump();
    t.say({
      't': 'result',
      'n': t.lastCmd('lock')!['n'],
      'ok': false,
      'error': 'rate_limited',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Не удалось: заблокировать ПК — слишком часто'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Не удалось'), findsNothing);
  });

  testWidgets(
    'выключение: диалог, «Отмена» ничего не шлёт, «Выключить» шлёт shutdown_confirm с mac',
    (tester) async {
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
      t.say({
        't': 'confirm',
        'n': t.lastCmd('shutdown')!['n'],
        'nonce': 'xyz',
        'ttl': 15,
      });
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Выключить'));
      await tester.pumpAndSettle();
      final c = t.lastCmd('shutdown_confirm')!;
      expect(c['nonce'], 'xyz');
      expect((c['mac'] as String).length, 64);
    },
  );

  testWidgets('сон: sleep_confirm, nonce и mac на верхнем уровне', (
    tester,
  ) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.text('Сон'));
    await tester.pump();
    t.say({
      't': 'confirm',
      'n': t.lastCmd('sleep')!['n'],
      'nonce': '00112233445566778899aabbccddeeff',
      'ttl': 15,
    });
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Сон'));
    await tester.pumpAndSettle();
    final c = t.lastCmd('sleep_confirm')!;
    expect(c['nonce'], '00112233445566778899aabbccddeeff');
    expect(
      c['mac'],
      hmacHex('tok-secret', 'sleep:00112233445566778899aabbccddeeff'),
    );
    expect(c.containsKey('args'), isFalse);
  });

  testWidgets('нажатие вне окна подтверждения = отмена', (tester) async {
    final (_, t) = await _openConnected(tester);
    await tester.tap(find.text('Сон'));
    await tester.pump();
    t.say({
      't': 'confirm',
      'n': t.lastCmd('sleep')!['n'],
      'nonce': 'q',
      'ttl': 15,
    });
    await tester.pumpAndSettle();
    expect(find.text('Отправить DAMIR-PC в сон?'), findsOneWidget);
    await tester.tapAt(const Offset(5, 200));
    await tester.pumpAndSettle();
    expect(find.text('Отправить DAMIR-PC в сон?'), findsNothing);
    expect(t.lastCmd('sleep_confirm'), isNull);
  });

  testWidgets('нет связи: плашка, «Повторить» переподключает', (tester) async {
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
    net.last.say({'t': 'authed'});
    net.last.say(catalogMsg());
    await tester.pump();
    await tester.pump();
    expect(find.text('Нет связи с DAMIR-PC'), findsNothing);
  });

  testWidgets('загрузка: показатели «—», линия прогресса; датчик null → «—»', (
    tester,
  ) async {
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

  testWidgets('перегрев: GPU ≥ 80 °C красным', (tester) async {
    await _openConnected(tester, stats: statsMsg(gpuTemp: 82));
    final text = tester.widget<Text>(find.text('82°C'));
    expect(text.style!.color, const Color(0xFFFF7058));
  });

  testWidgets('шестерёнка открывает настройки; зона нажатия не меньше 48×48', (
    tester,
  ) async {
    await _openConnected(tester);
    final size = tester.getSize(
      find
          .ancestor(
            of: find.byIcon(Icons.settings_outlined),
            matching: find.byType(InkResponse),
          )
          .first,
    );
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Город для погоды'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'настройки: город меняется и сохраняется, погода запрашивается для нового города',
    (tester) async {
      _phone(tester);
      final requests = <Uri>[];
      final net = FakeNet();
      final services = await makeServices(
        net: net,
        weatherClient: fakeWeatherClient(onRequest: requests.add),
      );
      await tester.pumpWidget(App(services: services));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byTooltip('Настройки'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Конаев'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Алматы');
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(services.settings.city, 'Алматы');
      expect(find.widgetWithText(OutlinedButton, 'Алматы'), findsOneWidget);
      expect(
        requests.any((u) => u.queryParameters['name'] == 'Алматы'),
        isTrue,
      );
    },
  );

  testWidgets(
    'все страницы и настройки на 740×360 без overflow, даже при длинных названиях',
    (tester) async {
      _phone(tester);
      final net = FakeNet();
      final services = await makeServices(net: net);
      await tester.pumpWidget(App(services: services));
      await tester.pump();
      await tester.pump();
      final t = net.last;
      t.say(helloMsg('n'));
      t.say(catalogMsg(tiles: 9));
      t.say({
        ...statsMsg(),
        'cpu': {'load': 100, 'temp': 99},
      });
      t.say({
        ...mediaMsg(
          title: 'Очень-очень длинное название трека, которое не помещается в строку',
        ),
        'artist': 'Очень длинное имя исполнителя',
      });
      t.say(studioMsg());
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 2; i++) {
        await tester.fling(find.byType(PageView), const Offset(-500, 0), 1000);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byTooltip('Настройки'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'настройки: версия, смена ПК, выход с подтверждением забывает ПК',
    (tester) async {
      _phone(tester);
      final store = MemoryPcStore(testPc);
      final net = FakeNet();
      await tester.pumpWidget(
        App(
          services: await makeServices(net: net, store: store),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byTooltip('Настройки'));
      await tester.pumpAndSettle();
      expect(find.text('192.168.1.10:47800'), findsOneWidget);
      expect(find.textContaining('версия 1.0.0'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('2 с'), 100);
      await tester.tap(find.text('2 с'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.widgetWithText(OutlinedButton, 'Выйти'),
        100,
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Выйти'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Выйти'));
      await tester.pumpAndSettle();
      expect(store.pc, isNull);
      expect(find.byType(ConnectScreen), findsOneWidget);
    },
  );

  testWidgets(
    'первый запуск: экран подключения, найденный ПК, PIN, успех → панель',
    (tester) async {
      _phone(tester);
      final store = MemoryPcStore();
      final net = FakeNet();
      final disc = FakeDiscovery();
      await tester.pumpWidget(
        App(
          services: await makeServices(net: net, store: store, discovery: disc),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Ищем ПК…'), findsOneWidget);
      disc.controller.add(
        const DiscoveredPc(
          agentId: 'a1',
          name: 'DAMIR-PC',
          ip: '192.168.1.10',
          port: 47800,
        ),
      );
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
      expect(t.sent.single, {
        't': 'pair',
        'pin': '123456',
        'device': 'Телефон',
        'cb': pairBinding('123456', 'abc123'),
      });
      t.say({'t': 'paired', 'token': 'new-token'});
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(store.pc!.token, 'new-token');
      expect(store.pc!.certSha256, 'abc123');
      expect(find.byType(Shell), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'неверный PIN: красная строка, после 5 попыток пауза с отсчётом',
    (tester) async {
      _phone(tester);
      final net = FakeNet();
      final disc = FakeDiscovery();
      await tester.pumpWidget(
        App(
          services: await makeServices(
            net: net,
            store: MemoryPcStore(),
            discovery: disc,
          ),
        ),
      );
      await tester.pump();
      disc.controller.add(
        const DiscoveredPc(
          agentId: 'a1',
          name: 'DAMIR-PC',
          ip: '192.168.1.10',
          port: 47800,
        ),
      );
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        for (final d in '000000'.split('')) {
          await tester.tap(find.text(d));
          await tester.pump();
        }
        await tester.tap(find.text('Войти'));
        await tester.pump();
        await tester.pump();
        net.last.say({'t': 'error', 'error': 'bad_pin'});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        if (i < 4) expect(find.text('Неверный PIN'), findsOneWidget);
      }
      expect(find.textContaining('Подождите 30 с'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('Подождите 25 с'), findsOneWidget);
      await tester.pump(const Duration(seconds: 26));
      expect(find.textContaining('Подождите'), findsNothing);
    },
  );

  testWidgets('ПК не найден за 10 с: «Ввести адрес вручную» и «Искать снова»', (
    tester,
  ) async {
    _phone(tester);
    final disc = FakeDiscovery();
    await tester.pumpWidget(
      App(
        services: await makeServices(store: MemoryPcStore(), discovery: disc),
      ),
    );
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

  testWidgets(
    'сертификат ПК изменился: «Подключите телефон заново», без «Повторить»',
    (tester) async {
      _phone(tester);
      final net = FakeNet()..cert = 'новый-сертификат';
      await tester.pumpWidget(App(services: await makeServices(net: net)));
      await tester.pump();
      await tester.pump();
      expect(find.text('Сертификат ПК изменился'), findsOneWidget);
      expect(find.textContaining('Подключите телефон заново'), findsOneWidget);
      expect(find.text('Повторить'), findsNothing);
      expect(find.text('Сменить ПК'), findsOneWidget);
      expect(net.calls.length, 1, reason: 'вечного цикла попыток нет');
    },
  );

  testWidgets(
    'громкость: ползунок сразу показывает отправленное, mute — иконка вместо «×»',
    (tester) async {
      _phone(tester);
      final net = FakeNet();
      await tester.pumpWidget(App(services: await makeServices(net: net)));
      await tester.pump();
      await tester.pump();
      net.last.say(helloMsg());
      net.last.say(catalogMsg());
      await tester.pump();
      await tester.pump();
      expect(find.text('62'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.volume_up_outlined));
      await tester.pump();
      expect(net.last.lastCmd('volume_mute')!['args'], {'muted': true});
      expect(
        find.byIcon(Icons.volume_off_outlined),
        findsNWidgets(2),
        reason: 'кнопка и значок вместо числа',
      );
      expect(find.text('×'), findsNothing);
      net.last.say({
        't': 'audio',
        'volume': 62,
        'muted': true,
        'current': 'd1',
        'devices': [],
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(find.byIcon(Icons.volume_off_outlined), findsNWidgets(2));
    },
  );

  testWidgets('экран подключения не переполняется на 740×360', (tester) async {
    _phone(tester);
    final services = await makeServices(store: MemoryPcStore());
    await tester.pumpWidget(
      MaterialApp(
        home: ConnectScreen(services: services, onPaired: (_) async {}),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'панель и кнопки напрямую с контроллером (оверфлоу, длинные названия)',
    (tester) async {
      _phone(tester);
      final net = FakeNet();
      final conn = PcConnection(
        pc: testPc,
        factory: net.connect,
        deviceName: 'T',
      )..start();
      final ctl = PanelController(connection: conn);
      addTearDown(() {
        ctl.dispose();
        conn.dispose();
      });
      final weather = WeatherController(
        service: (await makeServices(net: net)).weather,
        city: () => 'Конаев',
      );
      addTearDown(weather.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: ctl,
              builder: (_, __) => PanelPage(
                controller: ctl,
                weather: weather,
                city: () => 'Конаев',
                now: () => DateTime(2026, 12, 6, 23, 41),
                onPower: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      net.last.say(helloMsg());
      net.last.say(catalogMsg(tiles: 8));
      net.last.say({
        ...statsMsg(),
        'cpu': {'load': 100, 'temp': 99},
      });
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(conn.status, LinkStatus.online);
    },
  );
}
