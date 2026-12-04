import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as timezone;

import '../../../core/database/cache_schema.dart';
import '../../../core/database/supabase_service.dart';
import '../../calendar/models/group_schedule.dart';
import '../../calendar/models/schedule_change.dart';
import '../../calendar/models/schedule_revision.dart';
import '../../calendar/utils/schedule_resolver.dart';

class AttendanceReminderService {
  AttendanceReminderService._();

  static final AttendanceReminderService instance =
      AttendanceReminderService._();

  static const _notificationIdPrefix = 0x40000000;
  static const _notificationIdMask = 0x3fffffff;
  static const _daysToSchedule = 30;
  static const _maxScheduledReminders = 60;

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
      throw StateError('Notifikasi lokal gagal diinisialisasi.');
    }
    _initialized = true;
  }

  Future<bool> requestPermission() async {
    await initialize();
    if (!_supportsNotifications) return false;

    if (defaultTargetPlatform == TargetPlatform.android) {
      return await _notifications
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }

    return await _notifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true) ??
        false;
  }

  Future<void> syncForCurrentUser({
    int maxScheduledReminders = _maxScheduledReminders,
  }) async {
    if (maxScheduledReminders < 0 ||
        maxScheduledReminders > _maxScheduledReminders) {
      throw ArgumentError.value(
        maxScheduledReminders,
        'maxScheduledReminders',
        'Batas pengingat tidak valid.',
      );
    }
    await initialize();
    if (!_supportsNotifications) return;

    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }

    final settingRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableCourseSettings)
          .select('id, schedule_id')
          .eq('user_id', userId)
          .eq('attendance_enabled', true),
    );
    final settingByScheduleId = <String, String>{
      for (final setting in settingRows)
        if (setting['schedule_id'] != null)
          setting['schedule_id'] as String: setting['id'] as String,
    };
    if (settingByScheduleId.isEmpty) {
      await _cancelScheduledAttendanceReminders();
      return;
    }

    final scheduleIds = settingByScheduleId.keys.toList();
    final scheduleRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableSchedules)
          .select(
            'id, group_id, title, description, location, day_of_week, '
            'days_of_week, day_times, is_recurring, start_time, end_time, '
            'starts_on, ends_on, is_private, created_by, version',
          )
          .inFilter('id', scheduleIds),
    );
    final schedules = scheduleRows.map(GroupSchedule.fromMap).toList();
    if (schedules.isEmpty) {
      await _cancelScheduledAttendanceReminders();
      return;
    }

    final activeScheduleIds = schedules.map((schedule) => schedule.id).toList();
    final changeRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableScheduleChanges)
          .select(
            'id, schedule_id, original_date, change_type, new_date, '
            'new_start_time, new_end_time, new_location, new_title, '
            'new_description, is_private, note, updated_at',
          )
          .inFilter('schedule_id', activeScheduleIds),
    );
    final changes = changeRows.map(ScheduleChange.fromMap).toList();
    final revisionRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableScheduleRevisions)
          .select()
          .inFilter('schedule_id', activeScheduleIds),
    );
    final revisions = revisionRows.map(ScheduleRevision.fromMap).toList();

    final now = DateTime.now();
    final today = ScheduleResolver.dateOnly(now);
    final through = today.add(const Duration(days: _daysToSchedule));
    final records = await _client
        .from(CacheSchema.tableAttendance)
        .select('course_setting_id, class_date')
        .eq('user_id', userId)
        .inFilter(
          'course_setting_id',
          settingByScheduleId.values.toSet().toList(),
        )
        .gte('class_date', _dateString(today))
        .lte('class_date', _dateString(through));
    final recorded = {
      for (final record in records)
        '${record['course_setting_id']}|${record['class_date']}',
    };

    final resolved = ScheduleResolver.resolveForRange(
      schedules: schedules,
      changes: changes,
      revisions: revisions,
      rangeStart: today,
      rangeEnd: through,
    );
    final reminders = <_AttendanceReminder>[];
    for (final dailyEvents in resolved.values) {
      for (final event in dailyEvents) {
        if (event.isCancelled) continue;
        final settingId = settingByScheduleId[event.scheduleId];
        if (settingId == null ||
            recorded.contains('$settingId|${_dateString(event.date)}')) {
          continue;
        }
        final scheduledDate = _notificationTime(event.date, event.endTime);
        if (!scheduledDate.isAfter(now)) continue;
        reminders.add(
          _AttendanceReminder(
            id: _notificationId(event.scheduleId, event.date),
            scheduleId: event.scheduleId,
            scheduledDate: scheduledDate,
            title: event.title,
            date: event.date,
            isRead: false,
          ),
        );
      }
    }

    reminders.sort(
      (left, right) => left.scheduledDate.compareTo(right.scheduledDate),
    );
    final selected = reminders.take(maxScheduledReminders).toList();
    final desiredIds = selected.map((reminder) => reminder.id).toSet();
    final pending = await _notifications.pendingNotificationRequests();
    for (final item in pending) {
      if (_isAttendanceNotification(item.id) && !desiredIds.contains(item.id)) {
        await _notifications.cancel(id: item.id);
      }
    }

    for (final reminder in selected) {
      await _notifications.zonedSchedule(
        id: reminder.id,
        title: 'Catat kehadiran',
        body:
            '${reminder.title} selesai (${_dateString(reminder.date)}). '
            'Buka folder semester > Kehadiran.',
        scheduledDate: timezone.TZDateTime.from(
          reminder.scheduledDate,
          timezone.UTC,
        ),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'attendance_reminders',
            'Pengingat Kehadiran',
            channelDescription: 'Pengingat untuk mencatat kehadiran kelas.',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  Future<bool> hasUnreadAttendanceReminders({
    required List<GroupSchedule> schedules,
    required List<ScheduleChange> changes,
    List<ScheduleRevision> revisions = const [],
  }) async {
    final unreadScheduleIds = await fetchUnreadAttendanceReminderScheduleIds(
      schedules: schedules,
      changes: changes,
      revisions: revisions,
    );
    return unreadScheduleIds.isNotEmpty;
  }

  Future<Set<String>> fetchUnreadAttendanceReminderScheduleIds({
    required List<GroupSchedule> schedules,
    required List<ScheduleChange> changes,
    List<ScheduleRevision> revisions = const [],
  }) async {
    final reminders = await _dueAttendanceReminders(
      schedules,
      changes,
      revisions,
    );
    return {
      for (final reminder in reminders)
        if (!reminder.isRead) reminder.scheduleId,
    };
  }

  Future<void> markDueAttendanceRemindersRead({
    required List<GroupSchedule> schedules,
    required List<ScheduleChange> changes,
    List<ScheduleRevision> revisions = const [],
  }) async {
    final reminders = await _dueAttendanceReminders(
      schedules,
      changes,
      revisions,
    );
    final unread = reminders.where((reminder) => !reminder.isRead).toList();
    if (unread.isEmpty) return;

    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }

    final readAt = DateTime.now().toUtc().toIso8601String();
    await _client.from('attendance_reminder_reads').upsert([
      for (final reminder in unread)
        {
          'user_id': userId,
          'schedule_id': reminder.scheduleId,
          'class_date': _dateString(reminder.date),
          'read_at': readAt,
        },
    ], onConflict: 'user_id,schedule_id,class_date');
  }

  Future<List<_AttendanceReminder>> _dueAttendanceReminders(
    List<GroupSchedule> schedules,
    List<ScheduleChange> changes,
    List<ScheduleRevision> revisions,
  ) async {
    if (schedules.isEmpty) return const [];

    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Sesi login tidak ditemukan. Silakan login ulang.');
    }

    final scheduleIds = schedules.map((schedule) => schedule.id).toList();
    final settingRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableCourseSettings)
          .select('id, schedule_id')
          .eq('user_id', userId)
          .eq('attendance_enabled', true)
          .inFilter('schedule_id', scheduleIds),
    );
    final settingByScheduleId = <String, String>{
      for (final setting in settingRows)
        if (setting['schedule_id'] != null)
          setting['schedule_id'] as String: setting['id'] as String,
    };
    if (settingByScheduleId.isEmpty) return const [];

    final activeSchedules = schedules
        .where((schedule) => settingByScheduleId.containsKey(schedule.id))
        .toList();
    final earliestStart = activeSchedules
        .map((schedule) => ScheduleResolver.dateOnly(schedule.startsOn))
        .reduce((left, right) => left.isBefore(right) ? left : right);
    final now = DateTime.now();
    final today = ScheduleResolver.dateOnly(now);
    if (earliestStart.isAfter(today)) return const [];

    final activeScheduleIds = activeSchedules
        .map((schedule) => schedule.id)
        .toList();
    final activeChanges = changes
        .where((change) => settingByScheduleId.containsKey(change.scheduleId))
        .toList();
    final resolved = ScheduleResolver.resolveForRange(
      schedules: activeSchedules,
      changes: activeChanges,
      revisions: revisions
          .where(
            (revision) => settingByScheduleId.containsKey(revision.scheduleId),
          )
          .toList(),
      rangeStart: earliestStart,
      rangeEnd: today,
    );
    final settingIds = settingByScheduleId.values.toSet().toList();
    final recordRows = List<Map<String, dynamic>>.from(
      await _client
          .from(CacheSchema.tableAttendance)
          .select('course_setting_id, class_date')
          .eq('user_id', userId)
          .inFilter('course_setting_id', settingIds)
          .gte('class_date', _dateString(earliestStart))
          .lte('class_date', _dateString(today)),
    );
    final recorded = {
      for (final record in recordRows)
        '${record['course_setting_id']}|${record['class_date']}',
    };
    final readRows = List<Map<String, dynamic>>.from(
      await _client
          .from('attendance_reminder_reads')
          .select('schedule_id, class_date')
          .eq('user_id', userId)
          .inFilter('schedule_id', activeScheduleIds)
          .gte('class_date', _dateString(earliestStart))
          .lte('class_date', _dateString(today)),
    );
    final readKeys = {
      for (final read in readRows)
        '${read['schedule_id']}|${read['class_date']}',
    };

    final reminders = <_AttendanceReminder>[];
    for (final dailyEvents in resolved.values) {
      for (final event in dailyEvents) {
        if (event.isCancelled) continue;
        final settingId = settingByScheduleId[event.scheduleId];
        final key = '${event.scheduleId}|${_dateString(event.date)}';
        if (settingId == null ||
            recorded.contains('$settingId|${_dateString(event.date)}')) {
          continue;
        }

        final scheduledDate = _notificationTime(event.date, event.endTime);
        if (scheduledDate.isAfter(now)) continue;
        reminders.add(
          _AttendanceReminder(
            id: _notificationId(event.scheduleId, event.date),
            scheduleId: event.scheduleId,
            scheduledDate: scheduledDate,
            title: event.title,
            date: event.date,
            isRead: readKeys.contains(key),
          ),
        );
      }
    }
    return reminders;
  }

  Future<void> cancelAll() async {
    if (!_supportsNotifications) return;
    await initialize();
    await _cancelScheduledAttendanceReminders();
  }

  Future<void> _cancelScheduledAttendanceReminders() async {
    final pending = await _notifications.pendingNotificationRequests();
    for (final item in pending) {
      if (_isAttendanceNotification(item.id)) {
        await _notifications.cancel(id: item.id);
      }
    }
  }

  bool get _supportsNotifications =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool _isAttendanceNotification(int id) =>
      (id & 0xC0000000) == _notificationIdPrefix;

  int _notificationId(String scheduleId, DateTime date) {
    final value = '$scheduleId|${_dateString(date)}';
    var hash = 0;
    for (final codeUnit in value.codeUnits) {
      hash = (hash * 31 + codeUnit) & _notificationIdMask;
    }
    return _notificationIdPrefix | hash;
  }

  DateTime _notificationTime(DateTime date, String endTime) {
    final parts = endTime.split(':');
    final hour = int.tryParse(parts.first) ?? 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return DateTime(
      date.year,
      date.month,
      date.day,
      hour,
      minute,
    ).add(const Duration(minutes: 15));
  }

  String _dateString(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class _AttendanceReminder {
  const _AttendanceReminder({
    required this.id,
    required this.scheduleId,
    required this.scheduledDate,
    required this.title,
    required this.date,
    required this.isRead,
  });

  final int id;
  final String scheduleId;
  final DateTime scheduledDate;
  final String title;
  final DateTime date;
  final bool isRead;
}
