import 'dart:convert';

import 'group_schedule.dart';

class ScheduleRevision {
  const ScheduleRevision({
    required this.id,
    required this.scheduleId,
    required this.effectiveFrom,
    required this.title,
    required this.daysOfWeek,
    required this.isRecurring,
    this.description,
    this.location,
    this.endsOn,
    this.isPrivate = false,
    this.dayTimes = const [],
    this.startTime = '00:00',
    this.endTime = '00:00',
    this.updatedAt,
  });

  final String id;
  final String scheduleId;
  final DateTime effectiveFrom;
  final String title;
  final String? description;
  final String? location;
  final List<int> daysOfWeek;
  final bool isRecurring;
  final List<ScheduleDayTime> dayTimes;
  final String startTime;
  final String endTime;
  final DateTime? endsOn;
  final bool isPrivate;
  final DateTime? updatedAt;

  ScheduleDayTime timeForDay(int dayOfWeek) {
    for (final dayTime in dayTimes) {
      if (dayTime.dayOfWeek == dayOfWeek) return dayTime;
    }
    return ScheduleDayTime(
      dayOfWeek: dayOfWeek,
      startTime: startTime,
      endTime: endTime,
    );
  }

  factory ScheduleRevision.fromMap(Map<String, dynamic> map) {
    final daysOfWeek = _parseDaysOfWeek(map['days_of_week']);
    final effectiveFrom = _parseDateOnly(map['effective_from']);
    if (effectiveFrom == null) {
      throw const FormatException('Tanggal mulai revisi jadwal tidak valid.');
    }
    if (daysOfWeek.isEmpty) {
      throw const FormatException('Revisi jadwal harus memiliki hari.');
    }
    return ScheduleRevision(
      id: map['id'] as String,
      scheduleId: map['schedule_id'] as String,
      effectiveFrom: effectiveFrom,
      title: (map['title'] as String?) ?? '',
      description: map['description'] as String?,
      location: map['location'] as String?,
      daysOfWeek: daysOfWeek,
      isRecurring: _parseBool(map['is_recurring'], fallback: true),
      dayTimes: _parseDayTimes(map['day_times']),
      startTime: _normalizeTime((map['start_time'] as String?) ?? '00:00'),
      endTime: _normalizeTime((map['end_time'] as String?) ?? '00:00'),
      endsOn: _parseDateOnly(map['ends_on']),
      isPrivate: _parseBool(map['is_private'], fallback: false),
      updatedAt: _parseDateTime(map['updated_at']),
    );
  }

  static List<int> _parseDaysOfWeek(Object? raw) {
    if (raw == null) return const [];
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! List) {
      throw const FormatException('Nilai days_of_week harus berupa daftar.');
    }
    final days = <int>{};
    for (final item in decoded) {
      if (item is! num || item.toInt() < 0 || item.toInt() > 6) {
        throw const FormatException('Hari pada revisi jadwal tidak valid.');
      }
      days.add(item.toInt());
    }
    return days.toList();
  }

  static List<ScheduleDayTime> _parseDayTimes(Object? raw) {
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
      final day = (map['day_of_week'] as num).toInt();
      if (day < 0 || day > 6) {
        throw FormatException('Hari jadwal tidak valid: $day');
      }
      return ScheduleDayTime(
        dayOfWeek: day,
        startTime: _normalizeTime(map['start_time'] as String),
        endTime: _normalizeTime(map['end_time'] as String),
      );
    }).toList();
  }

  static bool _parseBool(Object? raw, {required bool fallback}) {
    if (raw == null) return fallback;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is String) {
      final value = bool.tryParse(raw);
      if (value != null) return value;
      if (raw == '1') return true;
      if (raw == '0') return false;
    }
    throw FormatException('Nilai boolean tidak valid: $raw');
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

  static DateTime? _parseDateTime(Object? value) {
    if (value == null) return null;
    return value is DateTime ? value : DateTime.tryParse('$value');
  }
}
