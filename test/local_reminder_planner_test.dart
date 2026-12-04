import 'package:flutter_test/flutter_test.dart';
import 'package:project_cc/features/notifications/services/event_reminder_service.dart';
import 'package:project_cc/features/notifications/services/local_reminder_planner.dart';

void main() {
  group('LocalReminderPlanner', () {
    test('creates schedule reminders 24 hours and 2 hours before start', () {
      final startAt = DateTime(2026, 6, 10, 10);
      final reminders = LocalReminderPlanner.forSchedule(
        scheduleId: 'schedule-1',
        title: 'Kalkulus',
        date: startAt,
        startTime: '10:00:00',
        now: DateTime(2026, 6, 8, 9),
      );

      expect(reminders, hasLength(2));
      expect(reminders[0].scheduledAt, DateTime(2026, 6, 9, 10));
      expect(reminders[1].scheduledAt, DateTime(2026, 6, 10, 8));
      expect(reminders[0].id, isNot(reminders[1].id));
      expect(
        reminders.every(
          (reminder) => reminder.id >= 0 && reminder.id <= 0x7fffffff,
        ),
        isTrue,
      );
      expect(
        reminders.every((reminder) => reminder.body.contains('Kalkulus')),
        isTrue,
      );
    });

    test('omits reminder times that have already passed', () {
      final deadline = DateTime(2026, 6, 10, 10);
      final reminders = LocalReminderPlanner.forTask(
        taskId: 'task-1',
        title: 'Laporan',
        deadline: deadline,
        now: DateTime(2026, 6, 9, 22),
      );

      expect(reminders, hasLength(1));
      expect(reminders.single.scheduledAt, DateTime(2026, 6, 10, 8));
      expect(reminders.single.title, 'Pengingat Tugas');
    });

    test('rejects invalid schedule start times', () {
      expect(
        () => LocalReminderPlanner.forSchedule(
          scheduleId: 'schedule-1',
          title: 'Kalkulus',
          date: DateTime(2026, 6, 10),
          startTime: '25:00',
          now: DateTime(2026, 6, 8),
        ),
        throwsFormatException,
      );
    });
  });

  test('ReminderPreferences reads booleans from Supabase rows', () {
    final preferences = ReminderPreferences.fromMap({
      'schedule_reminders_enabled': true,
      'task_reminders_enabled': false,
    });

    expect(preferences.scheduleRemindersEnabled, isTrue);
    expect(preferences.taskRemindersEnabled, isFalse);
    expect(preferences.hasEventReminders, isTrue);
  });
}
