import 'package:flutter/material.dart';

/// KAYAN look: navy structure, one blue action colour, IBM Plex Sans Arabic.
abstract final class Brand {
  static const Color navy = Color(0xFF203B60);
  static const Color navyDeep = Color(0xFF182D4B);
  static const Color primary = Color(0xFF1D5CD6);
  static const Color accent = Color(0xFF3B82E0);
  static const Color background = Color(0xFFF4F4F5);
  static const Color soft = Color(0xFFE9F0FD);
  static const Color amber = Color(0xFFF59E0B);
  static const Color green = Color(0xFF1B7F3B);
  static const Color danger = Color(0xFFC62828);
  static const Color mute = Color(0xFF6B7280);
  static const Color hair = Color(0xFFEEF1F5);
  static const Color textSecondary = Color(0xFF4B5563);
  static const String family = 'IBMPlexSansArabic';
}

ThemeData buildAssistantTheme() {
  final ColorScheme scheme = ColorScheme.fromSeed(seedColor: Brand.primary)
      .copyWith(
    primary: Brand.primary,
    onPrimary: Colors.white,
    secondary: Brand.accent,
    surface: Colors.white,
    error: Brand.danger,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Brand.family,
    scaffoldBackgroundColor: Brand.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.navy,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: Brand.family,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Brand.hair),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Color(0xFFF1F4F9),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        borderSide: BorderSide(color: Color(0xFFD7DEE8)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        borderSide: BorderSide(color: Color(0xFFD7DEE8)),
      ),
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(
          fontFamily: Brand.family,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(
          fontFamily: Brand.family,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    dividerColor: Brand.hair,
  );
}

Color statusColor(String status) {
  switch (status) {
    case 'busy':
      return Brand.amber;
    case 'meeting':
      return Brand.accent;
    case 'away':
      return Brand.mute;
    default:
      return Brand.green;
  }
}
