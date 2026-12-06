import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Токены из docs/design.md («Минимал + красная точка»).
abstract final class WolnaColors {
  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF121212);
  static const text = Color(0xFFFFFFFF);
  static const textDim = Color(0xFF8A8A8A);
  static const textFaint = Color(0xFF666666);
  static const dotOff = Color(0xFF333333);
  static const cover = Color(0xFF1A1A1A);
  static const coverIcon = Color(0xFF444444);
  static const accent = Color(0xFFFF2B2B);
  static const onLight = Color(0xFF000000);
}

abstract final class WolnaRadius {
  static const cover = 6.0;
  static const coverBig = 8.0;
  static const sheet = 16.0;
}

/// Длительности анимаций (все ≤ 250 мс). Выключатель «Анимации» делает их нулевыми через [scaled].
abstract final class Motion {
  static const screen = Duration(milliseconds: 250);
  static const hero = Duration(milliseconds: 250);
  static const heroBack = Duration(milliseconds: 220);
  static const fade = Duration(milliseconds: 200);
  static const blink = Duration(milliseconds: 1600);
}

/// Длительность с учётом выключателя «Анимации».
Duration scaled(Duration d, bool animationsOn) => animationsOn ? d : Duration.zero;

const fontFamily = 'Inter';

/// Стиль Inter. Цифры всегда табличные (одной ширины), чтобы время не «прыгало».
TextStyle txt({
  double size = 14,
  int weight = 400,
  Color color = WolnaColors.text,
  double letterSpacing = 0,
  double? height,
}) => TextStyle(
  fontFamily: fontFamily,
  fontSize: size,
  fontWeight: FontWeight.values[(weight ~/ 100) - 1],
  color: color,
  letterSpacing: letterSpacing,
  height: height,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// Заголовок экрана: 22, жирный.
TextStyle get titleStyle => txt(size: 22, weight: 700);

/// Название в строке списка: 14.
TextStyle get rowTitleStyle => txt(size: 14, weight: 500);

/// Подпись: 11, серый.
TextStyle get dimStyle => txt(size: 11, color: WolnaColors.textDim);
TextStyle get timeStyle => txt(size: 11, color: WolnaColors.textDim);

/// Кнопки и вкладки-слова: 12, разрядка 1.
TextStyle labelStyle({Color color = WolnaColors.text}) => txt(size: 12, weight: 500, color: color, letterSpacing: 1);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: WolnaColors.accent, brightness: Brightness.dark).copyWith(
    surface: WolnaColors.bg,
    primary: WolnaColors.text,
    onPrimary: WolnaColors.onLight,
    onSurface: WolnaColors.text,
    error: WolnaColors.accent,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: WolnaColors.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: const Color(0x14FFFFFF),
    dividerColor: Colors.transparent,
  );
  const pill = StadiumBorder();
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: WolnaColors.text, displayColor: WolnaColors.text, fontFamily: fontFamily),
    appBarTheme: const AppBarTheme(
      backgroundColor: WolnaColors.bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    dividerTheme: const DividerThemeData(color: Colors.transparent, thickness: 0, space: 0),
    iconTheme: const IconThemeData(color: WolnaColors.text, weight: 300, size: 24),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: WolnaColors.textDim,
        minimumSize: const Size(48, 48),
        shape: const CircleBorder(),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        shape: const WidgetStatePropertyAll(pill),
        elevation: const WidgetStatePropertyAll(0),
        textStyle: WidgetStatePropertyAll(txt(size: 14, weight: 500)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
        foregroundColor: const WidgetStatePropertyAll(WolnaColors.onLight),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.pressed) ? const Color(0xFFD9D9D9) : WolnaColors.text,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        shape: const WidgetStatePropertyAll(pill),
        textStyle: WidgetStatePropertyAll(txt(size: 14, weight: 500)),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? WolnaColors.dotOff : WolnaColors.text,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? WolnaColors.onLight : WolnaColors.textDim,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? WolnaColors.text : WolnaColors.dotOff,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: WolnaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(WolnaRadius.sheet)),
      titleTextStyle: txt(size: 18, weight: 700),
      contentTextStyle: txt(size: 14, color: WolnaColors.textDim),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: WolnaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalBackgroundColor: WolnaColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(WolnaRadius.sheet))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: WolnaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      textStyle: txt(size: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: WolnaColors.textDim,
      textColor: WolnaColors.text,
      titleTextStyle: txt(size: 14, weight: 500),
      subtitleTextStyle: dimStyle,
    ),
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: txt(size: 14, color: WolnaColors.textDim),
      filled: true,
      fillColor: WolnaColors.cover,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
    ),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: WolnaColors.text, selectionColor: Color(0x55FFFFFF)),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: WolnaColors.surface,
      elevation: 0,
      contentTextStyle: txt(size: 13),
      actionTextColor: WolnaColors.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

/// Лёгкая отдача при нажатии.
void tick() => HapticFeedback.selectionClick();
