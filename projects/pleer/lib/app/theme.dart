import 'package:material_ui/material_ui.dart';

/// Токены из docs/design.md.
abstract final class WolnaColors {
  static const bg = Color(0xFF151417);
  static const glass = Color(0x12FFFFFF); // белый 7%
  static const glassBorder = Color(0x1AFFFFFF); // белый 10%
  static const glassSel = Color(0x1FFFFFFF); // белый 12%
  static const text = Color(0xFFF2F0F5);
  static const textDim = Color(0xFFA9A6B0);
  static const accent = Color(0xFF8E86FF);
  static const error = Color(0xFFFF8A80);
  static const scrim = Color(0x33000000);
}

abstract final class WolnaRadius {
  static const panel = 20.0;
  static const cover = 12.0;
  static const bigCover = 24.0;
  static const segment = 14.0;
}

/// Длительности анимаций. Выключатель «Анимации» (позже) умножает их на 0.
abstract final class Motion {
  static const screen = Duration(milliseconds: 300);
  static const hero = Duration(milliseconds: 420);
  static const heroBack = Duration(milliseconds: 320);
  static const tab = Duration(milliseconds: 220);
  static const color = Duration(milliseconds: 600);
}

/// Длительность с учётом выключателя «Анимации».
Duration scaled(Duration d, bool animationsOn) => animationsOn ? d : Duration.zero;

const sheetColor = Color(0xF01E1C22);

const _fontFamily = 'Manrope';

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: WolnaColors.accent, brightness: Brightness.dark).copyWith(
    surface: WolnaColors.bg,
    onSurface: WolnaColors.text,
    error: WolnaColors.error,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: _fontFamily,
    scaffoldBackgroundColor: Colors.transparent,
    splashFactory: InkRipple.splashFactory,
    highlightColor: const Color(0x14FFFFFF),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: WolnaColors.text, displayColor: WolnaColors.text, fontFamily: _fontFamily),
    appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
      thumbColor: Colors.white,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      overlayColor: Colors.white.withValues(alpha: 0.12),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      elevation: 0,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: states.contains(WidgetState.selected) ? scheme.primary : WolnaColors.textDim,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xCC2A2830),
      contentTextStyle: const TextStyle(color: WolnaColors.error, fontFamily: _fontFamily, fontSize: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(WolnaRadius.cover)),
    ),
  );
}

const dimStyle = TextStyle(fontSize: 13, color: WolnaColors.textDim);
const timeStyle = TextStyle(fontSize: 12, color: WolnaColors.textDim, fontFeatures: [FontFeature.tabularFigures()]);
