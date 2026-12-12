import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Палитра Disciplo, стиль v3 (docs/design.md, «Редизайн v3»):
/// чёрная шапка, светлая подложка, белые строки, металлические карточки.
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

  /// Белая строка / блок.
  final Color surface1;

  /// Выбранный элемент, плашка `#ECECEA`.
  final Color surface2;

  /// Светлая «таблетка» `#F2F2F0`.
  final Color segment;
  final Color line;
  final Color textSecondary;
  final Color accent;
  final Color allowed;
  final Color forbidden;
  final Color buy;
  final Color sell;

  static const DisciploColors dark = DisciploColors(
    surface1: Color(0xFFFFFFFF),
    surface2: Color(0xFFECECEA),
    segment: Color(0xFFF2F2F0),
    line: Color(0xFFECECEA),
    textSecondary: Color(0xFF8D8D92),
    accent: Color(0xFF111111),
    allowed: Color(0xFF1F9D55),
    forbidden: Color(0xFFE0524A),
    buy: Color(0xFF111111),
    sell: Color(0xFF111111),
  );

  /// Светлая подложка (sheet) `#F3F3F1`.
  static const Color background = Color(0xFFF3F3F1);

  /// Текст на светлом `#111`.
  static const Color text = Color(0xFF111111);

  /// Чёрная шапка.
  static const Color header = Color(0xFF000000);

  /// Текст на металле.
  static const Color metalText = Color(0xFF2B2B2E);

  /// Радиус скругления белых строк.
  static const double radius = 22;

  /// Нижний отступ скролла под плавающую панель навигации.
  static const double navClearance = 120;

  static const silverGradient = LinearGradient(
    begin: Alignment(-1, -0.6),
    end: Alignment(1, 0.6),
    colors: [
      Color(0xFFC9CACD),
      Color(0xFFA9AAAE),
      Color(0xFFD7D8DB),
      Color(0xFFA3A4A8),
      Color(0xFFC4C5C8),
    ],
    stops: [0, 0.3, 0.52, 0.75, 1],
  );

  static const goldGradient = LinearGradient(
    begin: Alignment(-1, -0.6),
    end: Alignment(1, 0.6),
    colors: [
      Color(0xFFDCCB9A),
      Color(0xFFC3A873),
      Color(0xFFE2D3A5),
      Color(0xFFBFA36C),
      Color(0xFFD9C795),
    ],
    stops: [0, 0.35, 0.55, 0.8, 1],
  );

  static const RadialGradient violetGradient = RadialGradient(
    center: Alignment(-0.3, -0.4),
    radius: 1.0,
    colors: [Color(0xFF6D52EE), Color(0xFF4A2FD0)],
  );

  static const RadialGradient openGradient = RadialGradient(
    center: Alignment(-0.3, -0.4),
    radius: 1.0,
    colors: [Color(0xFF34C77B), Color(0xFF1F9D55)],
  );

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

/// Стили чисел: Inter с табличными цифрами. В assets веса 400, 500, 600.
class DisciploText {
  static TextStyle number({
    double size = 18,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? letterSpacing,
  }) => GoogleFonts.inter(
    fontSize: size,
    height: 1.3,
    fontWeight: weight.value <= 400
        ? FontWeight.w400
        : (weight.value <= 500 ? FontWeight.w500 : FontWeight.w600),
    color: color,
    letterSpacing: letterSpacing,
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
  const sheet = DisciploColors.background;
  const fg = DisciploColors.text;
  const black = DisciploColors.header;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: Brightness.light,
      ).copyWith(
        primary: c.accent,
        onPrimary: Colors.white,
        secondary: c.accent,
        onSecondary: Colors.white,
        surface: sheet,
        onSurface: fg,
        onSurfaceVariant: c.textSecondary,
        surfaceTint: Colors.transparent,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Colors.white,
        surfaceContainer: Colors.white,
        surfaceContainerHigh: Colors.white,
        surfaceContainerHighest: c.surface2,
        outline: c.line,
        outlineVariant: c.line,
        error: c.forbidden,
        onError: Colors.white,
      );

  final base = ThemeData(brightness: Brightness.light, useMaterial3: true);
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
      fontFeatures: const [FontFeature.tabularFigures()],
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
  final pill = BorderRadius.circular(30);
  UnderlineInputBorder underline(Color col, [double w = 1]) =>
      UnderlineInputBorder(
        borderSide: BorderSide(color: col, width: w),
      );
  final shape = RoundedRectangleBorder(borderRadius: pill);
  const hairline = Color(0xFFD9D9D6);

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: sheet,
    canvasColor: sheet,
    textTheme: textTheme,
    extensions: const [DisciploColors.dark],
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    appBarTheme: AppBarThemeData(
      backgroundColor: black,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      actionsPadding: const EdgeInsets.only(right: 8),
      iconTheme: const IconThemeData(color: Colors.white),
      actionsIconTheme: const IconThemeData(color: Colors.white),
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: false,
      isDense: true,
      border: underline(hairline),
      enabledBorder: underline(hairline),
      disabledBorder: underline(hairline),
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
        foregroundColor: Colors.white,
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
        backgroundColor: Colors.white,
        disabledForegroundColor: c.textSecondary,
        side: const BorderSide(color: hairline),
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
        side: const WidgetStatePropertyAll(BorderSide(color: hairline)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.surface2 : Colors.white,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? fg : c.textSecondary,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: c.surface2,
      side: const BorderSide(color: hairline),
      shape: shape,
      labelStyle: textTheme.labelLarge?.copyWith(color: fg),
      secondaryLabelStyle: textTheme.labelLarge?.copyWith(color: fg),
      checkmarkColor: fg,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: WidgetStateBorderSide.resolveWith(
        (s) => BorderSide(
          color: s.contains(WidgetState.selected)
              ? c.accent
              : const Color(0xFFC8C8CC),
          width: 1.5,
        ),
      ),
      shape: const CircleBorder(),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : hairline,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.line,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: Colors.white,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: const CircleBorder(),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xFF111113),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
      actionTextColor: Colors.white,
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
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
    splashColor: Colors.black.withValues(alpha: 0.05),
    highlightColor: Colors.black.withValues(alpha: 0.03),
  );
}
