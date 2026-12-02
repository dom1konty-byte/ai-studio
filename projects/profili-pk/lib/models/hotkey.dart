// Сочетание клавиш: текст «Ctrl+Alt+1» <-> модификаторы и код клавиши Windows.

const modAlt = 0x1;
const modCtrl = 0x2;
const modShift = 0x4;
const modWin = 0x8;

class Hotkey {
  const Hotkey(this.mods, this.vk);
  final int mods;
  final int vk;
}

final Map<String, int> _keys = _buildKeys();

Map<String, int> _buildKeys() {
  final m = <String, int>{};
  for (var c = 0x41; c <= 0x5A; c++) {
    m[String.fromCharCode(c)] = c;
  }
  for (var c = 0x30; c <= 0x39; c++) {
    m[String.fromCharCode(c)] = c;
  }
  for (var i = 1; i <= 24; i++) {
    m['F$i'] = 0x70 + i - 1;
  }
  for (var i = 0; i <= 9; i++) {
    m['Num$i'] = 0x60 + i;
  }
  m.addAll({
    'Space': 0x20,
    'Enter': 0x0D,
    'Insert': 0x2D,
    'Delete': 0x2E,
    'Home': 0x24,
    'End': 0x23,
    'PageUp': 0x21,
    'PageDown': 0x22,
    'Left': 0x25,
    'Up': 0x26,
    'Right': 0x27,
    'Down': 0x28,
  });
  return m;
}

/// Допустимые имена клавиш (без модификаторов).
bool isKnownKey(String name) => _keys.containsKey(name);

/// Собирает текст сочетания. Нужен хотя бы один модификатор.
String? formatHotkey({
  required bool ctrl,
  required bool alt,
  required bool shift,
  required bool win,
  required String key,
}) {
  if (!isKnownKey(key) || !(ctrl || alt || shift || win)) return null;
  return [if (ctrl) 'Ctrl', if (alt) 'Alt', if (shift) 'Shift', if (win) 'Win', key].join('+');
}

/// null = текст не разобрать.
Hotkey? parseHotkey(String text) {
  if (text.trim().isEmpty) return null;
  final parts = text.split('+').map((e) => e.trim()).toList();
  var mods = 0;
  int? vk;
  for (final p in parts) {
    switch (p) {
      case 'Ctrl':
        mods |= modCtrl;
      case 'Alt':
        mods |= modAlt;
      case 'Shift':
        mods |= modShift;
      case 'Win':
        mods |= modWin;
      default:
        if (vk != null) return null;
        vk = _keys[p];
        if (vk == null) return null;
    }
  }
  if (vk == null || mods == 0) return null;
  return Hotkey(mods, vk);
}
