import 'package:flutter_test/flutter_test.dart';

import 'package:damir_trade/logic/order_text.dart';

void main() {
  test('buy без TP2', () {
    expect(
      orderText(
        symbol: 'XAUUSD',
        isBuy: true,
        lot: '0.20',
        entry: 2650,
        sl: 2645,
        tp1: 2675,
        digits: 2,
      ),
      'XAUUSD Buy 0.20 | Вход 2650.00 | SL 2645.00 | TP1 2675.00',
    );
  });

  test('sell с TP2', () {
    expect(
      orderText(
        symbol: 'XAUUSD',
        isBuy: false,
        lot: '0.20',
        entry: 2650,
        sl: 2655,
        tp1: 2625,
        tp2: 2600,
        digits: 2,
      ),
      'XAUUSD Sell 0.20 | Вход 2650.00 | SL 2655.00 | TP1 2625.00 | TP2 2600.00',
    );
  });

  test('JPY, 3 знака', () {
    expect(
      orderText(
        symbol: 'USDJPY',
        isBuy: true,
        lot: '0.10',
        entry: 150.5,
        sl: 150.3,
        tp1: 151.5,
        digits: 3,
      ),
      'USDJPY Buy 0.10 | Вход 150.500 | SL 150.300 | TP1 151.500',
    );
  });

  test('summary', () {
    expect(
      orderSummary(lot: '0.20', sl: 2645, tp1: 2675, digits: 2),
      'Скопировано: лот 0.20, SL 2645.00, TP1 2675.00',
    );
  });
}
