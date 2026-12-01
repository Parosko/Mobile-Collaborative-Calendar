import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/cache_schema.dart';
import '../../../core/database/local_database.dart';
import '../../../core/database/supabase_service.dart';
import '../models/semester_folder.dart';

// CRUD folder semester (Supabase utama + cache SQLite lokal)
class SemesterFolderService {
  SemesterFolderService._();

  static final SemesterFolderService instance = SemesterFolderService._();

  static const String _columns =
      'id, user_id, name, sort_order, created_at, updated_at';

  SupabaseClient get _client => SupabaseService.client;

  String _requireUserId() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    return userId;
  }

  Future<List<SemesterFolder>> getCachedFolders() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return [];

    final rows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableSemesterFolders,
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'sort_order ASC, created_at ASC',
    );
    return rows
        .map((row) => SemesterFolder.fromMap(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<SemesterFolder>> fetchRemoteFolders() async {
    final userId = _requireUserId();

    final rows = await _client
        .from(CacheSchema.tableSemesterFolders)
        .select(_columns)
        .eq('user_id', userId)
        .order('sort_order', ascending: true)
        .order('created_at', ascending: true);

    final list = List<Map<String, dynamic>>.from(rows);
    await _replaceUserCache(userId, list);

    return list.map(SemesterFolder.fromMap).toList();
  }

  Future<SemesterFolder> createFolder({
    required String name,
    int sortOrder = 0,
  }) async {
    final userId = _requireUserId();
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Nama folder tidak boleh kosong.');
    }

    final row = await _client
        .from(CacheSchema.tableSemesterFolders)
        .insert({
          'user_id': userId,
          'name': trimmed,
          'sort_order': sortOrder,
        })
        .select(_columns)
        .single();

    final folder = SemesterFolder.fromMap(row);
    await _upsertCache(folder);
    return folder;
  }

  Future<SemesterFolder> renameFolder({
    required String folderId,
    required String newName,
  }) async {
    final userId = _requireUserId();
    final trimmed = newName.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Nama folder tidak boleh kosong.');
    }

    final row = await _client
        .from(CacheSchema.tableSemesterFolders)
        .update({
          'name': trimmed,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', folderId)
        .eq('user_id', userId)
        .select(_columns)
        .single();

    final folder = SemesterFolder.fromMap(row);
    await _upsertCache(folder);
    return folder;
  }

  Future<void> deleteFolder(String folderId) async {
    final userId = _requireUserId();

    await _client
        .from(CacheSchema.tableSemesterFolders)
        .delete()
        .eq('id', folderId)
        .eq('user_id', userId);

    try {
      final db = await LocalDatabase.instance.database;
      await db.delete(
        CacheSchema.tableSemesterFolders,
        where: 'id = ? AND user_id = ?',
        whereArgs: [folderId, userId],
      );
    } catch (_) {
      // Abaikan error cache lokal agar tidak ganggu flow utama
    }
  }

  Future<void> _replaceUserCache(
    String userId,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      await LocalDatabase.instance.replaceRows(
        CacheSchema.tableSemesterFolders,
        rows,
        where: 'user_id = ?',
        whereArgs: [userId],
        cacheKey: 'semester_folders_$userId',
        userId: userId,
      );
    } catch (_) {
      // Abaikan error cache lokal
    }
  }

  Future<void> _upsertCache(SemesterFolder folder) async {
    try {
      await LocalDatabase.instance.upsertRows(
        CacheSchema.tableSemesterFolders,
        [folder.toDbMap()],
      );
    } catch (_) {
      // Abaikan error cache lokal
    }
  }
}
