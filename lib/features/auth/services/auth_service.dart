import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/cache_schema.dart';
import '../../../core/database/local_database.dart';
import '../../../core/database/supabase_service.dart';
import '../../attendance/services/attendance_reminder_service.dart';
import '../../notifications/services/event_reminder_service.dart';
import '../models/user_profile.dart';

class AuthActionResult {
  const AuthActionResult({
    required this.requiresEmailConfirmation,
    this.message,
  });

  final bool requiresEmailConfirmation;
  final String? message;
}

class AvatarUploadResult {
  const AvatarUploadResult({required this.profile, this.cleanupWarning});

  final UserProfile profile;
  final String? cleanupWarning;
}

// Handle Supabase Auth + sync ke tabel profiles & cache SQLite
class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  static const String _profileCacheKeyPrefix = 'profile_';
  static const String _avatarBucket = 'avatars';

  SupabaseClient get _client => SupabaseService.client;

  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  Session? get currentSession => _client.auth.currentSession;

  User? get currentUser => _client.auth.currentUser;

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
        data: {'display_name': trimmedName},
      );

      final user = response.user;
      final session = response.session;

      // Sync profiles langsung jika session sudah aktif (email confirm OFF)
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

      // Session null sampai user verifikasi email (kalau email confirm ON)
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

  Future<void> signIn({required String email, required String password}) async {
    final trimmedEmail = email.trim();

    try {
      final response = await _client.auth.signInWithPassword(
        email: trimmedEmail,
        password: password,
      );

      final user = response.user;
      if (user != null) {
        final metadataName =
            (user.userMetadata?['display_name'] as String?) ?? '';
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

  // Logout & bersihkan cache lokal biar data akun lama tidak nyangkut
  Future<void> signOut() async {
    final reminderErrors = <Object>[];
    try {
      await AttendanceReminderService.instance.cancelAll();
    } catch (error) {
      reminderErrors.add(error);
    }
    try {
      await EventReminderService.instance.cancelAll();
    } catch (error) {
      reminderErrors.add(error);
    }

    try {
      await _client.auth.signOut();
    } finally {
      await LocalDatabase.instance.clearAllCache();
    }
    if (reminderErrors.isNotEmpty) {
      throw StateError(
        'Sesi berhasil diakhiri, tetapi sebagian pengingat lokal gagal '
        'dibersihkan: ${reminderErrors.join('; ')}',
      );
    }
  }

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

  Future<UserProfile?> fetchRemoteProfile() async {
    final user = currentUser;
    if (user == null) return null;

    final row = await _client
        .from('profiles')
        .select('id, display_name, avatar_url, created_at, updated_at')
        .eq('id', user.id)
        .maybeSingle();

    if (row == null) {
      final metadataName =
          (user.userMetadata?['display_name'] as String?) ?? '';
      return _ensureProfileSynced(
        user: user,
        preferredDisplayName: metadataName,
      );
    }

    final profile = UserProfile.fromMap(row, email: user.email);
    await _saveProfileToCache(profile);
    return profile;
  }

  Future<String?> createAvatarSignedUrl(String? avatarPath) async {
    final path = avatarPath?.trim();
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) return path;

    return _client.storage.from(_avatarBucket).createSignedUrl(path, 3600);
  }

  Future<UserProfile> updateDisplayName(String displayName) async {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Username wajib diisi.');
    }
    if (trimmed.length < 3) {
      throw ArgumentError('Username minimal 3 karakter.');
    }

    final user = currentUser;
    if (user == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }

    final row = await _client
        .from('profiles')
        .update({
          'display_name': trimmed,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', user.id)
        .select('id, display_name, avatar_url, created_at, updated_at')
        .single();

    try {
      await _client.auth.updateUser(
        UserAttributes(data: {'display_name': trimmed}),
      );
    } catch (_) {
      // Abaikan kegagalan sinkronisasi metadata auth jika tabel profiles sudah tersimpan.
    }

    final profile = UserProfile.fromMap(row, email: user.email);
    await _saveProfileToCache(profile);
    return profile;
  }

  Future<AvatarUploadResult> uploadAvatar(Uint8List imageBytes) async {
    final user = currentUser;
    if (user == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    if (imageBytes.isEmpty || imageBytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('Ukuran foto harus lebih kecil dari 5 MB.');
    }

    final previousRow = await _client
        .from('profiles')
        .select('avatar_url')
        .eq('id', user.id)
        .maybeSingle();
    final previousAvatarPath = previousRow?['avatar_url'] as String?;
    final avatarPath =
        '${user.id}/${DateTime.now().microsecondsSinceEpoch}.jpg';
    final avatarStorage = _client.storage.from(_avatarBucket);
    await avatarStorage.uploadBinary(
      avatarPath,
      imageBytes,
      fileOptions: const FileOptions(
        cacheControl: '3600',
        upsert: false,
        contentType: 'image/jpeg',
      ),
    );

    late final Map<String, dynamic> row;
    try {
      row = await _client
          .from('profiles')
          .update({
            'avatar_url': avatarPath,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', user.id)
          .select('id, display_name, avatar_url, created_at, updated_at')
          .single();
    } catch (error) {
      try {
        await avatarStorage.remove([avatarPath]);
      } catch (cleanupError) {
        throw StateError(
          'Gagal menyimpan foto profil: $error. Pembersihan file sementara '
          'juga gagal: $cleanupError',
        );
      }
      rethrow;
    }

    final profile = UserProfile.fromMap(row, email: user.email);
    await _saveProfileToCache(profile);

    String? cleanupWarning;
    if (previousAvatarPath != null &&
        previousAvatarPath.isNotEmpty &&
        !previousAvatarPath.startsWith('http://') &&
        !previousAvatarPath.startsWith('https://')) {
      try {
        await avatarStorage.remove([previousAvatarPath]);
      } catch (error) {
        cleanupWarning = 'Foto lama belum dapat dihapus: $error';
      }
    }
    return AvatarUploadResult(profile: profile, cleanupWarning: cleanupWarning);
  }

  // Pastikan row profiles ada dan display_name terisi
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

      // Fallback upsert kalau trigger profiles di Supabase belum ada
      final fallbackName = preferredDisplayName.trim().isNotEmpty
          ? preferredDisplayName.trim()
          : (user.email?.split('@').first ?? '');

      final inserted = await _client
          .from('profiles')
          .upsert({'id': user.id, 'display_name': fallbackName})
          .select('id, display_name, avatar_url, created_at, updated_at')
          .single();

      final profile = UserProfile.fromMap(inserted, email: user.email);
      await _saveProfileToCache(profile);
      return profile;
    } catch (_) {
      // Jangan blokir login/register kalau sync profiles gagal; nanti diambil ulang di landing page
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
      // Abaikan error cache biar tidak ganggu flow utama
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
