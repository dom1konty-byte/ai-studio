import 'package:damir_trade/logic/sessions.dart';
import 'package:damir_trade/logic/stats.dart';
import 'package:damir_trade/logic/trade.dart';
import 'package:flutter_test/flutter_test.dart';

Trade t(TradeResult r, double rr,
        {bool plan = true,
        String sym = 'XAUUSD',
        Zone zone = Zone.ob,
        Session s = Session.london,
        DateTime? at}) =>
    Trade(
        openedAt: at ?? DateTime.utc(2026, 3, 10, 8),
        symbol: sym,
        direction: Direction.buy,
        zone: zone,
        rr: rr,
        result: r,
        planFollowed: plan,
        session: s);

void main() {
  final trades = [
    t(TradeResult.tp1, 5),
    t(TradeResult.tp2, 8),
    t(TradeResult.partial, 2, plan: false),
    t(TradeResult.partial, -0.5),
    t(TradeResult.partial, 0),
    t(TradeResult.sl, -1, plan: false),
    t(TradeResult.be, 0),
  ];

  test('сводка', () {
    final s = computeStats(trades);
    expect(s.total, 7);
    expect(s.wins, 3);
    expect(s.losses, 2);
    expect(s.breakevens, 2);
    expect(s.winrate, closeTo(0.6, 1e-9));
    expect(s.avgRr, closeTo(13.5 / 7, 1e-9));
    expect(s.planPct, closeTo(5 / 7, 1e-9));
  });

  test('пустой список', () {
    final s = computeStats([]);
    expect(s.total, 0);
    expect(s.winrate, isNull);
    expect(s.avgRr, isNull);
    expect(s.planPct, isNull);
  });

  test('только БУ: винрейт null', () {
    expect(computeStats([t(TradeResult.be, 0)]).winrate, isNull);
  });

  test('срезы по символу, зоне, сессии', () {
    final l = [
      t(TradeResult.tp1, 5, sym: 'EURUSD', zone: Zone.fvg, s: Session.asia),
      t(TradeResult.sl, -1, sym: 'EURUSD', zone: Zone.ob, s: Session.asia),
      t(TradeResult.tp1, 5),
    ];
    expect(statsBySymbol(l)['EURUSD']!.winrate, 0.5);
    expect(statsBySymbol(l)['XAUUSD']!.total, 1);
    expect(statsByZone(l).keys.toSet(), {'FVG', 'OB'});
    expect(statsBySession(l)['Азия']!.total, 2);
    expect(statsBySession(l)['Лондон']!.total, 1);
  });

  test('неделя ISO и месяц по UTC+5', () {
    // Вс 2026-03-08 20:00 UTC = пн 2026-03-09 01:00 UTC+5 -> неделя с 03-09.
    final sun = DateTime.utc(2026, 3, 8, 20);
    expect(weekKey(sun), '2026-03-09');
    expect(weekKey(DateTime.utc(2026, 3, 8, 18)), '2026-03-02');
    // 31 марта 20:00 UTC = 1 апреля UTC+5.
    expect(monthKey(DateTime.utc(2026, 3, 31, 20)), '2026-04');
    final w = statsByWeek([t(TradeResult.tp1, 5, at: sun), t(TradeResult.sl, -1)]);
    expect(w.length, 1);
    expect(w['2026-03-09']!.total, 2);
    expect(statsByMonth([t(TradeResult.tp1, 5, at: sun)]).keys, ['2026-03']);
  });

  test('накопленный RR по времени', () {
    final l = [
      t(TradeResult.tp1, 5, at: DateTime.utc(2026, 3, 12)),
      t(TradeResult.sl, -1, at: DateTime.utc(2026, 3, 10)),
      t(TradeResult.sl, -1, at: DateTime.utc(2026, 3, 11)),
    ];
    expect(cumulativeRr(l), [-1, -2, 3]);
  });

  test('Trade toMap/fromMap', () {
    final x = Trade(
        id: 3,
        openedAt: DateTime.utc(2026, 3, 10, 8, 30),
        symbol: 'GER40',
        direction: Direction.sell,
        zone: Zone.ifvg,
        choch: true,
        rr: 2.5,
        result: TradeResult.partial,
        planFollowed: false,
        violations: const ['no_choch', 'moved_sl'],
        session: Session.newYork,
        sessionManual: true,
        lot: 0.5,
        riskUsd: 50,
        screenshot: 'a.jpg',
        note: 'заметка');
    final y = Trade.fromMap(x.toMap());
    expect(y.toMap(), x.toMap());
    expect(y.violations, ['no_choch', 'moved_sl']);
    expect(y.session, Session.newYork);
    expect(y.openedAt, x.openedAt);
  });
}
