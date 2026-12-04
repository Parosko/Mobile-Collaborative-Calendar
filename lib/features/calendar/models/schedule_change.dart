// Model tabel public.schedule_changes (pembatalan / pindah jadwal)
class ScheduleChange {
  const ScheduleChange({
    required this.id,
    required this.scheduleId,
    required this.originalDate,
    required this.changeType,
    this.newDate,
    this.newStartTime,
    this.newEndTime,
    this.newLocation,
    this.newTitle,
    this.newDescription,
    this.isPrivate = false,
    this.note,
    this.updatedAt,
  });

  final String id;
  final String scheduleId;
  final DateTime originalDate;
  final String changeType;
  final DateTime? newDate;
  final String? newStartTime;
  final String? newEndTime;
  final String? newLocation;
  final String? newTitle;
  final String? newDescription;
  final bool isPrivate;
  final String? note;
  final DateTime? updatedAt;

  bool get isCancelled {
    final normalized = changeType.toLowerCase();
    return normalized == 'cancelled' || normalized == 'canceled';
  }

  factory ScheduleChange.fromMap(Map<String, dynamic> map) {
    return ScheduleChange(
      id: map['id'] as String,
      scheduleId: map['schedule_id'] as String,
      originalDate: _parseDateOnly(map['original_date']) ?? DateTime.now(),
      changeType: (map['change_type'] as String?) ?? '',
      newDate: _parseDateOnly(map['new_date']),
      newStartTime: _normalizeTime(map['new_start_time'] as String?),
      newEndTime: _normalizeTime(map['new_end_time'] as String?),
      newLocation: map['new_location'] as String?,
      newTitle: map['new_title'] as String?,
      newDescription: map['new_description'] as String?,
      isPrivate: _parseIsPrivate(map['is_private']),
      note: map['note'] as String?,
      updatedAt: _parseDateTime(map['updated_at']),
    );
  }

  static String? _normalizeTime(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    if (parts.length >= 2) {
      return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
    }
    return raw;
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

  static DateTime? _parseDateTime(Object? value) {
    if (value == null) return null;
    return value is DateTime ? value : DateTime.tryParse('$value');
  }

  static DateTime? _parseDateOnly(Object? value) {
    if (value == null) return null;
    final parsed = value is DateTime ? value : DateTime.tryParse('$value');
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }
}
