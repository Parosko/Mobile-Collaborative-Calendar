import '../models/calendar_event.dart';
import '../models/group_schedule.dart';
import '../models/schedule_change.dart';
import '../models/schedule_revision.dart';

class ScheduleResolver {
  ScheduleResolver._();

  static DateTime dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static Map<DateTime, List<CalendarEvent>> resolveForRange({
    required List<GroupSchedule> schedules,
    required List<ScheduleChange> changes,
    List<ScheduleRevision> revisions = const [],
    required DateTime rangeStart,
    required DateTime rangeEnd,
  }) {
    final start = dateOnly(rangeStart);
    final end = dateOnly(rangeEnd);
    final eventsByDay = <DateTime, List<CalendarEvent>>{};
    final scheduleById = {
      for (final schedule in schedules) schedule.id: schedule,
    };
    final revisionsBySchedule = <String, List<ScheduleRevision>>{};
    for (final revision in revisions) {
      revisionsBySchedule
          .putIfAbsent(revision.scheduleId, () => [])
          .add(revision);
    }
    for (final scheduleRevisions in revisionsBySchedule.values) {
      scheduleRevisions.sort(
        (a, b) => a.effectiveFrom.compareTo(b.effectiveFrom),
      );
    }

    final changeByScheduleAndOriginal = <String, ScheduleChange>{};
    for (final change in changes) {
      changeByScheduleAndOriginal[_changeKey(
            change.scheduleId,
            change.originalDate,
          )] =
          change;
    }

    for (
      var day = start;
      !day.isAfter(end);
      day = day.add(const Duration(days: 1))
    ) {
      final dow = day.weekday % 7;

      for (final schedule in schedules) {
        final version = _versionForDate(
          schedule,
          day,
          revisionsBySchedule[schedule.id] ?? const [],
        );
        if (version == null || !version.isActiveOn(day)) continue;

        final occursOnDay = version.isRecurring
            ? version.daysOfWeek.contains(dow)
            : dateOnly(version.startsOn) == day;
        if (!occursOnDay) continue;

        final scheduleDayTime = version.timeForDay(dow);
        final change =
            changeByScheduleAndOriginal[_changeKey(schedule.id, day)];
        final revisionOnDay = (revisionsBySchedule[schedule.id] ?? const [])
            .where((revision) => dateOnly(revision.effectiveFrom) == day)
            .firstOrNull;
        final effectiveChange =
            revisionOnDay != null &&
                _revisionSupersedesChange(revisionOnDay, change)
            ? null
            : change;
        if (effectiveChange != null) {
          if (effectiveChange.isCancelled) {
            _addEvent(
              eventsByDay,
              day,
              schedule,
              version,
              title: effectiveChange.newTitle ?? version.title,
              description:
                  effectiveChange.newDescription ?? version.description,
              startTime: scheduleDayTime.startTime,
              endTime: scheduleDayTime.endTime,
              location:
                  effectiveChange.newLocation ??
                  scheduleDayTime.location ??
                  version.location,
              isCancelled: true,
              note: effectiveChange.note,
              originalDate: effectiveChange.originalDate,
              isPrivate: version.isPrivate || effectiveChange.isPrivate,
            );
            continue;
          }

          final movedToAnotherDay =
              effectiveChange.newDate != null &&
              dateOnly(effectiveChange.newDate!) != day;
          if (movedToAnotherDay) continue;

          _addEvent(
            eventsByDay,
            day,
            schedule,
            version,
            title: effectiveChange.newTitle ?? version.title,
            description: effectiveChange.newDescription ?? version.description,
            startTime:
                effectiveChange.newStartTime ?? scheduleDayTime.startTime,
            endTime: effectiveChange.newEndTime ?? scheduleDayTime.endTime,
            location:
                effectiveChange.newLocation ??
                scheduleDayTime.location ??
                version.location,
            isRescheduled: true,
            note: effectiveChange.note,
            originalDate: effectiveChange.originalDate,
            isPrivate: version.isPrivate || effectiveChange.isPrivate,
          );
          continue;
        }

        _addEvent(
          eventsByDay,
          day,
          schedule,
          version,
          title: version.title,
          description: version.description,
          startTime: scheduleDayTime.startTime,
          endTime: scheduleDayTime.endTime,
          location: scheduleDayTime.location ?? version.location,
        );
      }
    }

    for (final change in changes) {
      if (change.isCancelled || change.newDate == null) continue;
      final revisionOnOriginalDate =
          (revisionsBySchedule[change.scheduleId] ?? const [])
              .where(
                (revision) =>
                    dateOnly(revision.effectiveFrom) ==
                    dateOnly(change.originalDate),
              )
              .firstOrNull;
      if (revisionOnOriginalDate != null &&
          _revisionSupersedesChange(revisionOnOriginalDate, change)) {
        continue;
      }
      final targetDay = dateOnly(change.newDate!);
      if (targetDay == dateOnly(change.originalDate)) continue;
      if (targetDay.isBefore(start) || targetDay.isAfter(end)) continue;

      final schedule = scheduleById[change.scheduleId];
      if (schedule == null) continue;
      final version = _versionForDate(
        schedule,
        change.originalDate,
        revisionsBySchedule[schedule.id] ?? const [],
      );
      if (version == null || !version.isActiveOn(change.originalDate)) continue;
      final originalWeekday = change.originalDate.weekday % 7;
      final wasOccurrence = version.isRecurring
          ? version.daysOfWeek.contains(originalWeekday)
          : dateOnly(version.startsOn) == dateOnly(change.originalDate);
      if (!wasOccurrence) continue;
      final originalDayTime = version.timeForDay(originalWeekday);

      _addEvent(
        eventsByDay,
        targetDay,
        schedule,
        version,
        title: change.newTitle ?? version.title,
        description: change.newDescription ?? version.description,
        startTime: change.newStartTime ?? originalDayTime.startTime,
        endTime: change.newEndTime ?? originalDayTime.endTime,
        location:
            change.newLocation ?? originalDayTime.location ?? version.location,
        isRescheduled: true,
        note: change.note,
        originalDate: change.originalDate,
        isPrivate: version.isPrivate || change.isPrivate,
      );
    }

    for (final list in eventsByDay.values) {
      list.sort((a, b) => a.startTime.compareTo(b.startTime));
    }

    return eventsByDay;
  }

