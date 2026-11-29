
import 'package:flutter/material.dart';
import 'app_colors.dart';

abstract final class AppTheme {
  static ThemeData get light {
    final scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.lightPrimaryBlue,
      onPrimary: Colors.white,
      secondary: AppColors.lightLemonAccent,
      onSecondary: AppColors.lightOnLemonAccent,
      error: const Color(0xFFB3261E),
      onError: Colors.white,
      surface: AppColors.lightAppBackground,
      onSurface: AppColors.lightMainText,
      outline: AppColors.lightOutline,
    );

    return _build(
      scheme,
      AppColors.lightAppBackground,
      AppColors.lightSecondarySurface,
      AppColors.lightMainText,
      AppColors.lightSecondaryText,
      AppColors.lightOutline,
      AppColors.lightPrimaryContainer,
      AppColors.lightOnPrimaryContainer,
    );
  }

  static ThemeData get dark {
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.darkPrimaryBlue,
      onPrimary: AppColors.darkBlueCardForeground,
      secondary: AppColors.darkLemonAccent,
      onSecondary: AppColors.darkLemonContainer,
      error: const Color(0xFFFFB4AB),
      onError: const Color(0xFF690005),
      surface: AppColors.darkSecondarySurface,
      onSurface: AppColors.darkMainText,
      outline: AppColors.darkOutline,
    );

    return _build(
      scheme,
      AppColors.darkAppBackground,
      AppColors.darkSecondarySurface,
      AppColors.darkMainText,
      AppColors.darkSecondaryText,
      AppColors.darkOutline,
      AppColors.darkPrimaryContainer,
      AppColors.darkOnPrimaryContainer,
    );
  }

  static ThemeData _build(
    ColorScheme scheme,
    Color background,
    Color surface,
    Color text,
    Color secondaryText,
    Color outline,
    Color primaryContainer,
    Color onPrimaryContainer,
  ) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,

      // Default typography: Roboto
      fontFamily: 'Roboto',

      // App bar titles: Gochi Hand
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'GochiHand',
          fontSize: 24,
          color: text,
        ),
      ),

      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: outline.withValues(alpha: .7),
          ),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: outline),
        ),
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: primaryContainer,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontFamily: 'Roboto',
            color: text,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      textTheme: ThemeData(
        brightness: scheme.brightness,
      ).textTheme.apply(
        fontFamily: 'Roboto',
        bodyColor: text,
        displayColor: text,
      ),

      dividerColor: outline,

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: scheme.onInverseSurface,
        ),
      ),
    );
  }
}
