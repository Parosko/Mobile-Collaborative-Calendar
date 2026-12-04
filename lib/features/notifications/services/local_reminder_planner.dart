class LocalReminderCandidate {
  const LocalReminderCandidate({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
  });

  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
}

class LocalReminderPlanner {
  LocalReminderPlanner._();

  static const _notificationIdPrefix = 0x20000000;
  static const _notificationIdMask = 0x1fffffff;
  static const reminderOffsetsMinutes = [24 * 60, 2 * 60];

  static List<LocalReminderCandidate> forSchedule({
    required String scheduleId,
    required String title,
    required DateTime date,
    required String startTime,
    required DateTime now,
  }) {
    final parts = startTime.split(':');
    final hour = int.tryParse(parts.first);
    final minute = parts.length > 1 ? int.tryParse(parts[1]) : 0;
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      throw FormatException('Waktu mulai jadwal tidak valid: $startTime');
    }

    final startAt = DateTime(date.year, date.month, date.day, hour, minute);
    final normalizedTitle = title.trim();
    return [
      for (final offset in reminderOffsetsMinutes)
        if (startAt.subtract(Duration(minutes: offset)).isAfter(now))
          LocalReminderCandidate(
            id: _notificationId('schedule', scheduleId, startAt, offset),
            title: 'Pengingat Jadwal',
            body: '"$normalizedTitle" dimulai dalam ${_offsetLabel(offset)}.',
            scheduledAt: startAt.subtract(Duration(minutes: offset)),
          ),
    ];
  }

  static List<LocalReminderCandidate> forTask({
    required String taskId,
    required String title,
    required DateTime deadline,
    required DateTime now,
  }) {
    final normalizedDeadline = deadline.toLocal();
    final normalizedTitle = title.trim();
    return [
      for (final offset in reminderOffsetsMinutes)
        if (normalizedDeadline.subtract(Duration(minutes: offset)).isAfter(now))
          LocalReminderCandidate(
            id: _notificationId('task', taskId, normalizedDeadline, offset),
            title: 'Pengingat Tugas',
            body: 'Deadline "$normalizedTitle" dalam ${_offsetLabel(offset)}.',
            scheduledAt: normalizedDeadline.subtract(Duration(minutes: offset)),
          ),
    ];
  }

  static int _notificationId(
    String type,
    String entityId,
    DateTime eventAt,
    int minutesBefore,
  ) {
    final value = '$type|$entityId|${eventAt.toIso8601String()}|$minutesBefore';
    var hash = 0;
    for (final codeUnit in value.codeUnits) {
      hash = (hash * 31 + codeUnit) & _notificationIdMask;
    }
    return _notificationIdPrefix | hash;
  }

  static String _offsetLabel(int minutes) {
    if (minutes % 60 == 0) {
      return '${minutes ~/ 60} jam';
    }
    return '$minutes menit';
  }
}
