// Model anggota grup (gabungan group_members + profiles)
class GroupMember {
  const GroupMember({
    required this.id,
    required this.groupId,
    required this.userId,
    required this.role,
    required this.displayName,
    this.avatarUrl,
    this.joinedAt,
  });

  final String id;
  final String groupId;
  final String userId;
  final String role;
  final String displayName;
  final String? avatarUrl;
  final DateTime? joinedAt;

  bool get isOwner => role.toLowerCase() == 'owner';

  factory GroupMember.fromMap(
    Map<String, dynamic> map, {
    String displayName = '',
  }) {
    return GroupMember(
      id: map['id'] as String,
      groupId: map['group_id'] as String,
      userId: map['user_id'] as String,
      role: (map['role'] as String?) ?? 'member',
      displayName: displayName.trim().isNotEmpty
          ? displayName.trim()
          : 'Anggota',
      avatarUrl: map['avatar_url'] as String?,
      joinedAt: _parseDate(map['joined_at']),
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse('$value');
  }
}
