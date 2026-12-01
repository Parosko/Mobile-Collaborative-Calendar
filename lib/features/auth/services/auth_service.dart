import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/cache_schema.dart';
import '../../../core/database/local_database.dart';
import '../../../core/database/supabase_service.dart';
import '../models/user_profile.dart';

/// Hasil operasi autentikasi (register / login).
class AuthActionResult {
  const AuthActionResult({
    required this.requiresEmailConfirmation,
    this.message,
  });

  final bool requiresEmailConfirmation;
  final String? message;
}

/// Service autentikasi pengguna menggunakan Supabase Auth
/// serta sinkronisasi tabel `public.profiles` dan cache SQLite lokal.
class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  static const String _profileCacheKeyPrefix = 'profile_';

  SupabaseClient get _client => SupabaseService.client;

  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  Session? get currentSession => _client.auth.currentSession;

  User? get currentUser => _client.auth.currentUser;

  /// Mendaftarkan akun baru dengan email, password, dan display_name (username).
  Future<AuthActionResult> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final trimmedEmail = email.trim();
    final trimmedName = displayName.trim();

    try {
      final response = await _client.auth.signUp(
        email: trimmedEmail,
        password: password,
        data: {
          'display_name': trimmedName,
        },
      );

      final user = response.user;
      final session = response.session;

      // Jika email confirmation nonaktif, session langsung tersedia.
      // Pastikan baris di tabel `profiles` tersimpan dan dicache ke SQLite.
      if (user != null && session != null) {
        await _ensureProfileSynced(
          user: user,
          preferredDisplayName: trimmedName,
        );
        return const AuthActionResult(
          requiresEmailConfirmation: false,
          message: 'Registrasi berhasil!',
        );
      }

      // Jika email confirmation aktif di Supabase, session akan null sampai user verifikasi email.
      return const AuthActionResult(
        requiresEmailConfirmation: true,
        message:
            'Registrasi berhasil! Silakan cek email kamu untuk verifikasi akun sebelum login.',
      );
    } on AuthException catch (e) {
      throw AuthFailure(_mapAuthErrorMessage(e));
    } catch (e) {
      throw AuthFailure('Gagal mendaftar: $e');
    }
  }

  /// Login dengan email dan password.
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();

    try {
      final response = await _client.auth.signInWithPassword(
        email: trimmedEmail,
        password: password,
      );

      final user = response.user;
      if (user != null) {
        final metadataName = (user.userMetadata?['display_name'] as String?) ?? '';
        await _ensureProfileSynced(
          user: user,
          preferredDisplayName: metadataName,
        );
      }
    } on AuthException catch (e) {
      throw AuthFailure(_mapAuthErrorMessage(e));
    } catch (e) {
      throw AuthFailure('Gagal login: $e');
    }
  }

  /// Logout dari Supabase Auth dan bersihkan seluruh cache SQLite lokal.
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } finally {
      await LocalDatabase.instance.clearAllCache();
    }
  }

  /// Baca profil pengguna dari cache SQLite lokal (jika tersedia).
  Future<UserProfile?> getCachedProfile() async {
    final user = currentUser;
    if (user == null) return null;

    final rows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableProfiles,
      where: 'id = ?',
      whereArgs: [user.id],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    return UserProfile.fromMap(
      Map<String, dynamic>.from(rows.first),
      email: user.email,
    );
  }

  /// Ambil profil terbaru dari Supabase `public.profiles` lalu perbarui cache SQLite.
  Future<UserProfile?> fetchRemoteProfile() async {
    final user = currentUser;
    if (user == null) return null;

    final row = await _client
        .from('profiles')
        .select('id, display_name, avatar_url, created_at, updated_at')
        .eq('id', user.id)
        .maybeSingle();

    if (row == null) {
      final metadataName = (user.userMetadata?['display_name'] as String?) ?? '';
      return _ensureProfileSynced(
        user: user,
        preferredDisplayName: metadataName,
      );
    }

    final profile = UserProfile.fromMap(row, email: user.email);
    await _saveProfileToCache(profile);
    return profile;
  }

  /// Memastikan baris `public.profiles` untuk user saat ini ada dan memiliki `display_name`.
  Future<UserProfile?> _ensureProfileSynced({
    required User user,
    required String preferredDisplayName,
  }) async {
    try {
      final existing = await _client
          .from('profiles')
          .select('id, display_name, avatar_url, created_at, updated_at')
          .eq('id', user.id)
          .maybeSingle();

      if (existing != null) {
        final currentName = (existing['display_name'] as String?)?.trim() ?? '';
        if (currentName.isEmpty && preferredDisplayName.trim().isNotEmpty) {
          final updated = await _client
              .from('profiles')
              .update({
                'display_name': preferredDisplayName.trim(),
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', user.id)
              .select('id, display_name, avatar_url, created_at, updated_at')
              .single();
          final profile = UserProfile.fromMap(updated, email: user.email);
          await _saveProfileToCache(profile);
          return profile;
        }

        final profile = UserProfile.fromMap(existing, email: user.email);
        await _saveProfileToCache(profile);
        return profile;
      }

      // Jika belum ada baris (misal belum ada trigger auth.users -> profiles), buat via upsert.
      final fallbackName = preferredDisplayName.trim().isNotEmpty
          ? preferredDisplayName.trim()
          : (user.email?.split('@').first ?? '');

      final inserted = await _client
          .from('profiles')
          .upsert({
            'id': user.id,
            'display_name': fallbackName,
          })
          .select('id, display_name, avatar_url, created_at, updated_at')
          .single();

      final profile = UserProfile.fromMap(inserted, email: user.email);
      await _saveProfileToCache(profile);
      return profile;
    } catch (_) {
      // Jangan menggagalkan login/register jika sinkronisasi profil sementara terganggu
      // (misal RLS insert belum dibuka atau jaringan lambat); profil bisa diambil ulang di landing page.
      return null;
    }
  }

  Future<void> _saveProfileToCache(UserProfile profile) async {
    try {
      await LocalDatabase.instance.replaceRows(
        CacheSchema.tableProfiles,
        [profile.toDbMap()],
        where: 'id = ?',
        whereArgs: [profile.id],
        cacheKey: '$_profileCacheKeyPrefix${profile.id}',
        userId: profile.id,
      );
    } catch (_) {
      // Abaikan error cache lokal agar tidak memblokir alur utama.
    }
  }

  String _mapAuthErrorMessage(AuthException error) {
    final msg = error.message.toLowerCase();
    if (msg.contains('invalid login credentials')) {
      return 'Email atau password salah.';
    }
    if (msg.contains('email not confirmed')) {
      return 'Email belum dikonfirmasi. Silakan cek kotak masuk email kamu.';
    }
    if (msg.contains('user already registered') ||
        msg.contains('already been registered')) {
      return 'Email ini sudah terdaftar. Silakan login.';
    }
    if (msg.contains('password should be at least')) {
      return 'Password terlalu pendek (minimal 6 karakter).';
    }
    if (msg.contains('unable to validate email address') ||
        msg.contains('invalid format')) {
      return 'Format email tidak valid.';
    }
    if (msg.contains('rate limit')) {
      return 'Terlalu banyak percobaan. Silakan tunggu beberapa saat lalu coba lagi.';
    }
    return error.message;
  }
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}
