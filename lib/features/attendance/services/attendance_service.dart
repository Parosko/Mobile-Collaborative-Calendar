import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/cache_schema.dart';
import '../../../core/database/local_database.dart';
import '../../../core/database/supabase_service.dart';
import '../../calendar/models/group_schedule.dart';
import '../models/attendance_models.dart';

class AttendanceData {
  const AttendanceData({required this.settings, required this.records});

  final List<CourseAttendanceSetting> settings;
  final List<AttendanceRecord> records;
}

class AttendanceService {
  AttendanceService._();

  static final AttendanceService instance = AttendanceService._();
  static const _settingColumns =
      'id, user_id, schedule_id, course_name, max_absences, '
      'count_permission_as_absence, count_sick_as_absence, attendance_enabled, '
      'created_at, updated_at';
  static const _recordColumns =
      'id, course_setting_id, user_id, class_date, status, note, '
      'created_at, updated_at';

  SupabaseClient get _client => SupabaseService.client;

  Future<AttendanceData> getCachedForSchedules(
    List<GroupSchedule> schedules,
  ) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || schedules.isEmpty) {
      return const AttendanceData(settings: [], records: []);
    }

    final scheduleIds = schedules.map((schedule) => schedule.id).toList();
    final schedulePlaceholders = List.filled(
      scheduleIds.length,
      '?',
    ).join(', ');
    final settingRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableCourseSettings,
      where: 'user_id = ? AND schedule_id IN ($schedulePlaceholders)',
      whereArgs: [userId, ...scheduleIds],
    );
    final settings = settingRows
        .map(
          (row) => CourseAttendanceSetting.fromMap(
            Map<String, dynamic>.from(row),
          ),
        )
        .toList();
    if (settings.isEmpty) {
      return const AttendanceData(settings: [], records: []);
    }

    final settingIds = settings.map((setting) => setting.id).toList();
    final settingPlaceholders = List.filled(
      settingIds.length,
      '?',
    ).join(', ');
    final recordRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableAttendance,
      where:
          'user_id = ? AND course_setting_id IN ($settingPlaceholders)',
      whereArgs: [userId, ...settingIds],
      orderBy: 'class_date DESC',
    );
    return AttendanceData(
      settings: settings,
      records: recordRows
          .map(
            (row) => AttendanceRecord.fromMap(Map<String, dynamic>.from(row)),
          )
          .toList(),
    );
  }

  Future<AttendanceData> fetchForSchedules(
    List<GroupSchedule> schedules,
  ) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    if (schedules.isEmpty) {
      return const AttendanceData(settings: [], records: []);
    }

    final scheduleIds = schedules.map((schedule) => schedule.id).toList();
    final settingRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableCourseSettings)
          .select(_settingColumns)
          .eq('user_id', userId)
          .inFilter('schedule_id', scheduleIds),
    );
    await _replaceSettingsCache(userId, scheduleIds, settingRows);

    final settings = settingRows
        .map(CourseAttendanceSetting.fromMap)
        .toList();
    if (settings.isEmpty) {
      return const AttendanceData(settings: [], records: []);
    }

    final settingIds = settings.map((setting) => setting.id).toList();
    final recordRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableAttendance)
          .select(_recordColumns)
          .eq('user_id', userId)
          .inFilter('course_setting_id', settingIds)
          .order('class_date', ascending: false),
    );
    await _replaceRecordsCache(userId, settingIds, recordRows);
    return AttendanceData(
      settings: settings,
      records: recordRows.map(AttendanceRecord.fromMap).toList(),
    );
  }

  Future<CourseAttendanceSetting> setAttendanceEnabled({
    required GroupSchedule schedule,
    required bool enabled,
  }) async {
    final existing = await _getSetting(schedule.id);
    if (existing == null && !enabled) {
      throw StateError('Pengaturan kehadiran belum tersedia.');
    }
    final userId = _requireUserId();
    final row = await _client
        .from(CacheSchema.tableCourseSettings)
        .upsert({
          'user_id': userId,
          'schedule_id': schedule.id,
          'course_name': schedule.title,
          'attendance_enabled': enabled,
          'max_absences': existing?.maxAbsences ?? 3,
          'count_permission_as_absence':
              existing?.countPermissionAsAbsence ?? false,
          'count_sick_as_absence': existing?.countSickAsAbsence ?? false,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'user_id,schedule_id')
        .select(_settingColumns)
        .single();
    await _upsertCache(CacheSchema.tableCourseSettings, [row]);
    return CourseAttendanceSetting.fromMap(row);
  }

  Future<CourseAttendanceSetting> updatePreferences({
    required GroupSchedule schedule,
    required int maxAbsences,
    required bool countPermissionAsAbsence,
    required bool countSickAsAbsence,
  }) async {
    if (maxAbsences < 0) {
      throw ArgumentError.value(maxAbsences, 'maxAbsences');
    }
    final userId = _requireUserId();
    final existing = await _getSetting(schedule.id);
    final row = await _client
        .from(CacheSchema.tableCourseSettings)
        .upsert({
          'user_id': userId,
          'schedule_id': schedule.id,
          'course_name': schedule.title,
          'attendance_enabled': existing?.attendanceEnabled ?? true,
          'max_absences': maxAbsences,
          'count_permission_as_absence': countPermissionAsAbsence,
          'count_sick_as_absence': countSickAsAbsence,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'user_id,schedule_id')
        .select(_settingColumns)
        .single();
    await _upsertCache(CacheSchema.tableCourseSettings, [row]);
    return CourseAttendanceSetting.fromMap(row);
  }

  Future<AttendanceRecord> saveRecord({
    required CourseAttendanceSetting setting,
    required DateTime classDate,
    required AttendanceStatus status,
    String? note,
  }) async {
    final userId = _requireUserId();
    final date = DateTime(classDate.year, classDate.month, classDate.day);
    final row = await _client
        .from(CacheSchema.tableAttendance)
        .upsert({
          'course_setting_id': setting.id,
          'user_id': userId,
          'class_date':
              '${date.year.toString().padLeft(4, '0')}-'
              '${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}',
          'status': status.databaseValue,
          'note': _cleanOptional(note),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'course_setting_id,class_date')
        .select(_recordColumns)
        .single();
    await _upsertCache(CacheSchema.tableAttendance, [row]);
    return AttendanceRecord.fromMap(row);
  }

  Future<CourseAttendanceSetting?> _getSetting(String scheduleId) async {
    final row = await _client
        .from(CacheSchema.tableCourseSettings)
        .select(_settingColumns)
        .eq('user_id', _requireUserId())
        .eq('schedule_id', scheduleId)
        .maybeSingle();
    if (row == null) return null;
    return CourseAttendanceSetting.fromMap(row);
  }

  String _requireUserId() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    return userId;
  }

  Future<void> _replaceSettingsCache(
    String userId,
    List<String> scheduleIds,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      await LocalDatabase.instance.replaceRows(
        CacheSchema.tableCourseSettings,
        rows,
        where:
            'user_id = ? AND schedule_id IN '
            '(${List.filled(scheduleIds.length, '?').join(', ')})',
        whereArgs: [userId, ...scheduleIds],
      );
    } catch (_) {
      // Cache is refreshed on the next sync.
    }
  }

  Future<void> _replaceRecordsCache(
    String userId,
    List<String> settingIds,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      await LocalDatabase.instance.replaceRows(
        CacheSchema.tableAttendance,
        rows,
        where:
            'user_id = ? AND course_setting_id IN '
            '(${List.filled(settingIds.length, '?').join(', ')})',
        whereArgs: [userId, ...settingIds],
      );
    } catch (_) {
      // Cache is refreshed on the next sync.
    }
  }

  Future<void> _upsertCache(
    String table,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      await LocalDatabase.instance.upsertRows(table, rows);
    } catch (_) {
      // Cache is refreshed on the next sync.
    }
  }

  String? _cleanOptional(String? value) {
    final clean = value?.trim();
    return clean == null || clean.isEmpty ? null : clean;
  }
}
