import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Палитра Disciplo «Чёрно-белый» (docs/design.md, Редизайн v2).
class DisciploColors extends ThemeExtension<DisciploColors> {
  const DisciploColors({
    required this.surface1,
    required this.surface2,
    required this.segment,
    required this.line,
    required this.textSecondary,
    required this.accent,
    required this.allowed,
    required this.forbidden,
    required this.buy,
    required this.sell,
  });

  /// Поверхность `#0E0E0E`.
  final Color surface1;

  /// Выбранный сегмент `#262626`.
  final Color surface2;

  /// Фон сегмент-переключателя `#111111`.
  final Color segment;
  final Color line;
  final Color textSecondary;
  final Color accent;
  final Color allowed;
  final Color forbidden;
  final Color buy;
  final Color sell;

  static const DisciploColors dark = DisciploColors(
    surface1: Color(0xFF0E0E0E),
    surface2: Color(0xFF262626),
    segment: Color(0xFF111111),
    line: Color(0xFF1F1F1F),
    textSecondary: Color(0xFF7A7A7A),
    accent: Color(0xFFFFFFFF),
    allowed: Color(0xFF4ADE80),
    forbidden: Color(0xFFF87171),
    buy: Color(0xFFFFFFFF),
    sell: Color(0xFFFFFFFF),
  );

  static const Color background = Color(0xFF000000);
  static const Color text = Color(0xFFFFFFFF);

  /// Радиус скругления везде.
  static const double radius = 12;

  @override
  DisciploColors copyWith({
    Color? surface1,
    Color? surface2,
    Color? segment,
    Color? line,
    Color? textSecondary,
    Color? accent,
    Color? allowed,
    Color? forbidden,
    Color? buy,
    Color? sell,
  }) => DisciploColors(
    surface1: surface1 ?? this.surface1,
    surface2: surface2 ?? this.surface2,
    segment: segment ?? this.segment,
    line: line ?? this.line,
    textSecondary: textSecondary ?? this.textSecondary,
    accent: accent ?? this.accent,
    allowed: allowed ?? this.allowed,
    forbidden: forbidden ?? this.forbidden,
    buy: buy ?? this.buy,
    sell: sell ?? this.sell,
  );

