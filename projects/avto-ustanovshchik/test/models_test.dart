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
    ]) {
      expect(() => decodePrograms(bad), throwsFormatException, reason: bad);
    }
  });

  test('плохие записи отбрасываются, хорошие остаются', () {
    const good = '{"name":"Ok","group":"g","source":"winget","wingetId":"A.B"}';
    for (final bad in [
      '1',
      '{"name":"A","group":"g","source":"winget"}',
      '{"name":"A","group":"g","source":"winget","wingetId":"A B"}',
      '{"name":"A","group":"g","source":"winget","wingetId":"-A"}',
      '{"name":"A","group":"g","source":"url","url":"http://x/a.exe"}',
      '{"name":"A","group":"g","source":"url","url":"https://u:p@x/a.exe"}',
      '{"name":"A","group":"g","source":"url","url":"https:///a.exe"}',
      '{"name":"A","group":"g","source":"url","url":"https://x/a.exe","silentArgs":"/S & calc"}',
      '{"name":"A","group":"g","source":"url","url":"https://x/a.exe","silentArgs":"/S \\"x\\""}',
      '{"name":"A","group":"g","source":"url","url":"https://x/a.exe","silentArgs":"calc"}',
      '{"name":"A","group":"g","source":"zzz"}',
      '{"name":5,"group":"g","source":"winget","wingetId":"x"}',
    ]) {
      expect(decodePrograms('[$bad,$good]').map((p) => p.name), ['Ok'], reason: bad);
    }
    final p = decodePrograms(
        '[{"name":"A","group":"g","source":"url","url":"https://x/a.exe","silentArgs":"/VERYSILENT /DIR=x -q"}]');
    expect(p.single.silentArgs, '/VERYSILENT /DIR=x -q');
  });

  test('каталог из брифа', () {
    expect(catalog.length, 26);
    expect(catalogGroups.length, 6);
    expect(catalog.map((p) => p.key).toSet().length, catalog.length);
  });
}
