import 'package:flutter/material.dart';

class CareBookColors {
  static const Color primary = Color(0xFF5B3FE6);
  static const Color primaryDark = Color(0xFF4338CA);
  static const Color primarySoft = Color(0xFFEEF2FF);
  static const Color scaffold = Color(0xFFF7F8FC);
  static const Color card = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5E7EB);
  static const Color textPrimary = Color(0xFF1E1B4B);
  static const Color textMuted = Color(0xFF6B7280);

  static const Color bookedBlue = Color(0xFF2563EB);
  static const Color bookedSoft = Color(0xFFDBEAFE);
  static const Color confirmedGreen = Color(0xFF16A34A);
  static const Color confirmedSoft = Color(0xFFDCFCE7);
  static const Color completedIndigo = Color(0xFF4F46E5);
  static const Color completedSoft = Color(0xFFE0E7FF);
  static const Color cancelledRed = Color(0xFFDC2626);
  static const Color cancelledSoft = Color(0xFFFEE2E2);
}

ThemeData buildCareBookTheme() {
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: CareBookColors.primary,
      primary: CareBookColors.primary,
      surface: CareBookColors.card,
    ),
    scaffoldBackgroundColor: CareBookColors.scaffold,
    appBarTheme: const AppBarTheme(
      backgroundColor: CareBookColors.primary,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: CareBookColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: CareBookColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: CareBookColors.primary, width: 1.5),
      ),
    ),
  );
}
