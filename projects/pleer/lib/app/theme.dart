import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Токены из docs/design.md («Точки, ч/б»).
abstract final class WolnaColors {
  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF0D0D0D);
  static const line = Color(0xFF222222);
  static const text = Color(0xFFFFFFFF);
  static const textDim = Color(0xFF8A8A8A);
  static const dotOff = Color(0xFF333333);
  static const accent = Color(0xFFFF2B2B);
  static const onAccent = Color(0xFF000000);
  static const error = accent;
  static const pressed = Color(0xFFD9D9D9);
}

abstract final class WolnaRadius {
  static const small = 4.0;
  static const sheet = 8.0;
}

/// Длительности анимаций. Выключатель «Анимации» делает их нулевыми через [scaled].
abstract final class Motion {
  static const screen = Duration(milliseconds: 250);
  static const hero = Duration(milliseconds: 280);
  static const heroBack = Duration(milliseconds: 240);
  static const blink = Duration(milliseconds: 600);
}

/// Длительность с учётом выключателя «Анимации».
Duration scaled(Duration d, bool animationsOn) => animationsOn ? d : Duration.zero;

/// Ступенчатая кривая: [steps] скачков вместо плавного хода.
class StepCurve extends Curve {
  const StepCurve(this.steps);

  final int steps;

  @override
  double transformInternal(double t) => (t * steps).floor().clamp(0, steps) / steps;
}

const monoFamily = 'JetBrainsMono';

/// Стиль JetBrains Mono нужной жирности (шрифт переменный: ось wght задаём явно).
TextStyle mono({
  double size = 15,
  int weight = 400,
  Color color = WolnaColors.text,
  double letterSpacing = 0,
  double? height,
}) => TextStyle(
  fontFamily: monoFamily,
  fontSize: size,
  fontWeight: FontWeight.values[(weight ~/ 100) - 1],
  fontVariations: [FontVariation.weight(weight.toDouble())],
  color: color,
  letterSpacing: letterSpacing,
  height: height,
);

/// Кнопки, вкладки: 13/500, верхний регистр (строки пишем сразу заглавными), разрядка +8%.
TextStyle buttonStyle({Color color = WolnaColors.text}) => mono(size: 13, weight: 500, color: color, letterSpacing: 13 * 0.08);

TextStyle get dimStyle => mono(size: 12, color: WolnaColors.textDim);
TextStyle get timeStyle => mono(size: 12, color: WolnaColors.textDim);
TextStyle get captionStyle => mono(size: 12, color: WolnaColors.textDim, letterSpacing: 12 * 0.04);

const sheetBorder = BorderSide(color: WolnaColors.line);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: WolnaColors.accent, brightness: Brightness.dark).copyWith(
    surface: WolnaColors.bg,
    primary: WolnaColors.accent,
    onPrimary: WolnaColors.onAccent,
    onSurface: WolnaColors.text,
    outlineVariant: WolnaColors.line,
    error: WolnaColors.accent,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: monoFamily,
    scaffoldBackgroundColor: WolnaColors.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: const Color(0x14FFFFFF),
    dividerColor: WolnaColors.line,
  );
  final shape4 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(WolnaRadius.small));
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: WolnaColors.text, displayColor: WolnaColors.text, fontFamily: monoFamily),
    appBarTheme: const AppBarTheme(
      backgroundColor: WolnaColors.bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    dividerTheme: const DividerThemeData(color: WolnaColors.line, thickness: 1, space: 1),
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
        shape: WidgetStatePropertyAll(shape4),
        elevation: const WidgetStatePropertyAll(0),
        textStyle: WidgetStatePropertyAll(buttonStyle()),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
        foregroundColor: const WidgetStatePropertyAll(WolnaColors.onAccent),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.pressed) ? WolnaColors.pressed : WolnaColors.text,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        shape: WidgetStatePropertyAll(shape4),
        textStyle: WidgetStatePropertyAll(buttonStyle()),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
        foregroundColor: const WidgetStatePropertyAll(WolnaColors.text),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStateProperty.resolveWith(
          (s) => BorderSide(color: s.contains(WidgetState.pressed) ? WolnaColors.text : WolnaColors.line),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        shape: WidgetStatePropertyAll(shape4),
        textStyle: WidgetStatePropertyAll(buttonStyle()),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? WolnaColors.dotOff : WolnaColors.text,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? WolnaColors.text : WolnaColors.textDim,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? WolnaColors.accent : WolnaColors.bg,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? WolnaColors.accent : WolnaColors.line,
      ),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: WolnaColors.bg,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      elevation: 0,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => mono(
          size: 11,
          weight: 500,
          letterSpacing: 11 * 0.08,
          color: s.contains(WidgetState.selected) ? WolnaColors.text : WolnaColors.textDim,
        ),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: WolnaColors.line,
      dividerHeight: 1,
      indicatorColor: Colors.transparent,
      indicator: const BoxDecoration(),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      labelPadding: const EdgeInsets.symmetric(horizontal: 12),
      tabAlignment: TabAlignment.start,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: WolnaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(WolnaRadius.sheet),
        side: sheetBorder,
      ),
      titleTextStyle: mono(size: 16, weight: 500),
      contentTextStyle: mono(size: 14, color: WolnaColors.textDim),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: WolnaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalBackgroundColor: WolnaColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(WolnaRadius.sheet)),
        side: sheetBorder,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: WolnaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      textStyle: mono(size: 13, weight: 500, letterSpacing: 13 * 0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(WolnaRadius.small), side: sheetBorder),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: WolnaColors.text,
      textColor: WolnaColors.text,
      titleTextStyle: mono(size: 14, weight: 500),
      subtitleTextStyle: dimStyle,
    ),
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: mono(size: 14, color: WolnaColors.textDim),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(WolnaRadius.small), borderSide: const BorderSide(color: WolnaColors.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(WolnaRadius.small), borderSide: const BorderSide(color: WolnaColors.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(WolnaRadius.small), borderSide: const BorderSide(color: WolnaColors.text)),
    ),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: WolnaColors.text, selectionColor: Color(0x55FFFFFF)),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: WolnaColors.surface,
      elevation: 0,
      contentTextStyle: mono(size: 13),
      actionTextColor: WolnaColors.text,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(WolnaRadius.small),
        side: const BorderSide(color: WolnaColors.line),
      ),
    ),
  );
}

/// Лёгкая отдача при нажатии.
void tick() => HapticFeedback.selectionClick();
