import 'package:damir_trade/logic/instrument.dart';
import 'package:damir_trade/logic/lot_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

Instrument p(String s) => instrumentPresets.firstWhere((e) => e.symbol == s);

void main() {
  void check(
    LotResult r,
    double lot,
    double risk,
    double tp1, {
    double? stopPoints,
    double? lossPerLot,
    double? sl,
  }) {
    expect(r.error, isNull);
    expect(r.lot, closeTo(lot, 1e-12));
    expect(r.actualRiskUsd, closeTo(risk, 0.005));
    expect(r.tp1, closeTo(tp1, 1e-9));
    if (stopPoints != null) expect(r.stopPoints, closeTo(stopPoints, 1e-6));
    if (lossPerLot != null) expect(r.lossPerLotUsd, closeTo(lossPerLot, 1e-4));
    if (sl != null) expect(r.slPrice, closeTo(sl, 1e-9));
  }

  test('1 XAUUSD buy', () {
    final r = calculateLot(
      LotInput(
        instrument: p('XAUUSD'),
        isBuy: true,
        balance: 10000,
        riskValue: 1,
        entry: 2650,
        slPrice: 2645,
      ),
    );
    check(r, 0.20, 100, 2675, stopPoints: 500, lossPerLot: 500);
    expect(r.pointValueUsd, closeTo(1, 1e-9));
  });

  test('2 XAUUSD sell', () {
    final r = calculateLot(
      LotInput(
        instrument: p('XAUUSD'),
        isBuy: false,
        balance: 5000,
        riskValue: 1,
        entry: 2650,
        slPrice: 2653.7,
      ),
    );
    check(r, 0.13, 48.10, 2631.5, stopPoints: 370, lossPerLot: 370);
  });

  test('3 XAUUSD buy, стоп в пунктах, риск суммой', () {
    final r = calculateLot(
      LotInput(
        instrument: p('XAUUSD'),
        isBuy: true,
        balance: 10000,
        riskMode: RiskMode.amount,
        riskValue: 75,
        entry: 2650,
        stopMode: StopMode.points,
        stopPoints: 300,
      ),
    );
    check(r, 0.25, 75, 2665, stopPoints: 300, lossPerLot: 300, sl: 2647);
  });

  test('4 NAS100 buy', () {
    final r = calculateLot(
      LotInput(
        instrument: p('NAS100'),
        isBuy: true,
        balance: 10000,
        riskValue: 1,
        entry: 20000,
        slPrice: 19962.5,
      ),
    );
    check(r, 2.66, 99.75, 20187.5, stopPoints: 37.5, lossPerLot: 37.5);
  });

  test('5 GER40 sell, EURUSD 1.08', () {
    final r = calculateLot(
      LotInput(
        instrument: p('GER40'),
        isBuy: false,
        balance: 10000,
        riskValue: 1,
        entry: 19000,
        slPrice: 19040,
        rate: 1.08,
      ),
    );
    check(r, 2.31, 99.79, 18800, stopPoints: 40, lossPerLot: 43.2);
  });

  test('6 EURUSD buy', () {
    final r = calculateLot(
      LotInput(
        instrument: p('EURUSD'),
        isBuy: true,
        balance: 10000,
        riskValue: 1,
        entry: 1.085,
        slPrice: 1.083,
      ),
    );
    check(r, 0.50, 100, 1.095, stopPoints: 20, lossPerLot: 200);
  });

  test('7 GBPUSD sell, стоп в пунктах', () {
    final r = calculateLot(
      LotInput(
        instrument: p('GBPUSD'),
        isBuy: false,
        balance: 3000,
        riskValue: 2,
        entry: 1.27,
        stopMode: StopMode.points,
        stopPoints: 15,
      ),
    );
    check(r, 0.40, 60, 1.2625, stopPoints: 15, lossPerLot: 150, sl: 1.2715);
  });

  test('8 USDJPY sell, курс = вход', () {
    final r = calculateLot(
      LotInput(
        instrument: p('USDJPY'),
        isBuy: false,
        balance: 10000,
        riskValue: 1,
        entry: 151.2,
        slPrice: 151.7,
        rate: 151.2,
      ),
    );
    check(r, 0.30, 99.21, 148.7, stopPoints: 50, lossPerLot: 330.6878);
  });

  test('9 EURUSD лот меньше минимального', () {
    final r = calculateLot(
      LotInput(
        instrument: p('EURUSD'),
        isBuy: true,
        balance: 500,
        riskValue: 1,
        entry: 1.085,
        stopMode: StopMode.points,
        stopPoints: 60,
      ),
    );
    expect(r.error, isNull);
    expect(r.lot, 0);
    expect(r.warning, contains('риск = 6.00\$ (1.2%)'));
    expect(r.warning, contains('0.01'));
  });

  test('10 SL не с той стороны', () {
    final r = calculateLot(
      LotInput(
        instrument: p('XAUUSD'),
        isBuy: true,
        balance: 10000,
        riskValue: 1,
        entry: 2650,
        slPrice: 2655,
      ),
    );
    expect(r.hasError, isTrue);
    expect(r.error, 'SL должен быть ниже входа');
    expect(r.lot, 0);
    final s = calculateLot(
      LotInput(
        instrument: p('XAUUSD'),
        isBuy: false,
        balance: 10000,
        riskValue: 1,
        entry: 2650,
        slPrice: 2645,
      ),
    );
    expect(s.error, 'SL должен быть выше входа');
  });

  test('курс 0 или пустой для GER40 — ошибка', () {
    for (final rate in [null, 0.0]) {
      final r = calculateLot(
        LotInput(
          instrument: p('GER40'),
          isBuy: true,
          balance: 10000,
          riskValue: 1,
          entry: 19000,
          slPrice: 18960,
          rate: rate,
        ),
      );
      expect(r.hasError, isTrue);
    }
  });

  test('lotStep 0.1 округляет вниз', () {
    final ins = p('NAS100').copyWith(lotStep: 0.1, minLot: 0.1);
    final r = calculateLot(
      LotInput(
        instrument: ins,
        isBuy: true,
        balance: 10000,
        riskValue: 1,
        entry: 20000,
        slPrice: 19962.5,
      ),
    );
    expect(r.lot, 2.6);
  });

  test('защита от дробей: 0.5 не становится 0.49', () {
    final r = calculateLot(
      LotInput(
        instrument: p('EURUSD'),
        isBuy: true,
        balance: 10000,
        riskValue: 1,
        entry: 1.1,
        slPrice: 1.098,
      ),
    );
    expect(r.lot, 0.5);
  });

  LotResult risk(double balance, double value, RiskMode m) => calculateLot(
    LotInput(
      instrument: p('XAUUSD'),
      isBuy: true,
      balance: balance,
      riskMode: m,
      riskValue: value,
      entry: 2650,
      slPrice: 2645,
    ),
  );

  test('риск > 5% — предупреждение, 5% и меньше — нет', () {
    expect(
      risk(10000, 6, RiskMode.percent).riskWarning,
      'Риск больше 5% — точно?',
    );
    expect(risk(10000, 600, RiskMode.amount).riskWarning, isNotNull);
    expect(risk(10000, 5, RiskMode.percent).riskWarning, isNull);
    expect(risk(10000, 1, RiskMode.percent).riskWarning, isNull);
  });

  test('риск >= баланса — ошибка', () {
    final a = risk(1000, 1000, RiskMode.amount);
    expect(a.error, startsWith('Риск'));
    expect(risk(1000, 100, RiskMode.percent).hasError, isTrue);
    expect(risk(1000, 150, RiskMode.percent).hasError, isTrue);
    expect(risk(1000, 999, RiskMode.amount).hasError, isFalse);
  });

  group('суммы в \$', () {
    LotResult xau({double? tp2, double balance = 10000}) => calculateLot(
      LotInput(
        instrument: p('XAUUSD'),
        isBuy: true,
        balance: balance,
        riskValue: 1,
        entry: 2650,
        slPrice: 2645,
        tp2: tp2,
      ),
    );

    test('XAUUSD без TP2', () {
      final r = xau();
      expect(r.lossAtSl, closeTo(100, 1e-9));
      expect(r.profitAtTp1Full, closeTo(500, 1e-9));
      expect(r.profitAtTp2Full, isNull);
      expect(r.planHalfLot, closeTo(0.10, 1e-12));
      expect(r.planTp1Half, closeTo(250, 1e-9));
      expect(r.planTotalBe, closeTo(250, 1e-9));
      expect(r.planTotalTp2, isNull);
      expect(r.canSplit, isTrue);
    });

    test('XAUUSD с TP2 2690', () {
      final r = xau(tp2: 2690);
      expect(r.profitAtTp2Full, closeTo(800, 1e-9));
      expect(r.planTotalTp2, closeTo(650, 1e-9));
    });

    test('TP2 с неправильной стороны игнорируется', () {
      final r = xau(tp2: 2600);
      expect(r.profitAtTp2Full, isNull);
      expect(r.planTotalTp2, isNull);
    });

    test('лот 0.01: 50% закрыть нельзя', () {
      final r = xau(balance: 500, tp2: 2690);
      expect(r.lot, closeTo(0.01, 1e-12));
      expect(r.lossAtSl, closeTo(5, 1e-9));
      expect(r.profitAtTp1Full, closeTo(25, 1e-9));
      expect(r.profitAtTp2Full, closeTo(40, 1e-9));
      expect(r.canSplit, isFalse);
      expect(r.planTp1Half, isNull);
      expect(r.planTotalBe, isNull);
      expect(r.planTotalTp2, isNull);
    });

    test('GER40 с курсом 1.08', () {
      final r = calculateLot(
        LotInput(
          instrument: p('GER40'),
          isBuy: false,
          balance: 10000,
          riskValue: 1,
          entry: 19000,
          slPrice: 19040,
          rate: 1.08,
          tp2: 18900,
        ),
      );
      expect(r.lot, closeTo(2.31, 1e-12));
      expect(r.lossAtSl, closeTo(99.79, 1e-9));
      expect(r.profitAtTp1Full, closeTo(498.96, 1e-9));
      expect(r.profitAtTp2Full, closeTo(2.31 * 100 * 1.08, 1e-2));
      expect(r.planHalfLot, closeTo(1.15, 1e-12));
      expect(r.planTp1Half, closeTo(248.40, 1e-9));
      // 1.15 на TP1 + 1.16 на TP2 (100 пунктов цены).
      expect(r.planTotalTp2, closeTo(248.40 + 1.16 * 100 * 1.08, 1e-2));
    });

    test('USDJPY (курс = вход)', () {
      final r = calculateLot(
        LotInput(
          instrument: p('USDJPY'),
          isBuy: false,
          balance: 10000,
          riskValue: 1,
          entry: 151.2,
          slPrice: 151.7,
          rate: 151.2,
        ),
      );
      expect(r.lossAtSl, closeTo(99.21, 1e-9));
      expect(r.profitAtTp1Full, closeTo(496.03, 1e-9));
      expect(r.planHalfLot, closeTo(0.15, 1e-12));
      expect(r.planTp1Half, closeTo(248.02, 1e-9));
      expect(r.planTotalBe, closeTo(248.02, 1e-9));
    });

    test('лот меньше минимального — сумм нет', () {
      final r = xau(balance: 100);
      expect(r.lot, 0);
      expect(r.lossAtSl, isNull);
      expect(r.canSplit, isFalse);
    });
  });
}
