import 'dart:convert';

class ScheduleDayTime {
  const ScheduleDayTime({
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    this.location,
  });

  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final String? location;
}

// Model tabel public.schedules
class GroupSchedule {
  const GroupSchedule({
    required this.id,
    required this.groupId,
    required this.title,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.startsOn,
    this.groupName = '',
    this.createdBy = '',
    this.description,
    this.location,
    this.endsOn,
    List<int>? daysOfWeek,
    this.isRecurring = true,
    this.isPrivate = false,
    this.dayTimes = const [],
    this.version = 1,
  }) : daysOfWeek = daysOfWeek ?? const [];

  final String id;
  final String groupId;
  final String groupName;
  final String createdBy;
  final String title;
  final String? description;
  final String? location;
  // 0 = Minggu .. 6 = Sabtu (sesuai PostgreSQL)
  final int dayOfWeek;
  final List<int> daysOfWeek;
  final bool isRecurring;
  final bool isPrivate;
  final List<ScheduleDayTime> dayTimes;
  final String startTime;
  final String endTime;
  final DateTime startsOn;
  final DateTime? endsOn;
  final int version;

  List<int> get effectiveDaysOfWeek =>
      daysOfWeek.isEmpty ? [dayOfWeek] : daysOfWeek;

  ScheduleDayTime timeForDay(int dayOfWeek) {
    for (final dayTime in dayTimes) {
      if (dayTime.dayOfWeek == dayOfWeek) return dayTime;
    }
    return ScheduleDayTime(
      dayOfWeek: dayOfWeek,
      startTime: startTime,
      endTime: endTime,
      location: location,
    );
  }

  factory GroupSchedule.fromMap(
    Map<String, dynamic> map, {
    String groupName = '',
  }) {
    final dayOfWeek = (map['day_of_week'] as num).toInt();
    return GroupSchedule(
      id: map['id'] as String,
      groupId: map['group_id'] as String,
      groupName: groupName,
      createdBy: (map['created_by'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      description: map['description'] as String?,
      location: map['location'] as String?,
      dayOfWeek: dayOfWeek,
      daysOfWeek: _parseDaysOfWeek(map['days_of_week'], dayOfWeek),
      isRecurring: _parseIsRecurring(map['is_recurring']),
      isPrivate: _parseIsPrivate(map['is_private']),
      dayTimes: parseDayTimes(map['day_times']),
      startTime: _normalizeTime((map['start_time'] as String?) ?? '00:00'),
      endTime: _normalizeTime((map['end_time'] as String?) ?? '00:00'),
      startsOn: _parseDateOnly(map['starts_on']) ?? DateTime.now(),
      endsOn: _parseDateOnly(map['ends_on']),
      version: (map['version'] as num?)?.toInt() ?? 1,
    );
  }

  static List<int> _parseDaysOfWeek(Object? raw, int fallback) {
    if (raw == null) return [fallback];
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! List) return [fallback];
    final days = decoded
        .whereType<num>()
        .map((day) => day.toInt())
        .where((day) => day >= 0 && day <= 6)
        .toSet()
        .toList();
    return days.isEmpty ? [fallback] : days;
  }

  static List<ScheduleDayTime> parseDayTimes(Object? raw) {
    if (raw == null) return const [];
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! List) {
      throw const FormatException('Nilai day_times harus berupa daftar.');
    }
    return decoded.map((entry) {
      if (entry is! Map) {
        throw const FormatException('Data waktu jadwal per hari tidak valid.');
      }
      final map = Map<String, dynamic>.from(entry);
      final dayOfWeek = (map['day_of_week'] as num).toInt();
      if (dayOfWeek < 0 || dayOfWeek > 6) {
        throw FormatException('Hari jadwal tidak valid: $dayOfWeek');
      }
      final rawLocation = (map['location'] as String?)?.trim();
      return ScheduleDayTime(
        dayOfWeek: dayOfWeek,
        startTime: _normalizeTime(map['start_time'] as String),
        endTime: _normalizeTime(map['end_time'] as String),
        location: rawLocation == null || rawLocation.isEmpty
            ? null
            : rawLocation,
      );
    }).toList();
  }

  static bool _parseIsRecurring(Object? raw) {
    if (raw == null) return true;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is String) {
      final parsed = bool.tryParse(raw);
      if (parsed != null) return parsed;
      if (raw == '1') return true;
      if (raw == '0') return false;
    }
    throw FormatException('Nilai is_recurring tidak valid: $raw');
  }

  static bool _parseIsPrivate(Object? raw) {
    if (raw == null) return false;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is String) {
      final parsed = bool.tryParse(raw);
      if (parsed != null) return parsed;
      if (raw == '1') return true;
      if (raw == '0') return false;
    }
    throw FormatException('Nilai is_private tidak valid: $raw');
  }

  static String _normalizeTime(String raw) {
    final parts = raw.split(':');
    if (parts.length >= 2) {
      return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
    }
    return raw;
  }

  static DateTime? _parseDateOnly(Object? value) {
    if (value == null) return null;
    final parsed = value is DateTime ? value : DateTime.tryParse('$value');
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }
}
