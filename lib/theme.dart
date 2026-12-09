import 'package:material_ui/material_ui.dart';

/// One colour per macro, used the same way on every screen (bars, dots,
/// totals) so a colour always means the same nutrient. Mid-tones that stay
/// readable on both the light and the dark surfaces.
class MacroColors {
  static const protein = Color(0xFF3F7CD9);
  static const carbs = Color(0xFFE59A1F);
  static const fat = Color(0xFFD9577A);

  /// Sync problems are a warning, not an error: one tap fixes them.
  static const warning = Color(0xFFB26A00);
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

const _seed = Color(0xFF1F9D8A);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: text.copyWith(
      displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w700),
      headlineMedium: text.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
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
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
      ),
    ),
  );
}
