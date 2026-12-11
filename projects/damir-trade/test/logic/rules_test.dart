import 'package:damir_trade/logic/instrument.dart';
import 'package:damir_trade/logic/trade.dart';
import 'package:damir_trade/state/calculator_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RR и результат', () {
    test('TP1/TP2 требуют RR > 0', () {
      expect(rrResultError(TradeResult.tp1, 5), isNull);
      expect(rrResultError(TradeResult.tp1, 0), isNotNull);
      expect(rrResultError(TradeResult.tp2, -1), isNotNull);
      expect(rrResultError(TradeResult.tp2, 8), isNull);
    });
    test('SL требует RR < 0, БУ = 0, частично любой', () {
      expect(rrResultError(TradeResult.sl, -1), isNull);
      expect(rrResultError(TradeResult.sl, 1), isNotNull);
      expect(rrResultError(TradeResult.sl, 0), isNotNull);
      expect(rrResultError(TradeResult.be, 0), isNull);
      expect(rrResultError(TradeResult.be, 0.5), isNotNull);
      expect(rrResultError(TradeResult.partial, -3), isNull);
      expect(rrResultError(TradeResult.partial, 2), isNull);
      expect(rrResultError(null, 2), isNull);
    });
    test('RR по умолчанию', () {
      expect(defaultRrFor(TradeResult.sl), -1);
      expect(defaultRrFor(TradeResult.tp1), 5);
      expect(defaultRrFor(TradeResult.be), 0);
      expect(defaultRrFor(TradeResult.tp2), isNull);
      expect(defaultRrFor(TradeResult.partial), isNull);
    });
  });

  test('minLot не меньше шага', () {
    expect(minLotError(0.01, 0.1), isNotNull);
    expect(minLotError(0.1, 0.1), isNull);
    expect(minLotError(1, 0.01), isNull);
  });

  group('parseNum', () {
    test('запятая и пробелы', () {
      expect(parseNum('1,5'), 1.5);
      expect(parseNum(' 1 234.5 '), 1234.5);
    });
    test('не-finite отбрасываются', () {
      expect(parseNum('Infinity'), isNull);
      expect(parseNum('NaN'), isNull);
      expect(parseNum('1e999'), isNull);
      expect(parseNum(''), isNull);
    });
  });

  test('подписи пункта', () {
    Instrument i(String s) =>
        instrumentPresets.firstWhere((e) => e.symbol == s);
    expect(pointLabel(i('EURUSD')), '1 п. = 1 пип (0.0001)');
    expect(pointLabel(i('USDJPY')), '1 п. = 1 пип (0.01)');
    expect(pointLabel(i('XAUUSD')), '1 п. = 0.01 (как MT5)');
  });
}
