/// Model untuk baris tabel `public.profiles` (Supabase & cache SQLite).
class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.email,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
  final String? email;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory UserProfile.fromMap(
    Map<String, dynamic> map, {
    String? email,
  }) {
    return UserProfile(
      id: map['id'] as String,
      displayName: (map['display_name'] as String?) ?? '',
      avatarUrl: map['avatar_url'] as String?,
      email: email,
      createdAt: _parseDateTime(map['created_at']),
      updatedAt: _parseDateTime(map['updated_at']),
    );
  }

  Map<String, dynamic> toDbMap() {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return {
      'id': id,
      'display_name': displayName,
      'avatar_url': avatarUrl,
      'created_at': (createdAt?.toUtc().toIso8601String()) ?? nowIso,
      'updated_at': (updatedAt?.toUtc().toIso8601String()) ?? nowIso,
    };
  }

  String get effectiveName {
    if (displayName.trim().isNotEmpty) {
      return displayName.trim();
    }
    if (email != null && email!.contains('@')) {
      return email!.split('@').first;
    }
    return 'Pengguna';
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
