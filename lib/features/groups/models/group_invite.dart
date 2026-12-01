// Model tabel public.group_invites
class GroupInvite {
  const GroupInvite({
    required this.id,
    required this.groupId,
    required this.code,
    required this.createdBy,
    required this.expiresAt,
    this.maxUses,
    this.usesCount = 0,
    this.revokedAt,
  });

  final String id;
  final String groupId;
  final String code;
  final String createdBy;
  final DateTime expiresAt;
  final int? maxUses;
  final int usesCount;
  final DateTime? revokedAt;

  bool get isActive {
    if (revokedAt != null) return false;
    if (DateTime.now().toUtc().isAfter(expiresAt.toUtc())) return false;
    if (maxUses != null && usesCount >= maxUses!) return false;
    return true;
  }

  factory GroupInvite.fromMap(Map<String, dynamic> map) {
    return GroupInvite(
      id: map['id'] as String,
      groupId: map['group_id'] as String,
      code: (map['code'] as String?) ?? '',
      createdBy: (map['created_by'] as String?) ?? '',
      expiresAt: DateTime.tryParse('${map['expires_at']}') ?? DateTime.now(),
      maxUses: (map['max_uses'] as num?)?.toInt(),
      usesCount: (map['uses_count'] as num?)?.toInt() ?? 0,
      revokedAt: map['revoked_at'] != null
          ? DateTime.tryParse('${map['revoked_at']}')
          : null,
    );
  }
}
