import 'package:flutter_test/flutter_test.dart';
import 'package:project_cc/features/attendance/models/attendance_models.dart';
import 'package:project_cc/features/calendar/models/calendar_event.dart';

void main() {
  group('AttendanceSummary', () {
    test('counts only completed sessions and applies absence preferences', () {
      final setting = CourseAttendanceSetting(
        id: 'setting-1',
        userId: 'user-1',
        scheduleId: 'schedule-1',
        courseName: 'Matematika',
        maxAbsences: 2,
        countPermissionAsAbsence: true,
        countSickAsAbsence: false,
        attendanceEnabled: true,
      );
      final dates = [
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
        DateTime(2026, 12, 3),
        DateTime(2026, 12, 4),
        DateTime(2026, 12, 5),
        DateTime(2026, 12, 6),
      ];
      final records = <DateTime, AttendanceRecord>{
        dates[0]: _record(dates[0], AttendanceStatus.present),
        dates[1]: _record(dates[1], AttendanceStatus.permission),
        dates[2]: _record(dates[2], AttendanceStatus.sick),
        dates[3]: _record(dates[3], AttendanceStatus.absent),
      };

      final summary = AttendanceSummary.calculate(
        occurrences: [
          for (final date in dates.take(4)) _event(date),
          _event(dates[4]),
          _event(dates[5], endTime: '11:00'),
          _event(dates[4], isCancelled: true),
        ],
        recordsByDate: records,
        setting: setting,
        now: DateTime(2026, 12, 5, 12),
      );

      expect(summary.present, 1);
      expect(summary.permission, 1);
      expect(summary.sick, 1);
      expect(summary.absent, 1);
      expect(summary.pending, 1);
      expect(summary.totalRecorded, 4);
      expect(summary.countedAbsences, 2);
      expect(summary.remainingAbsences, 0);
    });

    test('parses persisted attendance status values', () {
      expect(
        AttendanceStatusDetails.parse('permission'),
        AttendanceStatus.permission,
      );
      expect(
        () => AttendanceStatusDetails.parse('unknown'),
        throwsFormatException,
      );
    });
  });
}

AttendanceRecord _record(DateTime date, AttendanceStatus status) {
  return AttendanceRecord(
    id: 'record-${date.day}',
    courseSettingId: 'setting-1',
    userId: 'user-1',
    classDate: date,
    status: status,
  );
}

CalendarEvent _event(
  DateTime date, {
  String endTime = '10:00',
  bool isCancelled = false,
}) {
  return CalendarEvent(
    scheduleId: 'schedule-1',
    groupId: 'group-1',
    groupName: 'Group',
    title: 'Class',
    date: date,
    startTime: '09:00',
    endTime: endTime,
    isCancelled: isCancelled,
  );
}
