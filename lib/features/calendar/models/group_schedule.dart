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
    this.description,
    this.location,
    this.endsOn,
  });

  final String id;
  final String groupId;
  final String groupName;
  final String title;
  final String? description;
  final String? location;
  // 0 = Minggu .. 6 = Sabtu (sesuai PostgreSQL)
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final DateTime startsOn;
  final DateTime? endsOn;

  factory GroupSchedule.fromMap(
    Map<String, dynamic> map, {
    String groupName = '',
  }) {
    return GroupSchedule(
      id: map['id'] as String,
      groupId: map['group_id'] as String,
      groupName: groupName,
      title: (map['title'] as String?) ?? '',
      description: map['description'] as String?,
      location: map['location'] as String?,
      dayOfWeek: (map['day_of_week'] as num).toInt(),
      startTime: _normalizeTime((map['start_time'] as String?) ?? '00:00'),
      endTime: _normalizeTime((map['end_time'] as String?) ?? '00:00'),
      startsOn: _parseDateOnly(map['starts_on']) ?? DateTime.now(),
      endsOn: _parseDateOnly(map['ends_on']),
    );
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
