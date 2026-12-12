@Tags(['screenshots'])
library;

// Снимает 4 экрана настоящего приложения в docs/mockup/app/1..4.png
// (360x780 dp, dpr 2, шрифт Inter из assets, стиль v3).
// Запуск: flutter test tool/screenshots_test.dart
// Обычный `flutter test` этот файл не запускает (он вне test/).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:damir_trade/app.dart';
import 'package:damir_trade/logic/sessions.dart';
import 'package:damir_trade/logic/trade.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers.dart';

Trade _t(
  String symbol,
  Direction d,
  Zone z,
  DateTime local,
  Session s,
  double rr,
  TradeResult r, {
  List<String> violations = const [],
}) => Trade(
  // время в UTC+5 -> UTC
  openedAt: local.subtract(const Duration(hours: 5)),
  symbol: symbol,
  direction: d,
  zone: z,
  rr: rr,
  result: r,
  planFollowed: violations.isEmpty,
  violations: violations,
  session: s,
);

List<Trade> _mockTrades() {
  final list = <Trade>[
    _t(
      'XAUUSD',
      Direction.buy,
      Zone.ob,
      DateTime(2026, 12, 11, 18, 20),
      Session.newYork,
      5,
      TradeResult.tp1,
    ),
    _t(
      'NAS100',
      Direction.sell,
      Zone.fvg,
      DateTime(2026, 12, 11, 14, 5),
      Session.london,
      -1,
      TradeResult.sl,
      violations: const ['emotions', 'moved_stop'],
    ),
    _t(
      'EURUSD',
      Direction.buy,
      Zone.ifvg,
      DateTime(2026, 12, 10, 13, 40),
      Session.london,
      0,
      TradeResult.be,
    ),
    _t(
      'GER40',
      Direction.sell,
      Zone.bb,
      DateTime(2026, 12, 9, 15, 10),
      Session.london,
      2.4,
      TradeResult.tp2,
    ),
    _t(
      'XAUUSD',
      Direction.sell,
      Zone.ob,
      DateTime(2026, 12, 9, 9, 30),
      Session.asia,
      0.5,
      TradeResult.partial,
      violations: const ['emotions'],
    ),
    _t(
      'GBPUSD',
      Direction.buy,
      Zone.fvg,
      DateTime(2026, 12, 8, 19, 0),
      Session.newYork,
      1.5,
      TradeResult.tp1,
    ),
  ];
  // ещё 18 сделок на прошлых неделях для статистики и графиков
  const rrs = [1.5, -1.0, 1.5, -1.0, -1.0, 1.5, 0.0, 1.5, -1.0];
  for (var k = 0; k < 18; k++) {
    final rr = rrs[k % rrs.length];
    final day = DateTime(2026, 12, 7).subtract(Duration(days: 1 + k ~/ 2 * 2));
    list.add(
      _t(
        k.isEven ? 'XAUUSD' : 'EURUSD',
        k % 3 == 0 ? Direction.sell : Direction.buy,
        Zone.values[k % 4],
        DateTime(day.year, day.month, day.day, 13, 15),
        Session.london,
        rr,
        rr > 0 ? TradeResult.tp1 : (rr < 0 ? TradeResult.sl : TradeResult.be),
        violations: k % 5 == 4 ? const ['emotions'] : const [],
      ),
    );
  }
  return list;
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final f = File('docs/mockup/app/$name')..createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('скриншоты 4 экранов', (tester) async {
    // тени в тестах по умолчанию отключены — включаем, чтобы были как на телефоне
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    // 360 x 780 dp, dpr 2
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    // иконки Material: в тестах их шрифт по умолчанию не загружен
    final root = Platform.environment['FLUTTER_ROOT'] ?? '/root/flutter';
    final icons = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ).readAsBytesSync();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(Future.value(ByteData.sublistView(icons)))).load();

    final deps = (await tester.runAsync(makeDeps))!;
    await tester.runAsync(() async {
      for (final t in _mockTrades()) {
        await deps.journal.save(t);
      }
    });
    // чек-лист как в эталоне: 3/3, 1/3, 1/2
    final items = deps.checklist.items;
    for (final k in [0, 1, 2, 3, 6]) {
      deps.checklist.toggle(items[k], true);
    }

    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: DisciploApp(deps: deps),
      ),
    );
    await settleFonts(tester);
    await _shot(tester, key, '1.png');

    Future<void> tab(int k) async {
      await tester.tap(find.byKey(Key('tab_$k')));
      await settleFonts(tester);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }

    await tab(1);
    for (final e in {
      'f_balance': '10000',
      'f_entry': '2650',
      'f_stop': '2645',
    }.entries) {
      await tester.enterText(find.byKey(Key(e.key)), e.value);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await _shot(tester, key, '2.png');

    await tab(2);
    await _shot(tester, key, '3.png');

    await tab(3);
    await _shot(tester, key, '4.png');
    expect(tester.takeException(), isNull);
  });
}
