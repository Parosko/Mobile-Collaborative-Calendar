import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env_config.dart';

/// Service pusat untuk inisialisasi dan akses Supabase client.
class SupabaseService {
  SupabaseService._();

  static bool _isInitialized = false;

  static bool get isInitialized => _isInitialized;

  static SupabaseClient get client {
    if (!_isInitialized) {
      throw StateError(
        'Supabase belum diinisialisasi. Pastikan .env sudah diisi '
        'dan SupabaseService.initialize() sudah dipanggil.',
      );
    }
    return Supabase.instance.client;
  }

  /// Inisialisasi Supabase menggunakan nilai dari `.env`.
  /// Mengembalikan `true` jika berhasil, `false` jika `.env` masih placeholder.
  static Future<bool> initialize() async {
    if (_isInitialized) return true;
    if (!EnvConfig.isSupabaseConfigured) {
      return false;
    }

    await Supabase.initialize(
      url: EnvConfig.supabaseUrl,
      publishableKey: EnvConfig.supabaseKey,
    );
    _isInitialized = true;
    return true;
  }

  /// Tes koneksi ringan ke Supabase Auth/PostgREST untuk memastikan
  /// URL dan Anon Key valid serta server dapat dijangkau.
  static Future<SupabaseConnectionResult> testConnection({
    String sampleTable = 'profiles',
  }) async {
    if (!_isInitialized) {
      return const SupabaseConnectionResult(
        isConnected: false,
        message:
            'Supabase belum dikonfigurasi. Isi SUPABASE_URL dan SUPABASE_ANON_KEY di file .env terlebih dahulu.',
      );
    }

    try {
      // Query ringan (limit 1). Jika RLS aktif dan user belum login,
      // respons kosong [] tetap berarti koneksi ke Supabase berhasil.
      await client.from(sampleTable).select().limit(1);
      return SupabaseConnectionResult(
        isConnected: true,
        message: 'Terhubung ke Supabase (tabel "$sampleTable" dapat diakses).',
      );
    } on PostgrestException catch (e) {
      // Kode 42501 / PGRST301 berarti server merespons, hanya dibatasi RLS/auth.
      if (e.code == '42501' || e.code == 'PGRST301') {
        return SupabaseConnectionResult(
          isConnected: true,
          message:
              'Terhubung ke Supabase! Akses tabel "$sampleTable" dibatasi RLS (normal sebelum login).',
        );
      }
      return SupabaseConnectionResult(
        isConnected: false,
        message: 'Respons error dari Supabase (${e.code ?? '-'}): ${e.message}',
      );
    } catch (e) {
      return SupabaseConnectionResult(
        isConnected: false,
        message: 'Gagal terhubung ke Supabase: $e',
      );
    }
  }
}

class SupabaseConnectionResult {
  const SupabaseConnectionResult({
    required this.isConnected,
    required this.message,
  });

  final bool isConnected;
  final String message;
}
