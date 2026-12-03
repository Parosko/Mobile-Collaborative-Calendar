import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/cache_schema.dart';
import '../../../core/database/local_database.dart';
import '../../../core/database/supabase_service.dart';
import '../models/group_task.dart';

class TaskService {
  TaskService._();

  static final TaskService instance = TaskService._();
  static const _taskColumns =
      'id, group_id, title, description, assigned_at, deadline, is_private, '
      'created_by, created_at, updated_at, version';

  SupabaseClient get _client => SupabaseService.client;

  Future<List<GroupTask>> getCachedTasks(Map<String, String> groupNames) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || groupNames.isEmpty) return [];
    final groupIds = groupNames.keys.toList();
    final placeholders = List.filled(groupIds.length, '?').join(', ');
    final rows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableTasks,
      where: 'group_id IN ($placeholders)',
      whereArgs: groupIds,
      orderBy: 'deadline ASC',
    );
    if (rows.isEmpty) return [];
    final taskIds = rows.map((row) => row['id'] as String).toList();
    final progressPlaceholders = List.filled(taskIds.length, '?').join(', ');
    final progressRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableTaskProgress,
      where: 'user_id = ? AND task_id IN ($progressPlaceholders)',
      whereArgs: [userId, ...taskIds],
    );
    final statusByTaskId = {
      for (final row in progressRows)
        row['task_id'] as String: row['status'] as String,
    };
    return rows
        .map(
          (row) => GroupTask.fromMap(
            Map<String, dynamic>.from(row),
            groupName: groupNames[row['group_id']] ?? 'Grup',
            progressStatus: statusByTaskId[row['id']] ?? 'not_started',
          ),
        )
        .toList();
  }

  Future<List<GroupTask>> fetchTasks(Map<String, String> groupNames) async {
    if (groupNames.isEmpty) return [];
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }

    final groupIds = groupNames.keys.toList();
    final rows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableTasks)
          .select(_taskColumns)
          .inFilter('group_id', groupIds)
          .order('deadline', ascending: true, nullsFirst: false),
    );
    await _replaceCache(
      CacheSchema.tableTasks,
      rows,
      where: 'group_id IN (${List.filled(groupIds.length, '?').join(', ')})',
      whereArgs: groupIds,
    );

    if (rows.isEmpty) {
      return [];
    }

    final taskIds = rows.map((row) => row['id'] as String).toList();
    final progressRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableTaskProgress)
          .select('id, task_id, user_id, status, updated_at')
          .eq('user_id', userId)
          .inFilter('task_id', taskIds),
    );
    await _replaceCache(
      CacheSchema.tableTaskProgress,
      progressRows,
      where:
          'user_id = ? AND task_id IN (${List.filled(taskIds.length, '?').join(', ')})',
      whereArgs: [userId, ...taskIds],
    );

    final statusByTaskId = {
      for (final row in progressRows)
        row['task_id'] as String: row['status'] as String,
    };
    return rows
        .map(
          (row) => GroupTask.fromMap(
            row,
            groupName: groupNames[row['group_id']] ?? 'Grup',
            progressStatus: statusByTaskId[row['id']] ?? 'not_started',
          ),
        )
        .toList();
  }

  Future<GroupTask> createTask({
    required String groupId,
    required String groupName,
    required String title,
    required DateTime assignedAt,
    required bool isPrivate,
    String? description,
    DateTime? deadline,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    final row = await _client
        .from(CacheSchema.tableTasks)
        .insert({
          'group_id': groupId,
          'title': _cleanTitle(title),
          'description': _cleanOptional(description),
          'assigned_at': assignedAt.toUtc().toIso8601String(),
          'deadline': deadline?.toUtc().toIso8601String(),
          'is_private': isPrivate,
          'created_by': userId,
        })
        .select(_taskColumns)
        .single();
    await _upsertCache(CacheSchema.tableTasks, [row]);
    return GroupTask.fromMap(row, groupName: groupName);
  }

  Future<GroupTask> updateTask({
    required GroupTask task,
    required String title,
    required DateTime assignedAt,
    required bool isPrivate,
    String? description,
    DateTime? deadline,
  }) async {
    final row = await _client
        .from(CacheSchema.tableTasks)
        .update({
          'title': _cleanTitle(title),
          'description': _cleanOptional(description),
          'assigned_at': assignedAt.toUtc().toIso8601String(),
          'deadline': deadline?.toUtc().toIso8601String(),
          'is_private': isPrivate,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'version': task.version + 1,
        })
        .eq('id', task.id)
        .eq('group_id', task.groupId)
        .eq('version', task.version)
        .select(_taskColumns)
        .single();
    await _upsertCache(CacheSchema.tableTasks, [row]);
    return GroupTask.fromMap(
      row,
      groupName: task.groupName,
      progressStatus: task.progressStatus,
    );
  }

  Future<void> deleteTask(GroupTask task) async {
    await _client
        .from(CacheSchema.tableTasks)
        .delete()
        .eq('id', task.id)
        .eq('group_id', task.groupId)
        .select('id')
        .single();
    try {
      final db = await LocalDatabase.instance.database;
      await db.transaction((txn) async {
        await txn.delete(
          CacheSchema.tableTaskProgress,
          where: 'task_id = ?',
          whereArgs: [task.id],
        );
        await txn.delete(
          CacheSchema.tableTasks,
          where: 'id = ?',
          whereArgs: [task.id],
        );
      });
    } catch (_) {
      // Cache is refreshed on the next sync.
    }
  }

  Future<void> updateProgress({
    required String taskId,
    required String status,
  }) async {
    const statuses = {'not_started', 'in_progress', 'completed'};
    if (!statuses.contains(status)) {
      throw ArgumentError('Status tugas tidak valid.');
    }
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    final existing = await _client
        .from(CacheSchema.tableTaskProgress)
        .select('id')
        .eq('task_id', taskId)
        .eq('user_id', userId)
        .maybeSingle();
    final updatedAt = DateTime.now().toUtc().toIso8601String();
    final row = existing == null
        ? await _client
              .from(CacheSchema.tableTaskProgress)
              .insert({
                'task_id': taskId,
                'user_id': userId,
                'status': status,
                'updated_at': updatedAt,
              })
              .select('id, task_id, user_id, status, updated_at')
              .single()
        : await _client
              .from(CacheSchema.tableTaskProgress)
              .update({'status': status, 'updated_at': updatedAt})
              .eq('id', existing['id'] as String)
              .select('id, task_id, user_id, status, updated_at')
              .single();
    await _upsertCache(CacheSchema.tableTaskProgress, [row]);
  }

  Future<void> _replaceCache(
    String table,
    List<Map<String, dynamic>> rows, {
    required String where,
    required List<Object?> whereArgs,
  }) async {
    try {
      await LocalDatabase.instance.replaceRows(
        table,
        rows,
        where: where,
        whereArgs: whereArgs,
      );
    } catch (_) {
      // Cache is best-effort.
    }
  }

  Future<void> _upsertCache(
    String table,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      await LocalDatabase.instance.upsertRows(table, rows);
    } catch (_) {
      // Cache is best-effort.
    }
  }

  String _cleanTitle(String value) {
    final title = value.trim();
    if (title.isEmpty) throw ArgumentError('Nama tugas tidak boleh kosong.');
    return title;
  }

  String? _cleanOptional(String? value) {
    final clean = value?.trim();
    return clean == null || clean.isEmpty ? null : clean;
  }
}
