import 'package:material_ui/material_ui.dart';

/// One colour per macro, used the same way on every screen (bars, dots,
/// totals) so a colour always means the same nutrient. Mid-tones that stay
/// readable on both the light and the dark surfaces.
class MacroColors {
  static const protein = Color(0xFF7C9CD6);
  static const carbs = Color(0xFFD9A85B);
  static const fat = Color(0xFFD98A8A);

  /// Sync problems are a warning, not an error: one tap fixes them. Text in
  /// this colour needs 4.5:1, which no single mid-tone gives on both the light
  /// and the dark surfaces, hence one value per brightness.
  static Color warningFor(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFE0A040) : const Color(0xFF8A5200);

  static Color warningOf(BuildContext context) =>
      warningFor(Theme.of(context).brightness);
}

/// Spacing scale and shape tokens shared by every screen.
class Space {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  /// Horizontal margin of a page.
  static const double page = 20;
}

class Radii {
  static const double card = 20;

  /// Inputs and chips.
  static const double field = 14;
}

const _onAccent = Color(0xFF0E1A10);

/// Warm neutral surfaces with a single green accent. Depth comes from the
/// surface-container roles, not outlines, and nothing is red-shaming.
ColorScheme _scheme(Brightness b) {
  if (b == Brightness.dark) {
    return const ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFF7BC47F),
      onPrimary: _onAccent,
      primaryContainer: Color(0xFF24382A),
      onPrimaryContainer: Color(0xFFCDEBCF),
      secondary: Color(0xFF9A9A92),
      onSecondary: _onAccent,
      secondaryContainer: Color(0xFF232321),
      onSecondaryContainer: Color(0xFFEDEDE8),
      tertiary: Color(0xFF9A9A92),
      onTertiary: _onAccent,
      error: Color(0xFFD98A8A),
      onError: Color(0xFF2A1010),
      errorContainer: Color(0xFF3A2424),
      onErrorContainer: Color(0xFFF2CFCF),
      surface: Color(0xFF121211),
      onSurface: Color(0xFFEDEDE8),
      onSurfaceVariant: Color(0xFF9A9A92),
      outline: Color(0xFF2E2E2B),
      outlineVariant: Color(0xFF2E2E2B),
      surfaceContainerLowest: Color(0xFF0D0D0C),
      surfaceContainerLow: Color(0xFF1A1A18),
      surfaceContainer: Color(0xFF1E1E1C),
      surfaceContainerHigh: Color(0xFF232321),
      surfaceContainerHighest: Color(0xFF2A2A27),
      inverseSurface: Color(0xFFEDEDE8),
      onInverseSurface: Color(0xFF121211),
      inversePrimary: Color(0xFF2E7D45),
      surfaceTint: Colors.transparent,
    );
  }
  return const ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF2E7D45),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFD5EBD9),
    onPrimaryContainer: Color(0xFF0E2A16),
    secondary: Color(0xFF6B6B64),
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFEFEEE8),
    onSecondaryContainer: Color(0xFF1B1B18),
    tertiary: Color(0xFF6B6B64),
    onTertiary: Colors.white,
    error: Color(0xFFB3504F),
    onError: Colors.white,
    errorContainer: Color(0xFFF6DEDC),
    onErrorContainer: Color(0xFF4A1515),
    surface: Color(0xFFFAF9F5),
    onSurface: Color(0xFF1B1B18),
    onSurfaceVariant: Color(0xFF6B6B64),
    outline: Color(0xFFDAD9D1),
    outlineVariant: Color(0xFFE6E5DD),
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Color(0xFFF2F1EB),
    surfaceContainer: Color(0xFFEEEDE6),
    surfaceContainerHigh: Color(0xFFE8E7DF),
    surfaceContainerHighest: Color(0xFFE0DFD6),
    inverseSurface: Color(0xFF2A2A27),
    onInverseSurface: Color(0xFFEDEDE8),
    inversePrimary: Color(0xFF7BC47F),
    surfaceTint: Colors.transparent,
  );
}

const _tabular = [FontFeature.tabularFigures()];

TextTheme _textTheme(TextTheme t, ColorScheme c) {
  TextStyle s(
    TextStyle? base,
    double size,
    FontWeight w, {
    Color? color,
    bool numbers = false,
  }) => (base ?? const TextStyle()).copyWith(
    fontSize: size,
    fontWeight: w,
    color: color ?? c.onSurface,
    fontFeatures: numbers ? _tabular : null,
  );
  return t.copyWith(
    displaySmall: s(t.displaySmall, 36, FontWeight.w600, numbers: true),
    headlineMedium: s(t.headlineMedium, 28, FontWeight.w600, numbers: true),
    titleLarge: s(t.titleLarge, 20, FontWeight.w600, numbers: true),
    titleMedium: s(t.titleMedium, 16, FontWeight.w600, numbers: true),
    titleSmall: s(t.titleSmall, 15, FontWeight.w600, numbers: true),
    bodyLarge: s(t.bodyLarge, 15, FontWeight.w400),
    bodyMedium: s(t.bodyMedium, 15, FontWeight.w400),
    bodySmall: s(
      t.bodySmall,
      13,
      FontWeight.w400,
      color: c.onSurfaceVariant,
      numbers: true,
    ),
    labelLarge: s(t.labelLarge, 14, FontWeight.w600, numbers: true),
    labelMedium: s(
      t.labelMedium,
      13,
      FontWeight.w500,
      color: c.onSurfaceVariant,
    ),
  );
}

ThemeData buildTheme(Brightness brightness) {
  final scheme = _scheme(brightness);
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    splashFactory: InkSparkle.splashFactory,
  );
  final accentSoft = scheme.primary.withValues(alpha: 0.16);
  final fieldEdge = brightness == Brightness.dark
      ? const Color(0xFF6E6E68)
      : const Color(0xFF8A897F);
  OutlineInputBorder fieldBorder(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        borderSide: BorderSide(color: color, width: width),
      );
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: _textTheme(base.textTheme, scheme),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.card),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 2,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      indicatorColor: accentSoft,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: s.contains(WidgetState.selected)
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide.none),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? accentSoft
              : scheme.surfaceContainerHigh,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      // A resting edge that is actually visible (3:1 against the page).
      border: fieldBorder(fieldEdge),
      enabledBorder: fieldBorder(fieldEdge),
      focusedBorder: fieldBorder(scheme.primary, width: 2),
      errorBorder: fieldBorder(scheme.error),
      focusedErrorBorder: fieldBorder(scheme.error, width: 2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: scheme.surfaceContainerLow,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.surfaceContainerHighest,
      contentTextStyle: TextStyle(color: scheme.onSurface),
      actionTextColor: scheme.primary,
      behavior: SnackBarBehavior.floating,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
    ),
    dividerTheme: DividerThemeData(color: scheme.outline, space: 1),
  );
}
