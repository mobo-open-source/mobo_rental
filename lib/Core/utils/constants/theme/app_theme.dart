import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// The app's light and dark themes.
class AppTheme {
  static const Color primaryColor = Color(0xFFC03355);
  static const Color secondaryColor = Color(0xFFF7F7F7);

  /// Dark theme surfaces, as the Mobo billing app defines them: a blue-black
  /// page, a neutral card/dialog surface and a slightly lighter popup menu.
  static const Color darkScaffold = Color(0xFF181A20);
  static const Color darkSurface = Color(0xFF1E1E1E);
  static const Color darkPopupSurface = Color(0xFF2C2C2E);

  // Define a custom TextTheme using Manrope font for all text styles
  static TextTheme _buildTextTheme(TextTheme base) {
    return base.copyWith(
      // Display styles
      displayLarge: GoogleFonts.manrope(textStyle: base.displayLarge),
      displayMedium: GoogleFonts.manrope(textStyle: base.displayMedium),
      displaySmall: GoogleFonts.manrope(textStyle: base.displaySmall),

      // Headline styles
      headlineLarge: GoogleFonts.manrope(textStyle: base.headlineLarge),
      headlineMedium: GoogleFonts.manrope(textStyle: base.headlineMedium),
      headlineSmall: GoogleFonts.manrope(textStyle: base.headlineSmall),

      // Title styles
      titleLarge: GoogleFonts.manrope(textStyle: base.titleLarge),
      titleMedium: GoogleFonts.manrope(textStyle: base.titleMedium),
      titleSmall: GoogleFonts.manrope(textStyle: base.titleSmall),

      // Body text styles
      bodyLarge: GoogleFonts.manrope(textStyle: base.bodyLarge),
      bodyMedium: GoogleFonts.manrope(textStyle: base.bodyMedium),
      bodySmall: GoogleFonts.manrope(textStyle: base.bodySmall),

      // Label styles
      labelLarge: GoogleFonts.manrope(textStyle: base.labelLarge),
      labelMedium: GoogleFonts.manrope(textStyle: base.labelMedium),
      labelSmall: GoogleFonts.manrope(textStyle: base.labelSmall),
    );
  }

  static ThemeData lightTheme = ThemeData(
    brightness: Brightness.light,
    primaryColor: primaryColor,
    fontFamily: GoogleFonts.manrope().fontFamily,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.light,
      primary: primaryColor,
      secondary: secondaryColor,
    ),
    scaffoldBackgroundColor: secondaryColor,
    appBarTheme: AppBarTheme(
      surfaceTintColor: Colors.transparent,
      backgroundColor: secondaryColor,
      foregroundColor: Colors.black,
      elevation: 0,
      titleTextStyle: GoogleFonts.manrope(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: Colors.black,
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(style: _filledButtonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(style: _outlinedButtonStyle),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: primaryColor, width: 2),
      ),
    ),
    primaryTextTheme: _buildTextTheme(TextTheme()),
    textTheme: _buildTextTheme(TextTheme()),
  );

  static ThemeData darkTheme = ThemeData(
    brightness: Brightness.dark,
    primaryColor: primaryColor,
    fontFamily: GoogleFonts.manrope().fontFamily,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.dark,
      primary: primaryColor,
      secondary: secondaryColor,
      surface: darkSurface,
      onSurface: Colors.white,
    ),
    scaffoldBackgroundColor: darkScaffold,
    popupMenuTheme: PopupMenuThemeData(
      color: darkPopupSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: darkSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
    ),
    appBarTheme: AppBarTheme(
      surfaceTintColor: Colors.transparent,
      backgroundColor: darkScaffold,
      foregroundColor: Colors.white,
      elevation: 0,
      titleTextStyle: GoogleFonts.manrope(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(style: _filledButtonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(style: _outlinedButtonStyle),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: primaryColor, width: 2),
      ),
    ),
    textTheme: _buildTextTheme(TextTheme()),
  );

  /// The app's two button shapes, shared by the themes so that every
  /// ElevatedButton and OutlinedButton matches without its call site saying so.
  ///
  /// Kept here rather than in `MoboButton` because a ThemeData is built without
  /// a BuildContext, and these have to apply to the buttons that were written
  /// before the component existed.
  static const double _buttonRadius = 12;
  static const double _buttonHeight = 50;

  static final ButtonStyle _filledButtonStyle = ElevatedButton.styleFrom(
    backgroundColor: primaryColor,
    foregroundColor: Colors.white,
    disabledBackgroundColor: primaryColor.withValues(alpha: 0.4),
    disabledForegroundColor: Colors.white70,
    // Depth in this app comes from the design system's shadows, and every
    // Material in it sits flat.
    elevation: 0,
    shadowColor: Colors.transparent,
    minimumSize: const Size(0, _buttonHeight),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    textStyle: GoogleFonts.manrope(fontSize: 15, fontWeight: FontWeight.w600),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_buttonRadius),
    ),
  );

  static final ButtonStyle _outlinedButtonStyle = OutlinedButton.styleFrom(
    foregroundColor: primaryColor,
    disabledForegroundColor: primaryColor.withValues(alpha: 0.4),
    backgroundColor: Colors.transparent,
    minimumSize: const Size(0, _buttonHeight),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    side: const BorderSide(color: primaryColor, width: 1.5),
    textStyle: GoogleFonts.manrope(fontSize: 15, fontWeight: FontWeight.w600),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_buttonRadius),
    ),
  );
}
