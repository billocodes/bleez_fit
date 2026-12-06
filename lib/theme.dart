import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  static const bg = Color(0xFFFFFFFF);
  static const card = Color(0xFFECF3FF);
  static const primary = Color(0xFF8FAEFB); // energetic orange - "fuel" theme
  static const protein = Color(0xFF98D1ED);
  static const carbs = Color(0xFFF2CA7B);
  static const fat = Color(0xFFEDB3FE);
  static const water = Color(0xFF48CAE4);
  static const sleep = Color(0xFF9D8DF1);
  static const good = Color(0xFF4ADE80);
  static const warn = Color(0xFFFBBF24);
}

ThemeData buildAppTheme() {
  final base = ThemeData.light(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: base.colorScheme.copyWith(
      primary: AppColors.primary,
      secondary: AppColors.protein,
      surface: AppColors.card,
    ),
    cardColor: AppColors.card,
    cardTheme: const CardThemeData(
      color: AppColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18))),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      elevation: 0,
      centerTitle: false,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.black,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textTheme: GoogleFonts.poppinsTextTheme(
      base.textTheme,
    ).apply(
      bodyColor: Colors.black,
      displayColor: Colors.black,
    ),
  );
}
