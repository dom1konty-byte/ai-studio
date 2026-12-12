import 'package:damir_trade/logic/checklist.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const items = [
    ChecklistItem(text: 'A', group: 'g1'),
    ChecklistItem(text: 'B', group: 'g1'),
    ChecklistItem(text: 'C', group: 'g2'),
  ];

  test('все отмечены', () {
    final s = evaluateChecklist(items, {0, 1, 2});
    expect(s.canEnter, isTrue);
    expect(s.missing, isEmpty);
  });

  test('не все: список невыполненных по порядку', () {
    final s = evaluateChecklist(items, {1});
    expect(s.canEnter, isFalse);
    expect(s.missing.map((e) => e.text), ['A', 'C']);
  });

  test('выключенные пункты не считаются', () {
    final list = [items[0], items[1].copyWith(enabled: false), items[2]];
    final s = evaluateChecklist(list, {0, 2});
    expect(s.canEnter, isTrue);
    expect(evaluateChecklist(list, {0}).missing.map((e) => e.text), ['C']);
  });

  test('пустой список и все выключены: входить нельзя', () {
    expect(evaluateChecklist([], {}).canEnter, isFalse);
    expect(evaluateChecklist([], {}).isEmpty, isTrue);
    final off = [items[0].copyWith(enabled: false)];
    final s = evaluateChecklist(off, {});
    expect(s.canEnter, isFalse);
    expect(s.isEmpty, isTrue);
  });

  test('группы без выключенных', () {
    final g = groupChecklist([
      items[0],
      items[1].copyWith(enabled: false),
      items[2],
    ]);
    expect(g.keys, ['g1', 'g2']);
    expect(g['g1']!.length, 1);
  });

  test('map туда-обратно', () {
    final m = items[0].toMap();
    expect(ChecklistItem.fromMap(m).group, 'g1');
  });
}
