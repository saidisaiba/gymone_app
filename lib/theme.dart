import 'package:flutter/material.dart';

/// Brand colours, matched to the CrossFit 1000 Hills website (crossfit1000hills.com):
/// deep forest-green background, sage-green accent, soft grey-green text.
/// The web app uses the same values (calendar/includes/layout.php `:root`).
class AppColors {
  /// Sage green for text, icons, highlights and outlines (website link / hover colour).
  static const brand = Color(0xFF5A916C);

  /// Sage green for filled buttons and selected states (website button colour). White text on it.
  static const brandStrong = Color(0xFF477656);

  /// Text/icons on [brandStrong] or [brand] fills.
  static const onBrand = Colors.white;

  static const background = Color(0xFF141C18);
  static const surface = Color(0xFF1A231E);
  static const surfaceHigh = Color(0xFF22302A);
  static const border = Color(0xFF2A382F);
  static const textMuted = Color(0xFFAEBBB3);
  static const danger = Color(0xFFEB5757);
  static const water = Color(0xFF38BDF8);
  static const streak = Color(0xFFF59E0B);
}

ThemeData buildAppTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.brandStrong,
      onPrimary: AppColors.onBrand,
      secondary: AppColors.brand,
      onSecondary: AppColors.onBrand,
      surface: AppColors.surface,
      outline: AppColors.border,
      error: AppColors.danger,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF111814), // website header
      foregroundColor: Colors.white,
      elevation: 0,
      titleTextStyle: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 0.3),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: AppColors.surface),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.brandStrong,
        foregroundColor: AppColors.onBrand,
        textStyle: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)), // pill buttons like the website
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(backgroundColor: AppColors.brandStrong, foregroundColor: AppColors.onBrand),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.brandStrong,
      foregroundColor: AppColors.onBrand,
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.brand)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: AppColors.brand, side: const BorderSide(color: AppColors.border)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brandStrong : null),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.onBrand : AppColors.textMuted),
      ),
    ),
    tabBarTheme: const TabBarThemeData(indicatorColor: AppColors.brand, labelColor: AppColors.brand, unselectedLabelColor: AppColors.textMuted),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.brand),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF111814),
      labelStyle: const TextStyle(color: AppColors.textMuted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.brand)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Standard card container used on most screens (website card: dark surface, thin green-grey border).
BoxDecoration cardDecoration({double borderOpacity = 0.3, Color? border}) => BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: border != null
            ? border.withValues(alpha: borderOpacity)
            // Low opacity -> the website's neutral border; higher -> a sage highlight.
            : (borderOpacity <= 0.3 ? AppColors.border : AppColors.brand.withValues(alpha: borderOpacity)),
      ),
    );

void showMessage(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text, style: const TextStyle(color: Colors.white)),
    backgroundColor: error ? AppColors.danger : AppColors.brandStrong,
  ));
}