  static _ScheduleVersion? _versionForDate(
    GroupSchedule schedule,
    DateTime date,
    List<ScheduleRevision> revisions,
  ) {
    final day = dateOnly(date);
    ScheduleRevision? activeRevision;
    ScheduleRevision? nextRevision;
    for (final revision in revisions) {
      final effectiveFrom = dateOnly(revision.effectiveFrom);
      if (!effectiveFrom.isAfter(day)) {
        activeRevision = revision;
      } else {
        nextRevision = revision;
        break;
      }
    }

    if (activeRevision == null) {
      return _ScheduleVersion.fromSchedule(
        schedule,
        startsOn: schedule.startsOn,
        end: _earlierDate(
          schedule.endsOn,
          _dayBefore(nextRevision?.effectiveFrom),
        ),
      );
    }
    return _ScheduleVersion.fromRevision(
      schedule,
      activeRevision,
      startsOn: activeRevision.effectiveFrom,
      end: _earlierDate(
        activeRevision.endsOn,
        _dayBefore(nextRevision?.effectiveFrom),
      ),
    );
  }

  static DateTime? _dayBefore(DateTime? date) =>
      date == null ? null : dateOnly(date).subtract(const Duration(days: 1));

  static bool _revisionSupersedesChange(
    ScheduleRevision revision,
    ScheduleChange? change,
  ) {
    if (change == null) return true;
    final revisionUpdatedAt = revision.updatedAt;
    final changeUpdatedAt = change.updatedAt;
    if (revisionUpdatedAt == null) return changeUpdatedAt == null;
    if (changeUpdatedAt == null) return true;
    return !revisionUpdatedAt.isBefore(changeUpdatedAt);
  }

  static DateTime? _earlierDate(DateTime? first, DateTime? second) {
    if (first == null) return second;
    if (second == null) return first;
    return dateOnly(first).isBefore(dateOnly(second))
        ? dateOnly(first)
        : dateOnly(second);
  }

  static void _addEvent(
    Map<DateTime, List<CalendarEvent>> eventsByDay,
    DateTime date,
    GroupSchedule schedule,
    _ScheduleVersion version, {
    required String title,
    required String? description,
    required String startTime,
    required String endTime,
    required String? location,
    bool isCancelled = false,
    bool isRescheduled = false,
    String? note,
    DateTime? originalDate,
    bool? isPrivate,
  }) {
    eventsByDay
        .putIfAbsent(dateOnly(date), () => [])
        .add(
          CalendarEvent(
            scheduleId: schedule.id,
            groupId: schedule.groupId,
            groupName: schedule.groupName,
            title: title,
            date: dateOnly(date),
            startTime: startTime,
            endTime: endTime,
            description: description,
            location: location,
            isPrivate: isPrivate ?? version.isPrivate,
            isCancelled: isCancelled,
            isRescheduled: isRescheduled,
            note: note,
            originalDate: originalDate,
          ),
        );
  }

  static String _changeKey(String scheduleId, DateTime date) {
    final d = dateOnly(date);
    return '$scheduleId|${d.year}-${d.month}-${d.day}';
  }
}

class _ScheduleVersion {
  const _ScheduleVersion({
    required this.title,
    required this.description,
    required this.location,
    required this.daysOfWeek,
    required this.isRecurring,
    required this.timeForDay,
    required this.startsOn,
    required this.endsOn,
    required this.isPrivate,
  });

  final String title;
  final String? description;
  final String? location;
  final List<int> daysOfWeek;
  final bool isRecurring;
  final ScheduleDayTime Function(int dayOfWeek) timeForDay;
  final DateTime startsOn;
  final DateTime? endsOn;
  final bool isPrivate;

  bool isActiveOn(DateTime day) {
    final date = ScheduleResolver.dateOnly(day);
    if (date.isBefore(ScheduleResolver.dateOnly(startsOn))) return false;
    return endsOn == null || !date.isAfter(ScheduleResolver.dateOnly(endsOn!));
  }

  factory _ScheduleVersion.fromSchedule(
    GroupSchedule schedule, {
    required DateTime startsOn,
    required DateTime? end,
  }) {
    return _ScheduleVersion(
      title: schedule.title,
      description: schedule.description,
      location: schedule.location,
      daysOfWeek: schedule.effectiveDaysOfWeek,
      isRecurring: schedule.isRecurring,
      timeForDay: schedule.timeForDay,
      startsOn: startsOn,
      endsOn: end,
      isPrivate: schedule.isPrivate,
    );
  }

  factory _ScheduleVersion.fromRevision(
    GroupSchedule schedule,
    ScheduleRevision revision, {
    required DateTime startsOn,
    required DateTime? end,
  }) {
    return _ScheduleVersion(
      title: revision.title,
      description: revision.description,
      location: revision.location,
      daysOfWeek: revision.daysOfWeek,
      isRecurring: revision.isRecurring,
      timeForDay: revision.timeForDay,
      startsOn: startsOn,
      endsOn: end,
      isPrivate: schedule.isPrivate || revision.isPrivate,
    );
  }
}
