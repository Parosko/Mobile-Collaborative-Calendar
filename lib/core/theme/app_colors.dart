import 'package:flutter/material.dart';

// Ganti seedColor di sini kalau mau ubah warna utama seluruh app
class AppColors {
  AppColors._();

  static const Color seedColor = Colors.indigo;

  static final ColorScheme lightColorScheme = ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: Brightness.light,
  );

  // Warna indikator status
  static const Color success = Colors.green;
  static final Color successText = Colors.green.shade800;
  static const Color warning = Colors.orange;
  static final Color errorText = Colors.red.shade800;
}
