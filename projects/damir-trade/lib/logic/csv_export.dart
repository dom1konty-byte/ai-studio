import 'sessions.dart';
import 'trade.dart';

const String csvBom = '﻿';

String csvEscape(String v) {
  if (v.contains(',') ||
      v.contains('"') ||
      v.contains('\n') ||
      v.contains('\r')) {
    return '"${v.replaceAll('"', '""')}"';
  }
  return v;
}

final List<String> csvHeader = [
  'Дата (UTC+5)',
  'Инструмент',
  'Направление',
  'Зона',
  'CHoCH',
  'RR',
  'Результат',
  'По плану',
  'Нарушения',
  'Сессия',
  'Лот',
  r'Риск $',
  'Скрин',
  'Заметка',
];

String _two(int v) => v.toString().padLeft(2, '0');

String _date(DateTime t) {
  final l = toLocalUtc5(t);
  return '${l.year}-${_two(l.month)}-${_two(l.day)} ${_two(l.hour)}:${_two(l.minute)}';
}

String _num(double? v) => v == null ? '' : v.toString();

/// UTF-8 с BOM (для Excel), разделитель — запятая, строки через \r\n.
String buildTradesCsv(List<Trade> trades) {
  final rows = <String>[csvHeader.map(csvEscape).join(',')];
  for (final t in trades) {
    rows.add(
      [
        _date(t.openedAt),
        t.symbol,
        t.direction.label,
        t.zone.label,
        t.choch ? 'да' : 'нет',
        _num(t.rr),
        t.result.label,
        t.planFollowed ? 'да' : 'нет',
        t.violations.join('; '),
        t.session.label,
        _num(t.lot),
        _num(t.riskUsd),
        t.screenshot ?? '',
        t.note,
      ].map(csvEscape).join(','),
    );
  }
  return '$csvBom${rows.join('\r\n')}\r\n';
}
