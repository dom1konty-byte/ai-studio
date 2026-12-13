import 'package:avto_ustanovshchik/core/catalog.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('JSON туда-обратно', () {
    const list = [
      Program(name: 'A', group: '🛠 Утилиты', source: Source.winget, wingetId: 'A.B'),
      Program(
          name: 'Б', group: 'g', source: Source.github, url: 'https://github.com/o/r', assetMask: '*.exe', silentArgs: '/q'),
    ];
    final back = decodePrograms(encodePrograms(list));
    expect(back.map((p) => p.key), list.map((p) => p.key));
    expect(back[1].assetMask, '*.exe');
    expect(back[1].silentArgs, '/q');
    expect(back.every((p) => p.custom), isTrue);
  });

  test('битый импорт — FormatException', () {
    for (final bad in [
      'не json',
      '{}',
      '{"programs": 5}',
      '[1]',
      '[{"name":"A","group":"g","source":"winget"}]',
      '[{"name":"A","group":"g","source":"url","url":"http://x/a.exe"}]',
      '[{"name":"A","group":"g","source":"zzz"}]',
      '[{"name":5,"group":"g","source":"winget","wingetId":"x"}]',
    ]) {
      expect(() => decodePrograms(bad), throwsFormatException, reason: bad);
    }
  });

  test('каталог из брифа', () {
    expect(catalog.length, 26);
    expect(catalogGroups.length, 6);
    expect(catalog.map((p) => p.key).toSet().length, catalog.length);
  });
}
