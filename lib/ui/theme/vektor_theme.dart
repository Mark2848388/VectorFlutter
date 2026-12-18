// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class VektorColors {
  static const bg = Color(0xFF262624);
  static const panel = Color(0xFF1F1F1D);
  static const card = Color(0xFF30302E);
  static const userBubble = Color(0xFF3A3935);
  static const text = Color(0xFFECE9E1);
  static const muted = Color(0xFF9A968B);
  static const accent = Color(0xFFD97757);
  static const border = Color(0xFF403F3A);
  static const ok = Color(0xFF7FB37F);
  static const error = Color(0xFFE57373);
}

ThemeData buildVektorTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: VektorColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: VektorColors.accent,
      surface: VektorColors.panel,
      onSurface: VektorColors.text,
      secondary: VektorColors.muted,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: VektorColors.bg,
      foregroundColor: VektorColors.text,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'serif',
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: VektorColors.text,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: VektorColors.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      hintStyle: const TextStyle(color: VektorColors.muted),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: VektorColors.accent,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    drawerTheme: const DrawerThemeData(
      backgroundColor: VektorColors.panel,
    ),
  );
}
