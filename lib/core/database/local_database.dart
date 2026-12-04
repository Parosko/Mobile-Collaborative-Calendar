import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'cache_schema.dart';

/// Pengelola koneksi SQLite lokal (singleton) untuk cache aplikasi.
class LocalDatabase {
  LocalDatabase._();

  static final LocalDatabase instance = LocalDatabase._();

  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null && existing.isOpen) {
      return existing;
    }
    _database = await _openDatabase();
    return _database!;
  }

  Future<String> getDatabasePath() async {
    final dbDir = await getDatabasesPath();
    return p.join(dbDir, CacheSchema.databaseName);
  }

  Future<Database> _openDatabase() async {
    final dbPath = await getDatabasePath();
    return openDatabase(
      dbPath,
      version: CacheSchema.databaseVersion,
      onCreate: (db, version) async {
        final batch = db.batch();
        for (final statement in CacheSchema.allCreateStatements) {
          batch.execute(statement);
        }
        await batch.commit(noResult: true);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          final batch = db.batch();
          for (final statement in [
            ...CacheSchema.domainTableStatements,
            ...CacheSchema.indexStatements,
          ]) {
            batch.execute(statement);
          }
          await batch.commit(noResult: true);
        }
        if (oldVersion >= 2 && oldVersion < 3) {
          await db.execute(
            "ALTER TABLE ${CacheSchema.tableSchedules} "
            "ADD COLUMN days_of_week TEXT NOT NULL DEFAULT '[]'",
          );
          await db.execute(
            'ALTER TABLE ${CacheSchema.tableSchedules} '
            'ADD COLUMN is_recurring INTEGER NOT NULL DEFAULT 1',
          );
        }
        if (oldVersion >= 2 && oldVersion < 4) {
          await db.execute(
            "ALTER TABLE ${CacheSchema.tableSchedules} "
            "ADD COLUMN day_times TEXT NOT NULL DEFAULT '[]'",
          );
        }
        if (oldVersion >= 2 && oldVersion < 5) {
          await db.execute(
            'ALTER TABLE ${CacheSchema.tableSchedules} '
            'ADD COLUMN is_private INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE ${CacheSchema.tableTasks} '
            'ADD COLUMN is_private INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion >= 2 && oldVersion < 6) {
          await db.execute(
            'ALTER TABLE ${CacheSchema.tableCourseSettings} '
            'ADD COLUMN schedule_id TEXT',
          );
          await db.execute(
            'ALTER TABLE ${CacheSchema.tableCourseSettings} '
            'ADD COLUMN attendance_enabled INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_course_settings_user_schedule '
            'ON ${CacheSchema.tableCourseSettings} (user_id, schedule_id)',
          );
          await db.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_attendance_setting_date '
            'ON ${CacheSchema.tableAttendance} (course_setting_id, class_date)',
          );
        }
        if (oldVersion < 7) {
          if (oldVersion >= 2) {
            await db.execute(
              'ALTER TABLE ${CacheSchema.tableScheduleChanges} '
              'ADD COLUMN new_title TEXT',
            );
            await db.execute(
              'ALTER TABLE ${CacheSchema.tableScheduleChanges} '
              'ADD COLUMN new_description TEXT',
            );
          }
          await db.execute(
            CacheSchema.domainTableStatements.firstWhere(
              (statement) => statement.contains(
                'CREATE TABLE IF NOT EXISTS ${CacheSchema.tableScheduleRevisions}',
              ),
            ),
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_schedule_revisions_schedule '
            'ON ${CacheSchema.tableScheduleRevisions} (schedule_id, effective_from)',
          );
        }
        if (oldVersion < 8 && oldVersion >= 2) {
          await db.execute(
            'ALTER TABLE ${CacheSchema.tableScheduleChanges} '
            'ADD COLUMN is_private INTEGER NOT NULL DEFAULT 0',
          );
        }
      },
    );
  }

  /// Konversi nilai Map dari Supabase agar kompatibel dengan tipe SQLite
  /// (misalnya `bool` -> `1` / `0`, `DateTime` -> ISO-8601 String).
  static Map<String, Object?> normalizeRowForSqlite(Map<String, dynamic> row) {
    return row.map((key, value) {
      if (value is bool) {
        return MapEntry(key, value ? 1 : 0);
      }
      if (value is DateTime) {
        return MapEntry(key, value.toUtc().toIso8601String());
      }
      if (value is List) {
        return MapEntry(key, jsonEncode(value));
      }
      return MapEntry(key, value as Object?);
    });
  }

  /// Simpan atau perbarui sekumpulan baris (upsert) ke tabel cache lokal.
  Future<void> upsertRows(String table, List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final row in rows) {
        batch.insert(
          table,
          normalizeRowForSqlite(row),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  /// Ganti seluruh cache pada tabel (atau subset sesuai `where`) secara atomik.
  /// Cocok dipanggil setiap kali data terbaru berhasil diterima dari Supabase
  /// agar data yang sudah dihapus di server juga ikut hilang dari cache lokal.
  Future<void> replaceRows(
    String table,
    List<Map<String, dynamic>> rows, {
    String? where,
    List<Object?>? whereArgs,
    String? cacheKey,
    String? userId,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(table, where: where, whereArgs: whereArgs);
      if (rows.isNotEmpty) {
        final batch = txn.batch();
        for (final row in rows) {
          batch.insert(
            table,
            normalizeRowForSqlite(row),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      }
      if (cacheKey != null) {
        await txn.insert(CacheSchema.tableCacheMeta, {
          'cache_key': cacheKey,
          'user_id': userId,
          'last_synced_at': DateTime.now().toUtc().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// Baca baris cache dari tabel tertentu.
  Future<List<Map<String, Object?>>> queryRows(
    String table, {
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
  }) async {
    final db = await database;
    return db.query(
      table,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
      limit: limit,
    );
  }

  /// Catat waktu sinkronisasi terakhir untuk sebuah resource/halaman.
  Future<void> setLastSyncedAt(
    String cacheKey, {
    String? userId,
    DateTime? syncedAt,
  }) async {
    final db = await database;
    final timestamp = (syncedAt ?? DateTime.now()).toUtc().toIso8601String();
    await db.insert(CacheSchema.tableCacheMeta, {
      'cache_key': cacheKey,
      'user_id': userId,
      'last_synced_at': timestamp,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Ambil waktu sinkronisasi terakhir untuk sebuah resource/halaman.
  Future<DateTime?> getLastSyncedAt(String cacheKey) async {
    final db = await database;
    final rows = await db.query(
      CacheSchema.tableCacheMeta,
      columns: ['last_synced_at'],
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['last_synced_at'] as String?;
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// Simpan payload JSON sederhana ke cache lokal.
  Future<void> putJsonCache(String cacheKey, String jsonPayload) async {
    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.insert(CacheSchema.tableCacheEntries, {
      'cache_key': cacheKey,
      'payload': jsonPayload,
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Baca payload JSON dari cache lokal.
  Future<String?> getJsonCache(String cacheKey) async {
    final db = await database;
    final rows = await db.query(
      CacheSchema.tableCacheEntries,
      columns: ['payload'],
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['payload'] as String?;
  }

  /// Daftar semua tabel non-sistem yang ada di database SQLite saat ini.
  Future<List<String>> listTables() async {
    final db = await database;
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master "
      "WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%' "
      "ORDER BY name",
    );
    return rows.map((row) => row['name'] as String).toList();
  }

  /// Hapus seluruh isi cache lokal (wajib dipanggil saat pengguna logout).
  Future<void> clearAllCache() async {
    final db = await database;
    final tables = await listTables();
    await db.transaction((txn) async {
      for (final table in tables) {
        await txn.delete(table);
      }
    });
  }

  /// Menutup koneksi SQLite.
  Future<void> close() async {
    final db = _database;
    if (db != null && db.isOpen) {
      await db.close();
    }
    _database = null;
  }

  /// Menghapus file database SQLite dan membukanya ulang dari awal (untuk development).
  Future<void> resetDatabase() async {
    await close();
    final dbPath = await getDatabasePath();
    await deleteDatabase(dbPath);
    await database;
  }
}
