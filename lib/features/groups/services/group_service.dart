import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/cache_schema.dart';
import '../../../core/database/local_database.dart';
import '../../../core/database/supabase_service.dart';
import '../../calendar/models/calendar_event.dart';
import '../../calendar/models/group_schedule.dart';
import '../../calendar/models/schedule_change.dart';
import '../../calendar/models/schedule_revision.dart';
import '../../tasks/models/group_task.dart';
import '../../tasks/services/task_service.dart';
import '../models/group_invite.dart';
import '../models/group_member.dart';
import '../models/study_group.dart';

class GroupCalendarData {
  const GroupCalendarData({
    required this.schedules,
    required this.changes,
    this.tasks = const [],
    this.revisions = const [],
  });

  final List<GroupSchedule> schedules;
  final List<ScheduleChange> changes;
  final List<GroupTask> tasks;
  final List<ScheduleRevision> revisions;
}

class GroupJoinException implements Exception {
  const GroupJoinException(this.message);

  final String message;

  @override
  String toString() => message;
}

// CRUD grup, anggota, undangan, dan jadwal per grup
class GroupService {
  GroupService._();

  static final GroupService instance = GroupService._();
  static const _scheduleColumns =
      'id, group_id, title, description, location, day_of_week, '
      'days_of_week, day_times, is_recurring, start_time, end_time, '
      'starts_on, ends_on, is_private, created_by, created_at, updated_at, '
      'version';

  SupabaseClient get _client => SupabaseService.client;

