import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_typography.dart';

// Theme utama app (warna + font)
class AppTheme {
  AppTheme._();

  static ThemeData get light {
    final base = ThemeData(
      colorScheme: AppColors.lightColorScheme,
      fontFamily: AppTypography.fontFamily,
      useMaterial3: true,
    );

    return base.copyWith(
      textTheme: AppTypography.textTheme(base.textTheme),
      primaryTextTheme: AppTypography.textTheme(base.primaryTextTheme),
    );
  }
}
