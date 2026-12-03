import '../../calendar/models/calendar_event.dart';

enum AttendanceStatus { present, permission, sick, absent }

extension AttendanceStatusDetails on AttendanceStatus {
  String get label => switch (this) {
    AttendanceStatus.present => 'Hadir',
    AttendanceStatus.permission => 'Izin',
    AttendanceStatus.sick => 'Sakit',
    AttendanceStatus.absent => 'Alpa',
  };

  String get databaseValue => name;

  static AttendanceStatus parse(String value) {
    return AttendanceStatus.values.firstWhere(
      (status) => status.databaseValue == value,
      orElse: () => throw FormatException('Status kehadiran tidak dikenal: $value'),
    );
  }
}

class CourseAttendanceSetting {
  const CourseAttendanceSetting({
    required this.id,
    required this.userId,
    required this.scheduleId,
    required this.courseName,
    required this.maxAbsences,
    required this.countPermissionAsAbsence,
    required this.countSickAsAbsence,
    required this.attendanceEnabled,
  });

  final String id;
  final String userId;
  final String scheduleId;
  final String courseName;
  final int maxAbsences;
  final bool countPermissionAsAbsence;
  final bool countSickAsAbsence;
  final bool attendanceEnabled;

  factory CourseAttendanceSetting.fromMap(Map<String, dynamic> map) {
    return CourseAttendanceSetting(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      scheduleId: map['schedule_id'] as String,
      courseName: map['course_name'] as String,
      maxAbsences: (map['max_absences'] as num).toInt(),
      countPermissionAsAbsence: _readBool(
        map['count_permission_as_absence'],
      ),
      countSickAsAbsence: _readBool(map['count_sick_as_absence']),
      attendanceEnabled: _readBool(map['attendance_enabled']),
    );
  }

  static bool _readBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) return value == 'true' || value == '1';
    return false;
  }
}

class AttendanceRecord {
  const AttendanceRecord({
    required this.id,
    required this.courseSettingId,
    required this.userId,
    required this.classDate,
    required this.status,
    this.note,
  });

  final String id;
  final String courseSettingId;
  final String userId;
  final DateTime classDate;
  final AttendanceStatus status;
  final String? note;

  factory AttendanceRecord.fromMap(Map<String, dynamic> map) {
    final date = DateTime.parse(map['class_date'] as String);
    return AttendanceRecord(
      id: map['id'] as String,
      courseSettingId: map['course_setting_id'] as String,
      userId: map['user_id'] as String,
      classDate: DateTime(date.year, date.month, date.day),
      status: AttendanceStatusDetails.parse(map['status'] as String),
      note: map['note'] as String?,
    );
  }
}

class AttendanceSummary {
  const AttendanceSummary({
    required this.present,
    required this.permission,
    required this.sick,
    required this.absent,
    required this.pending,
    required this.countedAbsences,
    required this.maxAbsences,
  });

  final int present;
  final int permission;
  final int sick;
  final int absent;
  final int pending;
  final int countedAbsences;
  final int maxAbsences;

  int get totalRecorded => present + permission + sick + absent;
  int get remainingAbsences => maxAbsences - countedAbsences;

  factory AttendanceSummary.calculate({
    required Iterable<CalendarEvent> occurrences,
    required Map<DateTime, AttendanceRecord> recordsByDate,
    required CourseAttendanceSetting setting,
    required DateTime now,
  }) {
    var present = 0;
    var permission = 0;
    var sick = 0;
    var absent = 0;
    var pending = 0;

    for (final occurrence in occurrences) {
      if (occurrence.isCancelled || !_hasEnded(occurrence, now)) continue;
      final date = DateTime(
        occurrence.date.year,
        occurrence.date.month,
        occurrence.date.day,
      );
      final record = recordsByDate[date];
      if (record == null) {
        pending++;
        continue;
      }
      switch (record.status) {
        case AttendanceStatus.present:
          present++;
        case AttendanceStatus.permission:
          permission++;
        case AttendanceStatus.sick:
          sick++;
        case AttendanceStatus.absent:
          absent++;
      }
    }

    final countedAbsences =
        absent +
        (setting.countPermissionAsAbsence ? permission : 0) +
        (setting.countSickAsAbsence ? sick : 0);
    return AttendanceSummary(
      present: present,
      permission: permission,
      sick: sick,
      absent: absent,
      pending: pending,
      countedAbsences: countedAbsences,
      maxAbsences: setting.maxAbsences,
    );
  }

  static bool _hasEnded(CalendarEvent event, DateTime now) {
    final time = event.endTime.split(':');
    final hour = int.tryParse(time.first) ?? 0;
    final minute = time.length > 1 ? int.tryParse(time[1]) ?? 0 : 0;
    final end = DateTime(
      event.date.year,
      event.date.month,
      event.date.day,
      hour,
      minute,
    );
    return !end.isAfter(now);
  }
}