  String _requireUserId() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    return userId;
  }

  Future<List<StudyGroup>> getCachedFolderGroups(String folderId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return [];

    final folderGroupRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableFolderGroups,
      where: 'folder_id = ?',
      whereArgs: [folderId],
    );

    final groupIds = folderGroupRows
        .map((r) => r['group_id'] as String?)
        .whereType<String>()
        .toSet()
        .toList();
    if (groupIds.isEmpty) return [];

    final placeholders = List.filled(groupIds.length, '?').join(', ');
    final groupRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableGroups,
      where: 'id IN ($placeholders) AND deleted_at IS NULL',
      whereArgs: groupIds,
      orderBy: 'name ASC',
    );

    final memberRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableGroupMembers,
      where: 'user_id = ? AND group_id IN ($placeholders)',
      whereArgs: [userId, ...groupIds],
    );

    final roleByGroupId = {
      for (final row in memberRows)
        row['group_id'] as String: (row['role'] as String?) ?? 'member',
    };

    return groupRows.map((row) {
      final map = Map<String, dynamic>.from(row);
      final id = map['id'] as String;
      return StudyGroup.fromMap(map, myRole: roleByGroupId[id] ?? 'member');
    }).toList();
  }

  Future<List<StudyGroup>> fetchFolderGroups(String folderId) async {
    final userId = _requireUserId();

    final folderGroupRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableFolderGroups)
          .select('id, folder_id, group_id, created_at')
          .eq('folder_id', folderId),
    );
    await _replaceCache(
      CacheSchema.tableFolderGroups,
      folderGroupRows,
      where: 'folder_id = ?',
      whereArgs: [folderId],
      cacheKey: 'folder_groups_$folderId',
    );

    final groupIds = folderGroupRows
        .map((r) => r['group_id'] as String?)
        .whereType<String>()
        .toSet()
        .toList();
    if (groupIds.isEmpty) return [];

    final groupRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableGroups)
          .select(
            'id, name, description, created_by, deleted_at, created_at, updated_at',
          )
          .inFilter('id', groupIds)
          .isFilter('deleted_at', null)
          .order('name', ascending: true),
    );
    await _upsertCache(CacheSchema.tableGroups, groupRows);

    final memberRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableGroupMembers)
          .select('id, group_id, user_id, role, joined_at')
          .eq('user_id', userId)
          .inFilter('group_id', groupIds),
    );
    final memberPlaceholders = List.filled(groupIds.length, '?').join(', ');
    await _replaceCache(
      CacheSchema.tableGroupMembers,
      memberRows,
      where: 'user_id = ? AND group_id IN ($memberPlaceholders)',
      whereArgs: [userId, ...groupIds],
      cacheKey: 'folder_group_members_$folderId',
    );

    final roleByGroupId = {
      for (final row in memberRows)
        row['group_id'] as String: (row['role'] as String?) ?? 'member',
    };

    return groupRows.map((row) {
      final id = row['id'] as String;
      return StudyGroup.fromMap(row, myRole: roleByGroupId[id] ?? 'member');
    }).toList();
  }

  Future<StudyGroup> createGroupInFolder({
    required String folderId,
    required String name,
    String? description,
  }) async {
    _requireUserId();
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Nama grup tidak boleh kosong.');
    }

    final cleanDesc = description?.trim();

    final response = await _client.rpc(
      'create_group_in_folder',
      params: {
        'p_folder_id': folderId,
        'p_name': trimmedName,
        'p_description': cleanDesc == null || cleanDesc.isEmpty
            ? null
            : cleanDesc,
      },
    );
    final result = Map<String, dynamic>.from(response as Map);
    final groupRow = Map<String, dynamic>.from(result['group'] as Map);
    final memberRow = Map<String, dynamic>.from(result['member'] as Map);
    final folderGroupRow = Map<String, dynamic>.from(
      result['folder_group'] as Map,
    );

    await _upsertCache(CacheSchema.tableGroups, [groupRow]);
    await _upsertCache(CacheSchema.tableGroupMembers, [memberRow]);
    await _upsertCache(CacheSchema.tableFolderGroups, [folderGroupRow]);

    return StudyGroup.fromMap(groupRow, myRole: 'owner');
  }

  Future<StudyGroup> joinGroupByCode({
    required String folderId,
    required String code,
  }) async {
    if (_client.auth.currentUser == null) {
      throw const GroupJoinException(
        'Sesi login tidak ditemukan. Silakan login ulang.',
      );
    }
    final normalizedCode = code.trim().toUpperCase();
    if (normalizedCode.isEmpty) {
      throw ArgumentError('Kode undangan tidak boleh kosong.');
    }

    late final dynamic response;
    try {
      response = await _client.rpc(
        'join_group_with_invite_code',
        params: {'p_code': normalizedCode, 'p_folder_id': folderId},
      );
    } on PostgrestException catch (error) {
      if (error.code == 'P0002') {
        throw const GroupJoinException(
          'Kode undangan tidak valid, kedaluwarsa, atau sudah digunakan.',
        );
      }
      if (error.code == '42501') {
        throw const GroupJoinException(
          'Sesi login atau folder tidak valid. Pastikan folder ini milik akun Anda.',
        );
      }
      rethrow;
    }

    if (response is! Map) {
      throw const FormatException('Respons bergabung ke grup tidak valid.');
    }

    final result = Map<String, dynamic>.from(response);
    final groupRow = Map<String, dynamic>.from(result['group'] as Map);
    final memberRow = Map<String, dynamic>.from(result['member'] as Map);
    final folderGroupRow = Map<String, dynamic>.from(
      result['folder_group'] as Map,
    );

    await _upsertCache(CacheSchema.tableGroupMembers, [memberRow]);
    await _upsertCache(CacheSchema.tableFolderGroups, [folderGroupRow]);
    await _upsertCache(CacheSchema.tableGroups, [groupRow]);
    return StudyGroup.fromMap(
      groupRow,
      myRole: (memberRow['role'] as String?) ?? 'member',
    );
  }

  Future<void> moveGroupToFolder({
    required String groupId,
    required String sourceFolderId,
    required String targetFolderId,
  }) async {
    final response = await _client.rpc(
      'move_group_between_folders',
      params: {
        'p_group_id': groupId,
        'p_source_folder_id': sourceFolderId,
        'p_target_folder_id': targetFolderId,
      },
    );
    final targetLink = Map<String, dynamic>.from(response as Map);
    await _upsertCache(CacheSchema.tableFolderGroups, [targetLink]);

    try {
      final db = await LocalDatabase.instance.database;
      await db.delete(
        CacheSchema.tableFolderGroups,
        where: 'folder_id = ? AND group_id = ?',
        whereArgs: [sourceFolderId, groupId],
      );
    } catch (_) {
      // Abaikan error cache lokal
    }
  }

  Future<GroupCalendarData> getCachedGroupCalendar(StudyGroup group) async {
    final tasks = await TaskService.instance.getCachedTasks({
      group.id: group.name,
    });
    final scheduleRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableSchedules,
      where: 'group_id = ?',
      whereArgs: [group.id],
    );

    final schedules = scheduleRows
        .map(
          (row) => GroupSchedule.fromMap(
            Map<String, dynamic>.from(row),
            groupName: group.name,
          ),
        )
        .toList();

    final scheduleIds = schedules.map((s) => s.id).toList();
    if (scheduleIds.isEmpty) {
      return GroupCalendarData(
        schedules: schedules,
        changes: const [],
        tasks: tasks,
      );
    }

    final placeholders = List.filled(scheduleIds.length, '?').join(', ');
    final changeRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableScheduleChanges,
      where: 'schedule_id IN ($placeholders)',
      whereArgs: scheduleIds,
    );

    final changes = changeRows
        .map((row) => ScheduleChange.fromMap(Map<String, dynamic>.from(row)))
        .toList();
    final revisionRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableScheduleRevisions,
      where: 'schedule_id IN ($placeholders)',
      whereArgs: scheduleIds,
    );
    final revisions = revisionRows
        .map((row) => ScheduleRevision.fromMap(Map<String, dynamic>.from(row)))
        .toList();

    return GroupCalendarData(
      schedules: schedules,
      changes: changes,
      tasks: tasks,
      revisions: revisions,
    );
  }

  Future<GroupCalendarData> fetchGroupCalendar(StudyGroup group) async {
    final scheduleRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableSchedules)
          .select(_scheduleColumns)
          .eq('group_id', group.id),
    );
    await _replaceCache(
      CacheSchema.tableSchedules,
      scheduleRows,
      where: 'group_id = ?',
      whereArgs: [group.id],
      cacheKey: 'group_schedules_${group.id}',
    );

    final schedules = scheduleRows
        .map((row) => GroupSchedule.fromMap(row, groupName: group.name))
        .toList();
    final tasks = await TaskService.instance.fetchTasks({group.id: group.name});

    final scheduleIds = schedules.map((s) => s.id).toList();
    if (scheduleIds.isEmpty) {
      return GroupCalendarData(
        schedules: schedules,
        changes: const [],
        tasks: tasks,
      );
    }

    final changeRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableScheduleChanges)
          .select(
            'id, schedule_id, original_date, change_type, new_date, '
            'new_start_time, new_end_time, new_location, note, created_by, '
            'new_title, new_description, '
            'is_private, '
            'created_at, updated_at, version',
          )
          .inFilter('schedule_id', scheduleIds),
    );
    await _upsertCache(CacheSchema.tableScheduleChanges, changeRows);

    final changes = changeRows.map(ScheduleChange.fromMap).toList();
    final revisionRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableScheduleRevisions)
          .select()
          .inFilter('schedule_id', scheduleIds),
    );
    await _upsertCache(CacheSchema.tableScheduleRevisions, revisionRows);
    final revisions = revisionRows.map(ScheduleRevision.fromMap).toList();
    return GroupCalendarData(
      schedules: schedules,
      changes: changes,
      tasks: tasks,
      revisions: revisions,
    );
  }

  Future<GroupSchedule> createGroupSchedule({
    required StudyGroup group,
    required String title,
    required List<ScheduleDayTime> dayTimes,
    required bool isRecurring,
    required DateTime startsOn,
    bool isPrivate = false,
    String? description,
    String? location,
    DateTime? endsOn,
  }) async {
    final userId = _requireUserId();
    final row = await _client
        .from(CacheSchema.tableSchedules)
        .insert({
          'group_id': group.id,
          ..._buildScheduleValues(
            title: title,
            dayTimes: dayTimes,
            isRecurring: isRecurring,
            startsOn: startsOn,
            isPrivate: isPrivate,
            description: description,
            location: location,
            endsOn: endsOn,
          ),
          'created_by': userId,
        })
        .select(_scheduleColumns)
        .single();

    await _upsertCache(CacheSchema.tableSchedules, [row]);
    return GroupSchedule.fromMap(row, groupName: group.name);
  }

  Future<GroupSchedule> updateGroupSchedule({
    required StudyGroup group,
    required GroupSchedule schedule,
    required String title,
    required List<ScheduleDayTime> dayTimes,
    required bool isRecurring,
    required DateTime startsOn,
    bool isPrivate = false,
    String? description,
    String? location,
    DateTime? endsOn,
  }) async {
    final row = await _client
        .from(CacheSchema.tableSchedules)
        .update({
          ..._buildScheduleValues(
            title: title,
            dayTimes: dayTimes,
            isRecurring: isRecurring,
            startsOn: startsOn,
            isPrivate: isPrivate,
            description: description,
            location: location,
            endsOn: endsOn,
          ),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'version': schedule.version + 1,
        })
        .eq('id', schedule.id)
        .eq('group_id', group.id)
        .eq('version', schedule.version)
        .select(_scheduleColumns)
        .single();

    await _upsertCache(CacheSchema.tableSchedules, [row]);
    return GroupSchedule.fromMap(row, groupName: group.name);
  }

  Future<ScheduleRevision> saveScheduleRevision({
    required GroupSchedule schedule,
    required DateTime effectiveFrom,
    required String title,
    required List<ScheduleDayTime> dayTimes,
    required bool isRecurring,
    required bool isPrivate,
    required String? description,
    required String? location,
    required DateTime? endsOn,
  }) async {
    final userId = _requireUserId();
    final values = _buildScheduleValues(
      title: title,
      dayTimes: dayTimes,
      isRecurring: isRecurring,
      startsOn: effectiveFrom,
      isPrivate: isPrivate,
      description: description,
      location: location,
      endsOn: endsOn,
    );
    final row = await _client
        .from(CacheSchema.tableScheduleRevisions)
        .upsert({
          'schedule_id': schedule.id,
          'effective_from': _formatDateOnly(effectiveFrom),
          'title': values['title'],
          'description': values['description'],
          'location': values['location'],
          'days_of_week': values['days_of_week'],
          'day_times': values['day_times'],
          'is_recurring': values['is_recurring'],
          'start_time': values['start_time'],
          'end_time': values['end_time'],
          'ends_on': values['ends_on'],
          'is_private': values['is_private'],
          'created_by': userId,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'schedule_id,effective_from')
        .select()
        .single();
    await _upsertCache(CacheSchema.tableScheduleRevisions, [row]);
    return ScheduleRevision.fromMap(row);
  }

  Future<ScheduleChange> saveScheduleOccurrenceChange({
    required GroupSchedule schedule,
    required CalendarEvent event,
    required String title,
    required String description,
    required String location,
    required DateTime newDate,
    required String startTime,
    required String endTime,
  }) async {
    final userId = _requireUserId();
    final originalDate = event.originalDate ?? event.date;
    final row = await _client
        .from(CacheSchema.tableScheduleChanges)
        .upsert({
          'schedule_id': schedule.id,
          'original_date': _formatDateOnly(originalDate),
          'change_type': 'rescheduled',
          'new_date': _formatDateOnly(newDate),
          'new_start_time': _normalizeScheduleTime(startTime),
          'new_end_time': _normalizeScheduleTime(endTime),
          'new_location': location.trim(),
          'new_title': title.trim(),
          'new_description': description.trim(),
          'is_private': event.isPrivate,
          'note': null,
          'created_by': userId,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'schedule_id,original_date')
        .select(
          'id, schedule_id, original_date, change_type, new_date, '
          'new_start_time, new_end_time, new_location, new_title, '
          'new_description, is_private, note, created_by, created_at, '
          'updated_at, version',
        )
        .single();
    await _upsertCache(CacheSchema.tableScheduleChanges, [row]);
    return ScheduleChange.fromMap(row);
  }

  Future<void> deleteGroupSchedule({
    required String groupId,
    required String scheduleId,
  }) async {
    await _client
        .from(CacheSchema.tableSchedules)
        .delete()
        .eq('id', scheduleId)
        .eq('group_id', groupId)
        .select('id')
        .single();

    try {
      final db = await LocalDatabase.instance.database;
      await db.transaction((txn) async {
        await txn.delete(
          CacheSchema.tableScheduleChanges,
          where: 'schedule_id = ?',
          whereArgs: [scheduleId],
        );
        await txn.delete(
          CacheSchema.tableScheduleRevisions,
          where: 'schedule_id = ?',
          whereArgs: [scheduleId],
        );
        await txn.delete(
          CacheSchema.tableSchedules,
          where: 'id = ?',
          whereArgs: [scheduleId],
        );
      });
    } catch (_) {
      // Cache dihapus ulang saat sinkronisasi kalender berikutnya.
    }
  }

  Map<String, dynamic> _buildScheduleValues({
    required String title,
    required List<ScheduleDayTime> dayTimes,
    required bool isRecurring,
    required DateTime startsOn,
    required bool isPrivate,
    required String? description,
    required String? location,
    required DateTime? endsOn,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw ArgumentError('Nama jadwal tidak boleh kosong.');
    }

    if (dayTimes.any((day) => day.dayOfWeek < 0 || day.dayOfWeek > 6)) {
      throw ArgumentError('Hari jadwal tidak valid.');
    }

    final startDate = DateTime(startsOn.year, startsOn.month, startsOn.day);
    final requestedDays = isRecurring
        ? dayTimes
        : dayTimes
              .where((day) => day.dayOfWeek == startDate.weekday % 7)
              .take(1)
              .toList();
    if (requestedDays.isEmpty) {
      throw ArgumentError(
        isRecurring
            ? 'Pilih setidaknya satu hari untuk jadwal berulang.'
            : 'Waktu untuk tanggal yang dipilih tidak ditemukan.',
      );
    }
    if (requestedDays.map((day) => day.dayOfWeek).toSet().length !=
        requestedDays.length) {
      throw ArgumentError('Setiap hari hanya boleh memiliki satu waktu.');
    }

    String? cleanOptional(String? value) {
      final trimmed = value?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    }

    final normalizedDayTimes =
        requestedDays
            .map(
              (day) => ScheduleDayTime(
                dayOfWeek: day.dayOfWeek,
                startTime: _normalizeScheduleTime(day.startTime),
                endTime: _normalizeScheduleTime(day.endTime),
                location: cleanOptional(day.location),
              ),
            )
            .toList()
          ..sort(
            (a, b) => _weekdayOrder(a.dayOfWeek) - _weekdayOrder(b.dayOfWeek),
          );

    for (final day in normalizedDayTimes) {
      if (day.startTime.compareTo(day.endTime) >= 0) {
        throw ArgumentError(
          'Jam selesai pada hari ${day.dayOfWeek} harus setelah jam mulai.',
        );
      }
    }

    final endDate = !isRecurring || endsOn == null
        ? null
        : DateTime(endsOn.year, endsOn.month, endsOn.day);
    if (endDate != null && endDate.isBefore(startDate)) {
      throw ArgumentError('Tanggal akhir tidak boleh sebelum tanggal mulai.');
    }
    final firstDayTime = normalizedDayTimes.first;
    return {
      'title': cleanTitle,
      'description': cleanOptional(description),
      'location': cleanOptional(location),
      'day_of_week': firstDayTime.dayOfWeek,
      'days_of_week': normalizedDayTimes.map((day) => day.dayOfWeek).toList(),
      'day_times': [
        for (final day in normalizedDayTimes)
          {
            'day_of_week': day.dayOfWeek,
            'start_time': day.startTime,
            'end_time': day.endTime,
            if (day.location != null) 'location': day.location,
          },
      ],
      'is_recurring': isRecurring,
      'is_private': isPrivate,
      'start_time': firstDayTime.startTime,
      'end_time': firstDayTime.endTime,
      'starts_on': _formatDateOnly(startDate),
      'ends_on': endDate == null ? null : _formatDateOnly(endDate),
    };
  }

  int _weekdayOrder(int dayOfWeek) => dayOfWeek == 0 ? 7 : dayOfWeek;

  String _normalizeScheduleTime(String raw) {
    final parts = raw.split(':');
    if (parts.length < 2) {
      throw ArgumentError('Format waktu jadwal tidak valid.');
    }
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      throw ArgumentError('Format waktu jadwal tidak valid.');
    }
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}:00';
  }

  String _formatDateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<List<GroupMember>> fetchGroupMembers(String groupId) async {
    final memberRows = List<Map<String, dynamic>>.from(
      await _client.rpc(
        'get_group_members_with_profiles',
        params: {'p_group_id': groupId},
      ),
    );

    final members = memberRows.map((row) {
      return GroupMember.fromMap(
        row,
        displayName: (row['display_name'] as String?) ?? '',
      );
    }).toList();

    // Urutkan owner di paling atas
    members.sort((a, b) {
      if (a.isOwner != b.isOwner) return a.isOwner ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return members;
  }

  Future<void> removeMember({
    required String groupId,
    required String userId,
  }) async {
    await _client
        .from(CacheSchema.tableGroupMembers)
        .delete()
        .eq('group_id', groupId)
        .eq('user_id', userId);
  }

  Future<void> transferOwnership({
    required String groupId,
    required String newOwnerUserId,
  }) async {
    final currentOwnerId = _requireUserId();
    if (currentOwnerId == newOwnerUserId) return;

    await _client.rpc(
      'transfer_group_ownership',
      params: {'p_group_id': groupId, 'p_new_owner_user_id': newOwnerUserId},
    );
  }

  Future<void> leaveGroup(String groupId) async {
    final userId = _requireUserId();
    await _client
        .from(CacheSchema.tableGroupMembers)
        .delete()
        .eq('group_id', groupId)
        .eq('user_id', userId);
  }

  Future<StudyGroup> updateGroupInfo({
    required String groupId,
    required String name,
    String? description,
    required String myRole,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Nama grup tidak boleh kosong.');
    }
    final cleanDesc = description?.trim();

    final row = await _client
        .from(CacheSchema.tableGroups)
        .update({
          'name': trimmedName,
          'description': (cleanDesc == null || cleanDesc.isEmpty)
              ? null
              : cleanDesc,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', groupId)
        .select(
          'id, name, description, created_by, deleted_at, created_at, updated_at',
        )
        .single();

    await _upsertCache(CacheSchema.tableGroups, [row]);
    return StudyGroup.fromMap(row, myRole: myRole);
  }

  Future<void> deleteGroup(String groupId) async {
    await _client.rpc('soft_delete_group', params: {'p_group_id': groupId});

    try {
      final db = await LocalDatabase.instance.database;
      await db.delete(
        CacheSchema.tableGroups,
        where: 'id = ?',
        whereArgs: [groupId],
      );
    } catch (_) {
      // Abaikan error cache lokal
    }
  }

  Future<List<GroupInvite>> fetchGroupInvites(String groupId) async {
    final rows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableGroupInvites)
          .select(
            'id, group_id, code, created_by, expires_at, max_uses, uses_count, revoked_at',
          )
          .eq('group_id', groupId)
          .isFilter('revoked_at', null)
          .order('created_at', ascending: false),
    );
    return rows.map(GroupInvite.fromMap).toList();
  }

  Future<GroupInvite> createInvite(String groupId) async {
    final userId = _requireUserId();
    final code = _generateInviteCode();

    final row = await _client
        .from(CacheSchema.tableGroupInvites)
        .insert({'group_id': groupId, 'code': code, 'created_by': userId})
        .select(
          'id, group_id, code, created_by, expires_at, max_uses, uses_count, revoked_at',
        )
        .single();

    return GroupInvite.fromMap(row);
  }

  Future<void> revokeInvite(String inviteId) async {
    await _client
        .from(CacheSchema.tableGroupInvites)
        .update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', inviteId);
  }

  String _generateInviteCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    return List.generate(6, (_) => chars[random.nextInt(chars.length)]).join();
  }

  Future<void> _replaceCache(
    String table,
    List<Map<String, dynamic>> rows, {
    required String where,
    required List<Object?> whereArgs,
    required String cacheKey,
  }) async {
    try {
      await LocalDatabase.instance.replaceRows(
        table,
        rows,
        where: where,
        whereArgs: whereArgs,
        cacheKey: cacheKey,
      );
    } catch (_) {
      // Abaikan error cache lokal
    }
  }

  Future<void> _upsertCache(
    String table,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      await LocalDatabase.instance.upsertRows(table, rows);
    } catch (_) {
      // Abaikan error cache lokal
    }
  }
}
