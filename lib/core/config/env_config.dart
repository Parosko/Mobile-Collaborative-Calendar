import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Mengelola konfigurasi environment dari file `.env`.
class EnvConfig {
  EnvConfig._();

  static const String _placeholderUrl = 'YOUR_PROJECT_REF';
  static const String _placeholderKey = 'YOUR_SUPABASE_ANON_OR_PUBLISHABLE_KEY';

  static String get supabaseUrl => dotenv.env['SUPABASE_URL']?.trim() ?? '';

  /// Mendukung `SUPABASE_PUBLISHABLE_KEY` maupun `SUPABASE_ANON_KEY`.
  static String get supabaseKey =>
      (dotenv.env['SUPABASE_PUBLISHABLE_KEY'] ??
              dotenv.env['SUPABASE_ANON_KEY'] ??
              '')
          .trim();

  /// Bernilai true jika `.env` sudah diisi dengan URL & key Supabase asli.
  static bool get isSupabaseConfigured {
    if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
      return false;
    }
    if (supabaseUrl.contains(_placeholderUrl) ||
        supabaseKey.contains(_placeholderKey)) {
      return false;
    }
    final uri = Uri.tryParse(supabaseUrl);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  static Future<void> load() async {
    await dotenv.load(fileName: '.env');
  }
}
