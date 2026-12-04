import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as timezone;

import '../../../core/database/cache_schema.dart';
import '../../../core/database/supabase_service.dart';
import '../../attendance/services/attendance_reminder_service.dart';
import '../../calendar/models/group_schedule.dart';
import '../../calendar/models/schedule_change.dart';
import '../../calendar/models/schedule_revision.dart';
import '../../calendar/utils/schedule_resolver.dart';
import 'local_reminder_planner.dart';

class ReminderPreferences {
  const ReminderPreferences({
    this.scheduleRemindersEnabled = false,
    this.taskRemindersEnabled = false,
  });

  final bool scheduleRemindersEnabled;
  final bool taskRemindersEnabled;

  bool get hasEventReminders =>
      scheduleRemindersEnabled || taskRemindersEnabled;

  factory ReminderPreferences.fromMap(Map<String, dynamic> map) {
    return ReminderPreferences(
      scheduleRemindersEnabled: _readBool(map['schedule_reminders_enabled']),
      taskRemindersEnabled: _readBool(map['task_reminders_enabled']),
    );
  }

  static bool _readBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    return value == 'true' || value == '1';
  }
}

class EventReminderService {
  EventReminderService._();

  static final EventReminderService instance = EventReminderService._();

  static const _notificationIdPrefix = 0x20000000;
  static const _notificationIdMask = 0x60000000;
  static const _daysToSchedule = 30;
  static const _maxScheduledIosEventReminders = 36;
  static const _maxScheduledAndroidEventReminders = 120;
  static const _maxScheduledAttendanceReminders = 60;
  // Keep the combined iOS schedule below its 64-pending-notification limit.
  static const _maxAttendanceRemindersWithEventReminders = 24;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  SupabaseClient get _client => SupabaseService.client;

  Future<void> initialize() async {
    if (_initialized || !_supportsNotifications) return;

    final initialized = await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    if (initialized == false) {
      throw StateError('Notifikasi jadwal dan tugas gagal diinisialisasi.');
    }
    _initialized = true;
  }

  Future<ReminderPreferences> fetchPreferences() async {
    final userId = _requireUserId();
    final row = await _client
        .from('profiles')
        .select('schedule_reminders_enabled, task_reminders_enabled')
        .eq('id', userId)
        .maybeSingle();
    if (row == null) {
      throw StateError('Profil pengguna belum tersedia di server.');
    }
    return ReminderPreferences.fromMap(row);
  }