  @override
  DisciploColors lerp(ThemeExtension<DisciploColors>? other, double t) {
    if (other is! DisciploColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return DisciploColors(
      surface1: l(surface1, other.surface1),
      surface2: l(surface2, other.surface2),
      segment: l(segment, other.segment),
      line: l(line, other.line),
      textSecondary: l(textSecondary, other.textSecondary),
      accent: l(accent, other.accent),
      allowed: l(allowed, other.allowed),
      forbidden: l(forbidden, other.forbidden),
      buy: l(buy, other.buy),
      sell: l(sell, other.sell),
    );
  }
}

extension DisciploTheme on BuildContext {
  DisciploColors get dc => Theme.of(this).extension<DisciploColors>()!;
}

/// Стили чисел: JetBrains Mono, tabular. В assets только веса 400 и 500.
class DisciploText {
  static TextStyle number({
    double size = 18,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => GoogleFonts.jetBrainsMono(
    fontSize: size,
    height: 1.3,
    fontWeight: weight.value >= 500 ? FontWeight.w500 : FontWeight.w400,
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
  const bg = DisciploColors.background;
  const fg = DisciploColors.text;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: c.accent,
        onPrimary: bg,
        secondary: c.accent,
        onSecondary: bg,
        surface: bg,
        onSurface: fg,
        onSurfaceVariant: c.textSecondary,
        surfaceTint: Colors.transparent,
        surfaceContainerLowest: bg,
        surfaceContainerLow: c.surface1,
        surfaceContainer: c.surface1,
        surfaceContainerHigh: c.surface2,
        surfaceContainerHighest: c.surface2,
        outline: c.line,
        outlineVariant: c.line,
        error: c.forbidden,
        onError: bg,
      );

  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  // google_fonts строит TextTheme из flutter/material, у material_ui свой тип,
  // поэтому шрифт применяем к каждому стилю отдельно (только веса 400/500/600).
  TextStyle? f(TextStyle? s) {
    if (s == null) return null;
    final w = s.fontWeight;
    final weight = w == null || w.value <= 400
        ? FontWeight.w400
        : (w.value <= 500 ? FontWeight.w500 : FontWeight.w600);
    return GoogleFonts.inter(
      textStyle: s.copyWith(fontWeight: weight),
      color: fg,
    );
  }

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
  final radius = BorderRadius.circular(DisciploColors.radius);
  UnderlineInputBorder underline(Color col, [double w = 1]) =>
      UnderlineInputBorder(
        borderSide: BorderSide(color: col, width: w),
      );
  final shape = RoundedRectangleBorder(borderRadius: radius);

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    textTheme: textTheme,
    extensions: const [DisciploColors.dark],
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    appBarTheme: AppBarThemeData(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 20,
      actionsPadding: const EdgeInsets.only(right: 8),
      iconTheme: IconThemeData(color: c.textSecondary),
      actionsIconTheme: IconThemeData(color: c.textSecondary),
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontSize: 20,
        height: 28 / 20,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: false,
      isDense: true,
      border: underline(c.line),
      enabledBorder: underline(c.line),
      disabledBorder: underline(c.line),
      focusedBorder: underline(c.accent, 1.5),
      errorBorder: underline(c.forbidden),
      focusedErrorBorder: underline(c.forbidden, 1.5),
      errorStyle: TextStyle(color: c.forbidden, fontSize: 12),
      helperStyle: TextStyle(color: c.textSecondary, fontSize: 12),
      hintStyle: TextStyle(color: c.textSecondary),
      labelStyle: TextStyle(color: c.textSecondary),
      floatingLabelStyle: TextStyle(color: c.textSecondary),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: c.accent,
        foregroundColor: bg,
        disabledBackgroundColor: c.surface2,
        disabledForegroundColor: c.textSecondary,
        shape: shape,
        elevation: 0,
        textStyle: textTheme.labelLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: fg,
        disabledForegroundColor: c.textSecondary,
        side: BorderSide(color: c.surface2),
        shape: shape,
        textStyle: textTheme.labelLarge?.copyWith(fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: fg,
        shape: shape,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        shape: WidgetStatePropertyAll(shape),
        side: WidgetStatePropertyAll(BorderSide(color: c.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.surface2 : bg,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? fg : c.textSecondary,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: bg,
      selectedColor: c.surface2,
      side: BorderSide(color: c.surface2),
      shape: shape,
      labelStyle: textTheme.labelLarge?.copyWith(color: fg),
      checkmarkColor: fg,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(bg),
      side: WidgetStateBorderSide.resolveWith(
        (s) => BorderSide(
          color: s.contains(WidgetState.selected) ? c.accent : c.textSecondary,
          width: 1.5,
        ),
      ),
      shape: const CircleBorder(),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? bg : c.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : c.surface2,
      ),
      trackOutlineColor: WidgetStatePropertyAll(c.line),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.line,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: bg,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: shape,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.surface2,
      contentTextStyle: textTheme.bodyMedium,
      actionTextColor: c.accent,
      behavior: SnackBarBehavior.floating,
      shape: shape,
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
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(DisciploColors.radius),
        ),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: fg,
      unselectedLabelColor: c.textSecondary,
      indicatorColor: c.accent,
      dividerColor: c.line,
      tabAlignment: TabAlignment.start,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.textSecondary,
      minVerticalPadding: 8,
      subtitleTextStyle: TextStyle(color: c.textSecondary, fontSize: 12),
    ),
    splashColor: Colors.white.withValues(alpha: 0.06),
    highlightColor: Colors.white.withValues(alpha: 0.04),
  );
}
