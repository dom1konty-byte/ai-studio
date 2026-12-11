import 'package:material_ui/material_ui.dart';

/// Скрыть клавиатуру при нажатии вне поля ввода.
void hideKeyboard(PointerDownEvent _) =>
    FocusManager.instance.primaryFocus?.unfocus();
