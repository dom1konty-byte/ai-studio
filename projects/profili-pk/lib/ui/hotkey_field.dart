import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/hotkey.dart';
import 'keycap.dart';

final _names = <LogicalKeyboardKey, String>{
  for (var i = 0; i < 26; i++) LogicalKeyboardKey(0x61 + i): String.fromCharCode(0x41 + i),
  for (var i = 0; i < 10; i++) LogicalKeyboardKey(0x30 + i): '$i',
  LogicalKeyboardKey.f1: 'F1',
  LogicalKeyboardKey.f2: 'F2',
  LogicalKeyboardKey.f3: 'F3',
  LogicalKeyboardKey.f4: 'F4',
  LogicalKeyboardKey.f5: 'F5',
  LogicalKeyboardKey.f6: 'F6',
  LogicalKeyboardKey.f7: 'F7',
  LogicalKeyboardKey.f8: 'F8',
  LogicalKeyboardKey.f9: 'F9',
  LogicalKeyboardKey.f10: 'F10',
  LogicalKeyboardKey.f11: 'F11',
  LogicalKeyboardKey.f12: 'F12',
  LogicalKeyboardKey.space: 'Space',
  LogicalKeyboardKey.enter: 'Enter',
  LogicalKeyboardKey.insert: 'Insert',
  LogicalKeyboardKey.delete: 'Delete',
  LogicalKeyboardKey.home: 'Home',
  LogicalKeyboardKey.end: 'End',
  LogicalKeyboardKey.pageUp: 'PageUp',
  LogicalKeyboardKey.pageDown: 'PageDown',
  LogicalKeyboardKey.arrowLeft: 'Left',
  LogicalKeyboardKey.arrowUp: 'Up',
  LogicalKeyboardKey.arrowRight: 'Right',
  LogicalKeyboardKey.arrowDown: 'Down',
};

/// Поле «нажми сочетание». Backspace или крестик очищает.
class HotkeyField extends StatefulWidget {
  const HotkeyField({super.key, required this.value, required this.onChanged, this.error, this.label = 'Горячая клавиша'});

  final String value;
  final ValueChanged<String> onChanged;
  final String? error;
  final String label;

  @override
  State<HotkeyField> createState() => _HotkeyFieldState();
}

class _HotkeyFieldState extends State<HotkeyField> {
  final _focus = FocusNode();
  String? _hint;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.handled;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.backspace) {
      widget.onChanged('');
      setState(() => _hint = null);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.tab) return KeyEventResult.ignored;
    final name = _names[k];
    if (name == null) return KeyEventResult.handled; // сами модификаторы и прочее
    final hw = HardwareKeyboard.instance;
    final text = formatHotkey(
      ctrl: hw.isControlPressed,
      alt: hw.isAltPressed,
      shift: hw.isShiftPressed,
      win: hw.isMetaPressed,
      key: name,
    );
    if (text == null) {
      setState(() => _hint = 'Добавь Ctrl, Alt или Shift');
    } else {
      setState(() => _hint = null);
      widget.onChanged(text);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: ListenableBuilder(
        listenable: _focus,
        builder: (context, _) {
          final focused = _focus.hasFocus;
          return InkWell(
            onTap: _focus.requestFocus,
            child: InputDecorator(
              isFocused: focused,
              decoration: InputDecoration(
                labelText: widget.label,
                errorText: widget.error ?? _hint,
                helperText: focused ? 'Нажми сочетание (Backspace — убрать)' : null,
                suffixIcon: widget.value.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Убрать',
                        icon: const Icon(Icons.close),
                        onPressed: () => widget.onChanged(''),
                      ),
              ),
              child: widget.value.isEmpty
                  ? Text(focused ? 'Нажми сочетание…' : 'Не задана', style: const TextStyle(color: Colors.white54))
                  : Align(alignment: Alignment.centerLeft, child: Keycap(widget.value)),
            ),
          );
        },
      ),
    );
  }
}