  Future<ReminderPreferences> savePreferences(
    ReminderPreferences preferences,
  ) async {
    final userId = _requireUserId();
    final row = await _client
        .from('profiles')
        .update({
          'schedule_reminders_enabled': preferences.scheduleRemindersEnabled,
          'task_reminders_enabled': preferences.taskRemindersEnabled,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', userId)
        .select('schedule_reminders_enabled, task_reminders_enabled')
        .single();
    return ReminderPreferences.fromMap(row);
  }

  Future<void> syncForCurrentUser() async {
    if (!_supportsNotifications) return;
    await initialize();

    final preferences = await fetchPreferences();
    final isIos = defaultTargetPlatform == TargetPlatform.iOS;
    if (!preferences.hasEventReminders) {
      await _cancelScheduledEventReminders();
      await AttendanceReminderService.instance.syncForCurrentUser(
        maxScheduledReminders: _maxScheduledAttendanceReminders,
      );
      return;
    }

    await AttendanceReminderService.instance.syncForCurrentUser(
      maxScheduledReminders: isIos
          ? _maxAttendanceRemindersWithEventReminders
          : _maxScheduledAttendanceReminders,
    );

    final userId = _requireUserId();
    final membershipRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableGroupMembers)
          .select('group_id')
          .eq('user_id', userId),
    );
    final groupIds = membershipRows
        .map((row) => row['group_id'] as String?)
        .whereType<String>()
        .toSet()
        .toList();
    if (groupIds.isEmpty) {
      await _cancelScheduledEventReminders();
      return;
    }
    final activeGroupRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableGroups)
          .select('id')
          .inFilter('id', groupIds)
          .isFilter('deleted_at', null),
    );
    final activeGroupIds = activeGroupRows
        .map((row) => row['id'] as String)
        .toList();
    if (activeGroupIds.isEmpty) {
      await _cancelScheduledEventReminders();
      return;
    }

    final now = DateTime.now();
    final today = ScheduleResolver.dateOnly(now);
    final through = today.add(const Duration(days: _daysToSchedule));
    final latestReminderTime = now.add(const Duration(days: _daysToSchedule));
    final candidates = <LocalReminderCandidate>[];

    if (preferences.scheduleRemindersEnabled) {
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
      final schedules = scheduleRows.map(GroupSchedule.fromMap).toList();
      if (schedules.isNotEmpty) {
        final scheduleIds = schedules.map((schedule) => schedule.id).toList();
        final changeRows = List<Map<String, dynamic>>.from(
          await _client
              .from(CacheSchema.tableScheduleChanges)
              .select(
                'id, schedule_id, original_date, change_type, new_date, '
                'new_start_time, new_end_time, new_location, new_title, '
                'new_description, is_private, note, updated_at',
              )
              .inFilter('schedule_id', scheduleIds),
        );
        final revisionRows = List<Map<String, dynamic>>.from(
          await _client
              .from(CacheSchema.tableScheduleRevisions)
              .select()
              .inFilter('schedule_id', scheduleIds),
        );
        final changes = changeRows.map(ScheduleChange.fromMap).toList();
        final revisions = revisionRows.map(ScheduleRevision.fromMap).toList();
        final createdByScheduleId = {
          for (final schedule in schedules) schedule.id: schedule.createdBy,
        };
        final resolved = ScheduleResolver.resolveForRange(
          schedules: schedules,
          changes: changes,
          revisions: revisions,
          rangeStart: today,
          rangeEnd: through.add(const Duration(days: 1)),
        );
        for (final dailyEvents in resolved.values) {
          for (final event in dailyEvents) {
            if (event.isCancelled ||
                (event.isPrivate &&
                    createdByScheduleId[event.scheduleId] != userId)) {
              continue;
            }
            candidates.addAll(
              LocalReminderPlanner.forSchedule(
                scheduleId: event.scheduleId,
                title: event.title,
                date: event.date,
                startTime: event.startTime,
                now: now,
              ),
            );
          }
        }
      }
    }

    if (preferences.taskRemindersEnabled) {
      final taskRows = List<Map<String, dynamic>>.from(
        await _client
            .from(CacheSchema.tableTasks)
            .select('id, group_id, title, deadline, is_private, created_by')
            .inFilter('group_id', activeGroupIds)
            .not('deadline', 'is', null),
      );
      final visibleTasks = taskRows.where(
        (task) =>
            !(task['is_private'] as bool? ?? false) ||
            task['created_by'] == userId,
      );
      final taskIds = visibleTasks.map((task) => task['id'] as String).toList();
      final progressRows = taskIds.isEmpty
          ? const <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _client
                  .from(CacheSchema.tableTaskProgress)
                  .select('task_id, status')
                  .eq('user_id', userId)
                  .inFilter('task_id', taskIds),
            );
      final completedTaskIds = {
        for (final row in progressRows)
          if (row['status'] == 'completed') row['task_id'] as String,
      };
      for (final task in visibleTasks) {
        final taskId = task['id'] as String;
        if (completedTaskIds.contains(taskId)) continue;
        final deadline = DateTime.parse(task['deadline'] as String).toLocal();
        candidates.addAll(
          LocalReminderPlanner.forTask(
            taskId: taskId,
            title: task['title'] as String,
            deadline: deadline,
            now: now,
          ),
        );
      }
    }

    candidates.removeWhere(
      (candidate) => candidate.scheduledAt.isAfter(latestReminderTime),
    );
    candidates.sort(
      (left, right) => left.scheduledAt.compareTo(right.scheduledAt),
    );
    final maxEventReminders = isIos
        ? _maxScheduledIosEventReminders
        : _maxScheduledAndroidEventReminders;
    final selected = candidates.take(maxEventReminders).toList();
    final desiredIds = selected.map((candidate) => candidate.id).toSet();
    final pending = await _notifications.pendingNotificationRequests();
    for (final item in pending) {
      if (_isEventReminder(item.id) && !desiredIds.contains(item.id)) {
        await _notifications.cancel(id: item.id);
      }
    }

    for (final candidate in selected) {
      await _notifications.zonedSchedule(
        id: candidate.id,
        title: candidate.title,
        body: candidate.body,
        scheduledDate: timezone.TZDateTime.from(
          candidate.scheduledAt,
          timezone.UTC,
        ),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'event_reminders',
            'Pengingat Jadwal dan Tugas',
            channelDescription:
                'Pengingat sebelum jadwal dimulai atau deadline tugas.',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  Future<void> cancelAll() async {
    if (!_supportsNotifications) return;
    await initialize();
    await _cancelScheduledEventReminders();
  }

  Future<void> _cancelScheduledEventReminders() async {
    final pending = await _notifications.pendingNotificationRequests();
    for (final item in pending) {
      if (_isEventReminder(item.id)) {
        await _notifications.cancel(id: item.id);
      }
    }
  }

  bool get _supportsNotifications =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool _isEventReminder(int id) =>
      (id & _notificationIdMask) == _notificationIdPrefix;

  String _requireUserId() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }
    return userId;
  }
}
