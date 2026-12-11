enum Session {
  asia('Азия'),
  london('Лондон'),
  newYork('Нью-Йорк'),
  outside('Вне сессии');

  const Session(this.label);
  final String label;

  static Session parse(String? s) => Session.values.firstWhere(
    (e) => e.name == s,
    orElse: () => Session.outside,
  );
}

/// Часовой пояс студии: UTC+5 (Алматы), без перехода на летнее время.
const Duration localOffset = Duration(hours: 5);

DateTime toLocalUtc5(DateTime t) => t.toUtc().add(localOffset);

/// Границы сессий — минуты от полуночи UTC+5.
class SessionBounds {
  const SessionBounds({
    this.asiaStart = 5 * 60,
    this.asiaEnd = 12 * 60,
    this.londonStart = 12 * 60,
    this.londonEnd = 17 * 60,
    this.nyStart = 17 * 60,
    this.nyEnd = 2 * 60,
  });

  final int asiaStart, asiaEnd, londonStart, londonEnd, nyStart, nyEnd;
}

bool _inRange(int m, int start, int end) {
  if (start == end) return false;
  return start < end ? (m >= start && m < end) : (m >= start || m < end);
}

/// Сессия по времени входа (любой DateTime; приводится к UTC+5).
Session detectSession(DateTime t, [SessionBounds b = const SessionBounds()]) {
  final l = toLocalUtc5(t);
  final m = l.hour * 60 + l.minute;
  if (_inRange(m, b.asiaStart, b.asiaEnd)) return Session.asia;
  if (_inRange(m, b.londonStart, b.londonEnd)) return Session.london;
  if (_inRange(m, b.nyStart, b.nyEnd)) return Session.newYork;
  return Session.outside;
}
