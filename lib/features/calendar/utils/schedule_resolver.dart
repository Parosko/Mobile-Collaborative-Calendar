import '../models/calendar_event.dart';
import '../models/group_schedule.dart';
import '../models/schedule_change.dart';

// Hitung kemunculan jadwal berulang + pengecualiannya per tanggal
class ScheduleResolver {
  ScheduleResolver._();

  static DateTime dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static Map<DateTime, List<CalendarEvent>> resolveForRange({
    required List<GroupSchedule> schedules,
    required List<ScheduleChange> changes,
    required DateTime rangeStart,
    required DateTime rangeEnd,
  }) {
    final start = dateOnly(rangeStart);
    final end = dateOnly(rangeEnd);
    final eventsByDay = <DateTime, List<CalendarEvent>>{};

    final scheduleById = {for (final s in schedules) s.id: s};

    // Index perubahan berdasarkan (scheduleId, originalDate)
    final changeByScheduleAndOriginal = <String, ScheduleChange>{};
    for (final change in changes) {
      final key = _changeKey(change.scheduleId, change.originalDate);
      changeByScheduleAndOriginal[key] = change;
    }

    // 1. Expand jadwal mingguan pada rentang tanggal
    for (
      var day = start;
      !day.isAfter(end);
      day = day.add(const Duration(days: 1))
    ) {
      // Dart weekday (1..7) -> PostgreSQL day_of_week (0..6)
      final dow = day.weekday % 7;

      for (final schedule in schedules) {
        final occursOnDay = schedule.isRecurring
            ? schedule.effectiveDaysOfWeek.contains(dow)
            : dateOnly(schedule.startsOn) == day;
        if (!occursOnDay) continue;
        if (day.isBefore(schedule.startsOn)) continue;
        if (schedule.endsOn != null && day.isAfter(schedule.endsOn!)) continue;
        final scheduleDayTime = schedule.timeForDay(dow);

        final change =
            changeByScheduleAndOriginal[_changeKey(schedule.id, day)];

        if (change != null) {
          if (change.isCancelled) {
            eventsByDay
                .putIfAbsent(day, () => [])
                .add(
                  CalendarEvent(
                    scheduleId: schedule.id,
                    groupId: schedule.groupId,
                    groupName: schedule.groupName,
                    title: schedule.title,
                    date: day,
                    startTime: scheduleDayTime.startTime,
                    endTime: scheduleDayTime.endTime,
                    description: schedule.description,
                    location: schedule.location,
                    isPrivate: schedule.isPrivate,
                    isCancelled: true,
                    note: change.note,
                  ),
                );
            continue;
          }

          // Kalau dipindah ke tanggal lain, nanti ditambahkan di langkah 2
          final movedToAnotherDay =
              change.newDate != null && change.newDate != day;
          if (movedToAnotherDay) continue;

          eventsByDay
              .putIfAbsent(day, () => [])
              .add(
                CalendarEvent(
                  scheduleId: schedule.id,
                  groupId: schedule.groupId,
                  groupName: schedule.groupName,
                  title: schedule.title,
                  date: day,
                  startTime: change.newStartTime ?? scheduleDayTime.startTime,
                  endTime: change.newEndTime ?? scheduleDayTime.endTime,
                  description: schedule.description,
                  location: change.newLocation ?? schedule.location,
                  isPrivate: schedule.isPrivate,
                  isRescheduled: true,
                  note: change.note,
                ),
              );
          continue;
        }

        eventsByDay
            .putIfAbsent(day, () => [])
            .add(
              CalendarEvent(
                scheduleId: schedule.id,
                groupId: schedule.groupId,
                groupName: schedule.groupName,
                title: schedule.title,
                date: day,
                startTime: scheduleDayTime.startTime,
                endTime: scheduleDayTime.endTime,
                description: schedule.description,
                location: schedule.location,
                isPrivate: schedule.isPrivate,
              ),
            );
      }
    }

    // 2. Tambahkan jadwal pengganti/pindahan yang newDate-nya masuk rentang
    for (final change in changes) {
      if (change.isCancelled || change.newDate == null) continue;
      final targetDay = dateOnly(change.newDate!);
      if (targetDay == dateOnly(change.originalDate)) continue;
      if (targetDay.isBefore(start) || targetDay.isAfter(end)) continue;

      final schedule = scheduleById[change.scheduleId];
      if (schedule == null) continue;
      final originalWeekday = change.originalDate.weekday % 7;
      final originalDayTime = schedule.timeForDay(originalWeekday);

      eventsByDay
          .putIfAbsent(targetDay, () => [])
          .add(
            CalendarEvent(
              scheduleId: schedule.id,
              groupId: schedule.groupId,
              groupName: schedule.groupName,
              title: schedule.title,
              date: targetDay,
              startTime: change.newStartTime ?? originalDayTime.startTime,
              endTime: change.newEndTime ?? originalDayTime.endTime,
              description: schedule.description,
              location: change.newLocation ?? schedule.location,
              isPrivate: schedule.isPrivate,
              isRescheduled: true,
              note: change.note,
            ),
          );
    }

    for (final list in eventsByDay.values) {
      list.sort((a, b) => a.startTime.compareTo(b.startTime));
    }

    return eventsByDay;
  }

  static String _changeKey(String scheduleId, DateTime date) {
    final d = dateOnly(date);
    return '$scheduleId|${d.year}-${d.month}-${d.day}';
  }
}
