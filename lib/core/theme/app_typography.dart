import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// Ganti fontFamilyName di sini kalau mau ubah font seluruh app
class AppTypography {
  AppTypography._();

  static const String fontFamilyName = 'Poppins';

  static String? get fontFamily => GoogleFonts.getFont(fontFamilyName).fontFamily;

  static TextTheme textTheme(TextTheme base) {
    return GoogleFonts.getTextTheme(fontFamilyName, base);
  }
}
