// Model tabel public.semester_folders
class SemesterFolder {
  const SemesterFolder({
    required this.id,
    required this.userId,
    required this.name,
    this.sortOrder = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String userId;
  final String name;
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory SemesterFolder.fromMap(Map<String, dynamic> map) {
    return SemesterFolder(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      name: (map['name'] as String?) ?? '',
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      createdAt: _parseDateTime(map['created_at']),
      updatedAt: _parseDateTime(map['updated_at']),
    );
  }

  Map<String, dynamic> toDbMap() {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return {
      'id': id,
      'user_id': userId,
      'name': name,
      'sort_order': sortOrder,
      'created_at': (createdAt?.toUtc().toIso8601String()) ?? nowIso,
      'updated_at': (updatedAt?.toUtc().toIso8601String()) ?? nowIso,
    };
  }

  SemesterFolder copyWith({
    String? name,
    int? sortOrder,
    DateTime? updatedAt,
  }) {
    return SemesterFolder(
      id: id,
      userId: userId,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static DateTime? _parseDateTime(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}
