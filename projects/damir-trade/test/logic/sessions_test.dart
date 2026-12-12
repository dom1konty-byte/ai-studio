import 'package:damir_trade/logic/sessions.dart';
import 'package:flutter_test/flutter_test.dart';

/// Время по UTC+5 -> момент UTC.
DateTime at(int h, int m) =>
    DateTime.utc(2026, 3, 10, h, m).subtract(localOffset);

void main() {
  final cases = <(int, int, Session)>[
    (1, 30, Session.newYork),
    (2, 0, Session.outside),
    (4, 59, Session.outside),
    (5, 0, Session.asia),
    (11, 59, Session.asia),
    (12, 0, Session.london),
    (16, 59, Session.london),
    (17, 0, Session.newYork),
    (23, 59, Session.newYork),
    (0, 0, Session.newYork),
  ];
  for (final c in cases) {
    test('${c.$1}:${c.$2} -> ${c.$3.label}', () {
      expect(detectSession(at(c.$1, c.$2)), c.$3);
    });
  }

  test('границы настраиваются', () {
    const b = SessionBounds(
      asiaStart: 6 * 60,
      asiaEnd: 10 * 60,
      londonStart: 10 * 60,
      londonEnd: 15 * 60,
      nyStart: 15 * 60,
      nyEnd: 23 * 60,
    );
    expect(detectSession(at(5, 30), b), Session.outside);
    expect(detectSession(at(10, 0), b), Session.london);
    expect(detectSession(at(23, 0), b), Session.outside);
  });

  test('не зависит от пояса входного DateTime', () {
    expect(
      detectSession(DateTime.utc(2026, 3, 10, 20, 30)),
      Session.newYork,
    ); // 01:30 UTC+5
    expect(
      detectSession(DateTime.utc(2026, 3, 10, 21, 0)),
      Session.outside,
    ); // 02:00
  });
}
