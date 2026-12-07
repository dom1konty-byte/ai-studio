import 'package:material_ui/material_ui.dart';

/// Цвета из docs/design.md (вариант C2).
abstract class C {
  static const bg = Color(0xFF111213);
  static const line = Color(0xFF222426);
  static const icon = Color(0xFF121314);
  static const bar = Color(0xFF0E0F10);
  static const tile = Color(0xFF1C1E20);
  static const tilePressed = Color(0xFF26292C);
  static const text = Color(0xFFE8E6E1);
  static const muted = Color(0xFFA8A49C);
  static const error = Color(0xFFFF7058);
  static const ok = Color(0xFF7FD18B);
  static const charging = Color(0xFFF0A53A);
  static const game = Color(0xFF6FA8DC);
  static const program = Color(0xFFE0BF5F);
  static const site = Color(0xFF7FC8A6);
  static const folder = Color(0xFFD9937A);
  static const track = Color(0xFF2C2F32);
  static const dangerBg = Color(0xFF3A2220);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: C.game,
    brightness: Brightness.dark,
  ).copyWith(surface: C.bg, onSurface: C.text, error: C.error);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: C.bg,
    fontFamily: 'Roboto',
    visualDensity: VisualDensity.compact,
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      width: 360,
    ),
  );
}

const months = [
  'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
  'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря', //
];
const weekdays = [
  'понедельник',
  'вторник',
  'среда',
  'четверг',
  'пятница',
  'суббота',
  'воскресенье',
];

String two(int v) => v.toString().padLeft(2, '0');

String formatTime(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

String formatDate(DateTime t) =>
    '${weekdays[t.weekday - 1]}, ${t.day} ${months[t.month - 1]}';
