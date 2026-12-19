import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';

/// Shared visual language for every Patogh surface.
/// Deep navy surfaces, vivid orange/teal brand actions and restrained pastel
/// category cards follow the approved Android reference.
class PatoghTheme {
  // V28 restores the exact high-contrast brand palette visible in the
  // approved Android home-screen references (not the muted V27 redesign).
  static const background = Color(0xFF101226);
  static const surface = Color(0xFF191D39);
  static const surface2 = Color(0xFF24294C);
  static const surface3 = Color(0xFF2D325A);
  static const border = Color(0xFF39416F);

  static const orange = Color(0xFFFF6B35);
  static const teal = Color(0xFF19C4BA);
  static const blue = Color(0xFF39A7FF);
  static const purple = Color(0xFF7C4DFF);
  static const pink = Color(0xFFFF4081);
  static const yellow = Color(0xFFFFC43D);
  static const green = Color(0xFF5ED6A7);
  static const muted = Color(0xFFB9BDD0);
  static const text = Color(0xFFF4F5FA);
  static const subtleText = Color(0xFFAEB2C6);

  static Color accentForRole(UserRole role) => switch (role) {
        UserRole.participant => purple,
        UserRole.venue => teal,
        UserRole.coordinator => blue,
        UserRole.organizer => orange,
        UserRole.admin => yellow,
      };

  static Color tintForRole(UserRole role) => accentForRole(role).withAlpha(34);

  // The multicolor ring is part of the approved Android story treatment.
  static const brandGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [orange, pink, purple, teal],
  );

  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: orange,
      onPrimary: Colors.white,
      secondary: teal,
      onSecondary: Color(0xFF062C2A),
      tertiary: purple,
      surface: surface,
      onSurface: text,
      secondaryContainer: teal,
      onSecondaryContainer: Color(0xFF062C2A),
      primaryContainer: orange,
      onPrimaryContainer: Colors.white,
      tertiaryContainer: purple,
      onTertiaryContainer: Colors.white,
      error: Color(0xFFFFB4AB),
      onError: Color(0xFF3B0909),
    );
    final base = ThemeData.dark(useMaterial3: true);
    final textTheme = base.textTheme.apply(
      fontFamily: 'PatoghNoto',
      bodyColor: text,
      displayColor: text,
    );

    return base.copyWith(
      textTheme: textTheme,
      primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'PatoghNoto'),
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: scheme,
      visualDensity: VisualDensity.standard,
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'PatoghNoto', fontSize: 17, fontWeight: FontWeight.w700,
          color: text,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: border, width: .7),
        ),
      ),
      iconTheme: const IconThemeData(color: muted, size: 22),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: orange.withAlpha(42),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          fontFamily: 'PatoghNoto',
          color: states.contains(WidgetState.selected) ? orange : muted,
          fontSize: 10.5,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
        )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? orange : muted,
        )),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: surface3,
        contentTextStyle: TextStyle(fontFamily: 'PatoghNoto', color: text),
        behavior: SnackBarBehavior.floating,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface2,
        hintStyle: const TextStyle(color: subtleText, fontSize: 13),
        labelStyle: const TextStyle(color: muted, fontSize: 13),
        prefixIconColor: muted,
        suffixIconColor: muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(22),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(22),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(22),
          borderSide: const BorderSide(color: teal, width: 1.7),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: orange,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontFamily: 'PatoghNoto', fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          textStyle: const TextStyle(fontFamily: 'PatoghNoto', fontWeight: FontWeight.w600),
          side: const BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: orange,
          textStyle: const TextStyle(fontFamily: 'PatoghNoto', fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface2,
        selectedColor: orange.withAlpha(58),
        side: const BorderSide(color: border),
        labelStyle: const TextStyle(fontFamily: 'PatoghNoto', color: text, fontSize: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dividerColor: border,
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: teal),
      listTileTheme: const ListTileThemeData(iconColor: muted, textColor: text),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: border)),
        titleTextStyle: const TextStyle(fontFamily: 'PatoghNoto', color: text, fontSize: 17, fontWeight: FontWeight.w700),
        contentTextStyle: const TextStyle(fontFamily: 'PatoghNoto', color: muted, height: 1.6),
      ),
    );
  }
}
