import 'package:material_ui/material_ui.dart';

// Тема «Библиотека»: только тёмная (docs/design.md).
const bgColor = Color(0xFF101014);
const panelColor = Color(0xFF1A1A21);
const barColor = Color(0xFF16161C);
const errorColor = Color(0xFFFF5252);
const okColor = Color(0xFF4CFF8A);

const profileColors = <int>[
  0xFF00E5FF,
  0xFFFF6A00,
  0xFFB026FF,
  0xFFFF2D75,
  0xFF4CFF8A,
  0xFFFFE600,
  0xFF3D7BFF,
  0xFF9AA3D6,
];

const profileIcons = ['🎮', '🎯', '💼', '🎬', '🎵', '💻', '🖥️', '⚽', '🏎️', '🕹️', '📺', '🎧', '✏️', '📚', '🔥', '🚀'];

const monoFont = 'Consolas';

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Colors.white, brightness: Brightness.dark).copyWith(
    surface: bgColor,
    error: errorColor,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bgColor,
    fontFamily: 'Segoe UI',
    appBarTheme: const AppBarTheme(backgroundColor: bgColor, surfaceTintColor: Colors.transparent),
    cardTheme: CardThemeData(
      color: panelColor,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48)),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
  );
}
