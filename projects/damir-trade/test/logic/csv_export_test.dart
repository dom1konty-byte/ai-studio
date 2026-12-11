import 'package:damir_trade/logic/csv_export.dart';
import 'package:damir_trade/logic/sessions.dart';
import 'package:damir_trade/logic/trade.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  csvInjectionTests();
  test('escape', () {
    expect(csvEscape('abc'), 'abc');
    expect(csvEscape('a,b'), '"a,b"');
    expect(csvEscape('say "hi"'), '"say ""hi"""');
    expect(csvEscape('a\nb'), '"a\nb"');
  });

  test('CSV: BOM, шапка, кириллица, кавычки, запятые', () {
    final csv = buildTradesCsv([
      Trade(
        openedAt: DateTime.utc(2026, 3, 10, 20, 30),
        symbol: 'XAUUSD',
        direction: Direction.buy,
        zone: Zone.ob,
        choch: true,
        rr: 5,
        result: TradeResult.tp1,
        violations: const ['a', 'b'],
        session: Session.newYork,
        lot: 0.2,
        riskUsd: 100,
        note: 'Вход, "рано"\nвторая строка',
      ),
    ]);
    expect(csv.startsWith('﻿'), isTrue);
    final lines = csv.substring(1).split('\r\n');
    expect(lines[0].split(',').length, csvHeader.length);
    expect(lines[0], startsWith('Дата (UTC+5),Инструмент'));
    expect(
      lines[1],
      startsWith(
        '2026-03-11 01:30,XAUUSD,Buy,OB,да,5.0,TP1,да,a; b,Нью-Йорк,0.2,100.0,,',
      ),
    );
    expect(csv, contains('"Вход, ""рано""\nвторая строка"'));
  });

  test('пустой список — только шапка', () {
    expect(buildTradesCsv([]).split('\r\n').length, 2);
  });
}

void csvInjectionTests() {
  group('CSV-инъекции', () {
    test('csvSafeText ставит апостроф', () {
      for (final s in ['=1+1', '+1', '-1', '@SUM(A1)', '\tx', '\rx']) {
        expect(csvSafeText(s), "'$s");
      }
      expect(csvSafeText('обычный'), 'обычный');
      expect(csvSafeText(''), '');
    });

    test('в CSV текст защищён, числа нет', () {
      final csv = buildTradesCsv([
        Trade(
          openedAt: DateTime.utc(2026, 3, 10, 20, 30),
          symbol: 'XAUUSD',
          direction: Direction.buy,
          zone: Zone.ob,
          rr: -1,
          result: TradeResult.sl,
          lot: 0.2,
          riskUsd: 100,
          note: '=HYPERLINK("http://x")',
        ),
      ]);
      expect(csv, contains("\"'=HYPERLINK"));
      expect(csv, contains(',-1.0,'));
      expect(csv, isNot(contains("'-1.0")));
    });
  });
}
