import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Палитра Disciplo (docs/design.md).
class DisciploColors extends ThemeExtension<DisciploColors> {
  const DisciploColors({
    required this.surface1,
    required this.surface2,
    required this.line,
    required this.textSecondary,
    required this.accent,
    required this.allowed,
    required this.forbidden,
    required this.buy,
    required this.sell,
  });

  final Color surface1;
  final Color surface2;
  final Color line;
  final Color textSecondary;
  final Color accent;
  final Color allowed;
  final Color forbidden;
  final Color buy;
  final Color sell;

  static const DisciploColors dark = DisciploColors(
    surface1: Color(0xFF17191A),
    surface2: Color(0xFF222527),
    line: Color(0xFF2C2F31),
    textSecondary: Color(0xFF9D9A91),
    accent: Color(0xFFD8A24A),
    allowed: Color(0xFF62C08A),
    forbidden: Color(0xFFEA6A5E),
    buy: Color(0xFF7FB3E8),
    sell: Color(0xFFE39A5F),
  );

  static const Color background = Color(0xFF0F1011);
  static const Color text = Color(0xFFECE8DE);

  @override
  DisciploColors copyWith() => this;

  @override
  DisciploColors lerp(ThemeExtension<DisciploColors>? other, double t) => this;
}

extension DisciploTheme on BuildContext {
  DisciploColors get dc => Theme.of(this).extension<DisciploColors>()!;
}

/// Стили чисел: IBM Plex Mono, tabular.
class DisciploText {
  static TextStyle number({
    double size = 18,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => GoogleFonts.ibmPlexMono(
    fontSize: size,
    height: 1.3,
    fontWeight: weight,
    color: color,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Знак «минус» из дизайна для RR.
String fmtRr(double v, [int d = 1]) {
  if (v > 0) return '+${v.toStringAsFixed(d)}';
  if (v < 0) return '−${(-v).toStringAsFixed(d)}';
  return v.toStringAsFixed(d);
}

ThemeData buildTheme() {
  GoogleFonts.config.allowRuntimeFetching = false;
  const c = DisciploColors.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: c.accent,
        onPrimary: DisciploColors.background,
        surface: DisciploColors.background,
        onSurface: DisciploColors.text,
        onSurfaceVariant: c.textSecondary,
        surfaceContainerLowest: DisciploColors.background,
        surfaceContainerLow: c.surface1,
        surfaceContainer: c.surface1,
        surfaceContainerHigh: c.surface2,
        surfaceContainerHighest: c.surface2,
        outline: c.line,
        outlineVariant: c.line,
        error: c.forbidden,
        onError: DisciploColors.background,
      );

  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  // google_fonts строит TextTheme из flutter/material, у material_ui свой тип,
  // поэтому шрифт применяем к каждому стилю отдельно.
  TextStyle? f(TextStyle? s) => s == null
      ? null
      : GoogleFonts.ibmPlexSans(textStyle: s, color: DisciploColors.text);
  final bt = base.textTheme;
  final textTheme = bt.copyWith(
    displayLarge: f(bt.displayLarge),
    displayMedium: f(bt.displayMedium),
    displaySmall: f(bt.displaySmall),
    headlineLarge: f(bt.headlineLarge),
    headlineMedium: f(bt.headlineMedium),
    headlineSmall: f(bt.headlineSmall),
    titleLarge: f(bt.titleLarge),
    titleMedium: f(bt.titleMedium),
    titleSmall: f(bt.titleSmall),
    bodyLarge: f(bt.bodyLarge),
    bodyMedium: f(bt.bodyMedium),
    bodySmall: f(bt.bodySmall),
    labelLarge: f(bt.labelLarge),
    labelMedium: f(bt.labelMedium),
    labelSmall: f(bt.labelSmall),
  );
  final radius = BorderRadius.circular(8);
  OutlineInputBorder border(Color col, [double w = 1]) => OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: col, width: w),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: DisciploColors.background,
    canvasColor: DisciploColors.background,
    textTheme: textTheme,
    extensions: const [DisciploColors.dark],
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: DisciploColors.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w600,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: DisciploColors.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: c.accent.withValues(alpha: 0.16),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: c.accent),
      ),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? c.accent : c.textSecondary,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => textTheme.labelMedium?.copyWith(
          fontSize: 12,
          color: s.contains(WidgetState.selected) ? c.accent : c.textSecondary,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.surface1,
      border: border(c.line),
      enabledBorder: border(c.line),
      focusedBorder: border(c.accent, 2),
      errorBorder: border(c.forbidden),
      focusedErrorBorder: border(c.forbidden, 2),
      errorStyle: TextStyle(color: c.forbidden, fontSize: 12),
      helperStyle: TextStyle(color: c.textSecondary, fontSize: 12),
      labelStyle: TextStyle(color: c.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: textTheme.labelLarge?.copyWith(fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: DisciploColors.text,
        side: BorderSide(color: c.line),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: c.accent,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: radius),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: c.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.surface2 : c.surface1,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? DisciploColors.text
              : c.textSecondary,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface1,
      selectedColor: c.surface2,
      side: BorderSide(color: c.line),
      shape: RoundedRectangleBorder(borderRadius: radius),
      labelStyle: textTheme.labelLarge?.copyWith(color: DisciploColors.text),
      checkmarkColor: c.accent,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? c.allowed : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(DisciploColors.background),
      side: BorderSide(color: c.textSecondary, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? DisciploColors.background
            : c.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : c.surface2,
      ),
      trackOutlineColor: WidgetStatePropertyAll(c.line),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.surface2,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: DisciploColors.background,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.surface2,
      contentTextStyle: textTheme.bodyMedium,
      actionTextColor: c.accent,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface1,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: c.line),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface1,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.accent,
      unselectedLabelColor: c.textSecondary,
      indicatorColor: c.accent,
      dividerColor: c.line,
      tabAlignment: TabAlignment.start,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.textSecondary,
      minVerticalPadding: 8,
    ),
    splashColor: c.accent.withValues(alpha: 0.12),
    highlightColor: c.surface2,
  );
}
