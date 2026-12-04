import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/cache_schema.dart';
import '../../../core/database/local_database.dart';
import '../../../core/database/supabase_service.dart';
import '../models/group_schedule.dart';
import '../models/schedule_change.dart';
import '../models/schedule_revision.dart';
import '../../tasks/models/group_task.dart';
import '../../tasks/services/task_service.dart';

class JoinedGroupSummary {
  const JoinedGroupSummary({required this.id, required this.name});

  final String id;
  final String name;
}

class FolderCalendarData {
  const FolderCalendarData({
    required this.groups,
    required this.schedules,
    required this.changes,
    this.tasks = const [],
    this.revisions = const [],
  });

  final List<JoinedGroupSummary> groups;
  final List<GroupSchedule> schedules;
  final List<ScheduleChange> changes;
  final List<GroupTask> tasks;
  final List<ScheduleRevision> revisions;
}

// Ambil jadwal gabungan dari semua grup di dalam satu folder semester
class FolderCalendarService {
  FolderCalendarService._();

  static final FolderCalendarService instance = FolderCalendarService._();

  SupabaseClient get _client => SupabaseService.client;

  Future<Map<String, FolderCalendarData>> fetchCalendarSourcesForFolders(
    List<String> folderIds,
  ) async {
    if (folderIds.isEmpty) return const {};

    final folderGroupRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableFolderGroups)
          .select('folder_id, group_id')
          .inFilter('folder_id', folderIds),
    );
    final groupIdsByFolder = {
      for (final folderId in folderIds) folderId: <String>{},
    };
    for (final row in folderGroupRows) {
      final folderId = row['folder_id'] as String;
      final groupId = row['group_id'] as String;
      groupIdsByFolder[folderId]?.add(groupId);
    }

    final linkedGroupIds = groupIdsByFolder.values
        .expand((groupIds) => groupIds)
        .toSet()
        .toList();
    if (linkedGroupIds.isEmpty) {
      return {
        for (final folderId in folderIds)
          folderId: const FolderCalendarData(
            groups: [],
            schedules: [],
            changes: [],
          ),
      };
    }

    final groupRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableGroups)
          .select('id, name')
          .inFilter('id', linkedGroupIds)
          .isFilter('deleted_at', null),
    );
    final groupNameById = {
      for (final row in groupRows)
        row['id'] as String: (row['name'] as String?) ?? 'Grup',
    };
    for (final groupIds in groupIdsByFolder.values) {
      groupIds.removeWhere((groupId) => !groupNameById.containsKey(groupId));
    }

    final activeGroupIds = groupNameById.keys.toList();
    if (activeGroupIds.isEmpty) {
      return {
        for (final folderId in folderIds)
          folderId: const FolderCalendarData(
            groups: [],
            schedules: [],
            changes: [],
          ),
      };
    }

    final scheduleRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableSchedules)
          .select(
            'id, group_id, title, description, location, day_of_week, '
            'days_of_week, day_times, is_recurring, start_time, end_time, '
            'starts_on, ends_on, is_private, created_by, version',
          )
          .inFilter('group_id', activeGroupIds),
    );
    final schedules = scheduleRows.map((row) {
      final groupId = row['group_id'] as String;
      return GroupSchedule.fromMap(
        row,
        groupName: groupNameById[groupId] ?? 'Grup',
      );
    }).toList();

    final scheduleIds = schedules.map((schedule) => schedule.id).toList();
    final changes = scheduleIds.isEmpty
        ? const <ScheduleChange>[]
        : List<Map<String, dynamic>>.from(
            await _client
                .from(CacheSchema.tableScheduleChanges)
                .select(
                  'id, schedule_id, original_date, change_type, new_date, '
                  'new_start_time, new_end_time, new_location, new_title, '
                  'new_description, is_private, note, '
                  'created_by, created_at, updated_at, version',
                )
                .inFilter('schedule_id', scheduleIds),
          ).map(ScheduleChange.fromMap).toList();
    final revisions = scheduleIds.isEmpty
        ? const <ScheduleRevision>[]
        : List<Map<String, dynamic>>.from(
            await _client
                .from(CacheSchema.tableScheduleRevisions)
                .select()
                .inFilter('schedule_id', scheduleIds),
          ).map(ScheduleRevision.fromMap).toList();

    return {
      for (final folderId in folderIds)
        folderId: _calendarDataForGroups(
          groupIdsByFolder[folderId]!,
          groupNameById,
          schedules,
          changes,
          revisions,
        ),
    };
  }

  FolderCalendarData _calendarDataForGroups(
    Set<String> groupIds,
    Map<String, String> groupNameById,
    List<GroupSchedule> schedules,
    List<ScheduleChange> changes,
    List<ScheduleRevision> revisions,
  ) {
    final folderSchedules = schedules
        .where((schedule) => groupIds.contains(schedule.groupId))
        .toList();
    final folderScheduleIds = folderSchedules
        .map((schedule) => schedule.id)
        .toSet();
    return FolderCalendarData(
      groups: [
        for (final groupId in groupIds)
          JoinedGroupSummary(
            id: groupId,
            name: groupNameById[groupId] ?? 'Grup',
          ),
      ],
      schedules: folderSchedules,
      changes: changes
          .where((change) => folderScheduleIds.contains(change.scheduleId))
          .toList(),
      revisions: revisions
          .where((revision) => folderScheduleIds.contains(revision.scheduleId))
          .toList(),
    );
  }

  Future<FolderCalendarData> getCachedFolderCalendar(String folderId) async {
    if (!SupabaseService.isInitialized) {
      return const FolderCalendarData(groups: [], schedules: [], changes: []);
    }
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      return const FolderCalendarData(groups: [], schedules: [], changes: []);
    }

    final folderGroupRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableFolderGroups,
      where: 'folder_id = ?',
      whereArgs: [folderId],
    );

    final groupIds = folderGroupRows
        .map((row) => row['group_id'] as String?)
        .whereType<String>()
        .toSet()
        .toList();

    if (groupIds.isEmpty) {
      return const FolderCalendarData(groups: [], schedules: [], changes: []);
    }

    final groupPlaceholders = List.filled(groupIds.length, '?').join(', ');
    final memberRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableGroupMembers,
      where: 'user_id = ? AND group_id IN ($groupPlaceholders)',
      whereArgs: [userId, ...groupIds],
    );
    final memberGroupIds = memberRows
        .map((row) => row['group_id'] as String?)
        .whereType<String>()
        .toSet();
    if (memberGroupIds.isEmpty) {
      return const FolderCalendarData(groups: [], schedules: [], changes: []);
    }

    final memberPlaceholders = List.filled(
      memberGroupIds.length,
      '?',
    ).join(', ');
    final groupRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableGroups,
      where: 'id IN ($memberPlaceholders) AND deleted_at IS NULL',
      whereArgs: memberGroupIds.toList(),
      orderBy: 'name ASC',
    );

    final groupNameById = <String, String>{};
    final groups = <JoinedGroupSummary>[];
    for (final row in groupRows) {
      final id = row['id'] as String;
      final name = (row['name'] as String?) ?? 'Grup';
      groupNameById[id] = name;
      groups.add(JoinedGroupSummary(id: id, name: name));
    }

    final activeGroupIds = groups.map((g) => g.id).toList();
    if (activeGroupIds.isEmpty) {
      return const FolderCalendarData(groups: [], schedules: [], changes: []);
    }
    final groupNames = {for (final group in groups) group.id: group.name};
    final tasks = await TaskService.instance.getCachedTasks(groupNames);

    final activePlaceholders = List.filled(
      activeGroupIds.length,
      '?',
    ).join(', ');
    final scheduleRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableSchedules,
      where: 'group_id IN ($activePlaceholders)',
      whereArgs: activeGroupIds,
    );

    final schedules = scheduleRows.map((row) {
      final map = Map<String, dynamic>.from(row);
      final gId = map['group_id'] as String;
      return GroupSchedule.fromMap(
        map,
        groupName: groupNameById[gId] ?? 'Grup',
      );
    }).toList();

    final scheduleIds = schedules.map((s) => s.id).toList();
    if (scheduleIds.isEmpty) {
      return FolderCalendarData(
        groups: groups,
        schedules: const [],
        changes: const [],
        tasks: tasks,
      );
    }

    final schedulePlaceholders = List.filled(
      scheduleIds.length,
      '?',
    ).join(', ');
    final changeRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableScheduleChanges,
      where: 'schedule_id IN ($schedulePlaceholders)',
      whereArgs: scheduleIds,
    );

    final changes = changeRows
        .map((row) => ScheduleChange.fromMap(Map<String, dynamic>.from(row)))
        .toList();
    final revisionRows = await LocalDatabase.instance.queryRows(
      CacheSchema.tableScheduleRevisions,
      where: 'schedule_id IN ($schedulePlaceholders)',
      whereArgs: scheduleIds,
    );
    final revisions = revisionRows
        .map((row) => ScheduleRevision.fromMap(Map<String, dynamic>.from(row)))
        .toList();

    return FolderCalendarData(
      groups: groups,
      schedules: schedules,
      changes: changes,
      tasks: tasks,
      revisions: revisions,
    );
  }

  Future<FolderCalendarData> fetchRemoteFolderCalendar(String folderId) async {
    final folderGroupRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableFolderGroups)
          .select('id, folder_id, group_id, created_at')
          .eq('folder_id', folderId),
    );

    await _replaceFolderGroupsCache(folderId, folderGroupRows);

    final groupIds = folderGroupRows
        .map((row) => row['group_id'] as String?)
        .whereType<String>()
        .toSet()
        .toList();

    if (groupIds.isEmpty) {
      return const FolderCalendarData(groups: [], schedules: [], changes: []);
    }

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

    final groupNameById = <String, String>{};
    final groups = <JoinedGroupSummary>[];
    for (final row in groupRows) {
      final id = row['id'] as String;
      final name = (row['name'] as String?) ?? 'Grup';
      groupNameById[id] = name;
      groups.add(JoinedGroupSummary(id: id, name: name));
    }

    final activeGroupIds = groups.map((g) => g.id).toList();
    if (activeGroupIds.isEmpty) {
      return const FolderCalendarData(groups: [], schedules: [], changes: []);
    }
    final groupNames = {for (final group in groups) group.id: group.name};

    final scheduleRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableSchedules)
          .select(
            'id, group_id, title, description, location, day_of_week, '
            'days_of_week, day_times, is_recurring, start_time, end_time, '
            'starts_on, ends_on, is_private, created_by, '
            'created_at, updated_at, version',
          )
          .inFilter('group_id', activeGroupIds),
    );

    await _upsertCache(CacheSchema.tableSchedules, scheduleRows);

    final schedules = scheduleRows.map((row) {
      final gId = row['group_id'] as String;
      return GroupSchedule.fromMap(
        row,
        groupName: groupNameById[gId] ?? 'Grup',
      );
    }).toList();
    final tasks = await TaskService.instance.fetchTasks(groupNames);

    final scheduleIds = schedules.map((s) => s.id).toList();
    if (scheduleIds.isEmpty) {
      return FolderCalendarData(
        groups: groups,
        schedules: const [],
        changes: const [],
        tasks: tasks,
      );
    }

    final changeRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableScheduleChanges)
          .select(
            'id, schedule_id, original_date, change_type, new_date, '
            'new_start_time, new_end_time, new_location, new_title, '
            'new_description, is_private, note, created_by, '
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

    return FolderCalendarData(
      groups: groups,
      schedules: schedules,
      changes: changes,
      tasks: tasks,
      revisions: revisions,
    );
  }

  Future<void> _replaceFolderGroupsCache(
    String folderId,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      await LocalDatabase.instance.replaceRows(
        CacheSchema.tableFolderGroups,
        rows,
        where: 'folder_id = ?',
        whereArgs: [folderId],
        cacheKey: 'folder_groups_$folderId',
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
