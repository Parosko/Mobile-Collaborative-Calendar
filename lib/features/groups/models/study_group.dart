// Model tabel public.groups + role user saat ini di grup
class StudyGroup {
  const StudyGroup({
    required this.id,
    required this.name,
    required this.createdBy,
    this.description,
    this.myRole = 'member',
    this.deletedAt,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? description;
  final String createdBy;
  final String myRole;
  final DateTime? deletedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isOwner => myRole.toLowerCase() == 'owner';

  factory StudyGroup.fromMap(
    Map<String, dynamic> map, {
    String myRole = 'member',
  }) {
    return StudyGroup(
      id: map['id'] as String,
      name: (map['name'] as String?) ?? '',
      description: map['description'] as String?,
      createdBy: (map['created_by'] as String?) ?? '',
      myRole: myRole,
      deletedAt: _parseDate(map['deleted_at']),
      createdAt: _parseDate(map['created_at']),
      updatedAt: _parseDate(map['updated_at']),
    );
  }

  Map<String, dynamic> toDbMap() {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return {
      'id': id,
      'name': name,
      'description': description,
      'created_by': createdBy,
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'created_at': (createdAt?.toUtc().toIso8601String()) ?? nowIso,
      'updated_at': (updatedAt?.toUtc().toIso8601String()) ?? nowIso,
    };
  }

  StudyGroup copyWith({
    String? name,
    String? description,
    String? myRole,
  }) {
    return StudyGroup(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      createdBy: createdBy,
      myRole: myRole ?? this.myRole,
      deletedAt: deletedAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse('$value');
  }
}
