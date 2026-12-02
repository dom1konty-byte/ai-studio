import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/models/templates.dart';
import 'package:profili_pk/platform/guid.dart';

void main() {
  test('JSON профиля со всеми действиями туда и обратно', () {
    const p = Profile(
      id: 'a1',
      name: 'Тест',
      icon: '🔥',
      color: 0xFF112233,
      hotkey: 'Ctrl+Alt+1',
      actions: [
        LaunchConfig(kind: LaunchKind.epic, target: 'abc', gameExe: r'C:\G\g.exe', gameFolder: r'C:\G'),
        DisplayConfig(device: r'\\.\DISPLAY1', width: 1920, height: 1080, hz: 144),
        PowerConfig(guid: highPerformanceGuid),
        CloseAppsConfig(apps: [AppEntry(exe: r'C:\a.exe', args: '-x', force: true)]),
        PriorityConfig(high: true),
        AudioConfig(deviceId: 'dev', volume: 55, mute: false),
        DndHintConfig(),
      ],
    );
    final back = Profile.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect(jsonEncode(back.toJson()), jsonEncode(p.toJson()));
    expect(back.actions.length, 7);
    expect(back.actions[0], isA<LaunchConfig>());
    expect((back.actions[3] as CloseAppsConfig).apps.single.force, isTrue);
  });

  test('неизвестное действие пропускается, приоритет по умолчанию выключен', () {
    final p = Profile.fromJson({
      'id': 'x',
      'name': 'n',
      'actions': [
        {'type': 'future'},
        {'type': 'priority'},
      ],
    });
    expect(p.actions.length, 1);
    expect((p.actions.single as PriorityConfig).high, isFalse);
  });

  test('шаблоны Игра, Работа, Кино', () {
    final t = profileTemplates();
    expect(t.map((e) => e.name), ['Игра', 'Работа', 'Кино']);
    expect(t.map((e) => e.id).toSet().length, 3);
  });

  test('GUID туда и обратно', () {
    const g = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c';
    final b = guidToBytes(g);
    expect(b.sublist(0, 4), [0xda, 0x7f, 0x5e, 0x8c]);
    expect(bytesToGuid(b), g);
    expect(() => guidToBytes('nope'), throwsFormatException);
  });
}
