import 'dart:convert';

class GroupActivityLog {
  const GroupActivityLog({
    required this.id,
    required this.groupId,
    this.actorId,
    required this.actorName,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.itemTitle,
    required this.createdAt,
    required this.beforeData,
    required this.afterData,
  });

  final String id;
  final String groupId;
  final String? actorId;
  final String actorName;
  final String entityType;
  final String entityId;
  final String action;
  final String itemTitle;
  final DateTime createdAt;
  final Map<String, dynamic> beforeData;
  final Map<String, dynamic> afterData;

  String get entityLabel => switch (entityType) {
    'schedule' => 'jadwal',
    'task' => 'tugas',
    _ => 'item',
  };

  String get actionLabel => switch (action.toUpperCase()) {
    'INSERT' => 'menambahkan',
    'UPDATE' => 'mengubah',
    'DELETE' => 'menghapus',
    _ => 'memperbarui',
  };

  String get actorLabel =>
      actorName.trim().isEmpty ? 'Anggota' : actorName.trim();

  List<String> get details {
    final oldData = beforeData;
    final newData = afterData;
    final fields = entityType == 'schedule'
        ? const {
            'title': 'Nama',
            'description': 'Deskripsi',
            'location': 'Lokasi',
            'days_of_week': 'Hari',
            'day_times': 'Waktu',
            'is_recurring': 'Pengulangan',
            'starts_on': 'Mulai',
            'ends_on': 'Selesai',
            'new_date': 'Tanggal pertemuan',
            'start_time': 'Jam mulai',
            'end_time': 'Jam selesai',
          }
        : const {
            'title': 'Nama',
            'description': 'Deskripsi',
            'assigned_at': 'Diberikan',
            'deadline': 'Tenggat',
          };

    if (action.toUpperCase() == 'UPDATE') {
      return [
        for (final entry in fields.entries)
          if (jsonEncode(oldData[entry.key]) != jsonEncode(newData[entry.key]))
            '${entry.value}: ${_formatValue(entry.key, oldData[entry.key])} '
                '→ ${_formatValue(entry.key, newData[entry.key])}',
      ];
    }

    final snapshot = action.toUpperCase() == 'DELETE' ? oldData : newData;
    return [
      for (final entry in fields.entries)
        if (snapshot[entry.key] != null &&
            snapshot[entry.key].toString().isNotEmpty)
          '${entry.value}: ${_formatValue(entry.key, snapshot[entry.key])}',
    ];
  }

  factory GroupActivityLog.fromMap(Map<String, dynamic> map) {
    return GroupActivityLog(
      id: map['id'] as String,
      groupId: map['group_id'] as String,
      actorId: map['actor_id'] as String?,
      actorName: (map['actor_name'] as String?) ?? '',
      entityType: (map['entity_type'] as String?) ?? '',
      entityId: map['entity_id'] as String,
      action: (map['action'] as String?) ?? '',
      itemTitle: (map['item_title'] as String?) ?? 'Tanpa judul',
      createdAt: DateTime.parse(map['created_at'] as String).toLocal(),
      beforeData: _parseSnapshot(map['before_data']),
      afterData: _parseSnapshot(map['after_data']),
    );
  }

  static Map<String, dynamic> _parseSnapshot(Object? value) {
    if (value == null) return const {};
    final decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! Map) {
      throw const FormatException('Data aktivitas tidak valid.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  static String _formatValue(String key, Object? value) {
    if (value == null || value.toString().isEmpty) return '—';
    if (key == 'is_recurring') {
      return value == true || value == 1 ? 'Berulang' : 'Satu kali';
    }
    if (key == 'days_of_week' && value is List) {
      return value.map(_weekdayName).join(', ');
    }
    if (key == 'day_times' && value is List) {
      return value
          .map((entry) {
            if (entry is! Map) return entry.toString();
            final day = _weekdayName(entry['day_of_week']);
            return '$day ${entry['start_time']}–${entry['end_time']}';
          })
          .join(', ');
    }
    return value.toString();
  }

  static String _weekdayName(Object? value) {
    final day = value is num ? value.toInt() : int.tryParse('$value');
    return switch (day) {
      0 => 'Minggu',
      1 => 'Senin',
      2 => 'Selasa',
      3 => 'Rabu',
      4 => 'Kamis',
      5 => 'Jumat',
      6 => 'Sabtu',
      _ => '$value',
    };
  }
}
