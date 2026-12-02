import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/hotkey.dart';

void main() {
  test('разбор и сборка сочетания', () {
    final h = parseHotkey('Ctrl+Alt+1')!;
    expect(h.mods, modCtrl | modAlt);
    expect(h.vk, 0x31);
    expect(parseHotkey('F5'), isNull); // без модификатора нельзя
    expect(parseHotkey('Ctrl+Foo'), isNull);
    expect(parseHotkey(''), isNull);
    expect(formatHotkey(ctrl: true, alt: false, shift: true, win: false, key: 'F9'), 'Ctrl+Shift+F9');
    expect(formatHotkey(ctrl: false, alt: false, shift: false, win: false, key: 'A'), isNull);
  });
}
