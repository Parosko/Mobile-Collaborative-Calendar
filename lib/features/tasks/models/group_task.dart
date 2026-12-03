class GroupTask {
  const GroupTask({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.title,
    required this.assignedAt,
    required this.createdBy,
    required this.version,
    this.description,
    this.deadline,
    this.isPrivate = false,
    this.progressStatus = 'not_started',
  });

  final String id;
  final String groupId;
  final String groupName;
  final String title;
  final String? description;
  final DateTime assignedAt;
  final DateTime? deadline;
  final bool isPrivate;
  final String createdBy;
  final int version;
  final String progressStatus;

  GroupTask copyWith({String? progressStatus}) => GroupTask(
    id: id,
    groupId: groupId,
    groupName: groupName,
    title: title,
    description: description,
    assignedAt: assignedAt,
    deadline: deadline,
    isPrivate: isPrivate,
    createdBy: createdBy,
    version: version,
    progressStatus: progressStatus ?? this.progressStatus,
  );

  factory GroupTask.fromMap(
    Map<String, dynamic> map, {
    String groupName = '',
    String progressStatus = 'not_started',
  }) {
    return GroupTask(
      id: map['id'] as String,
      groupId: map['group_id'] as String,
      groupName: groupName,
      title: (map['title'] as String?) ?? '',
      description: map['description'] as String?,
      assignedAt: DateTime.parse(map['assigned_at'] as String).toLocal(),
      deadline: map['deadline'] == null
          ? null
          : DateTime.parse(map['deadline'] as String).toLocal(),
      isPrivate: _parseBool(map['is_private']),
      createdBy: (map['created_by'] as String?) ?? '',
      version: (map['version'] as num?)?.toInt() ?? 1,
      progressStatus: progressStatus,
    );
  }

  static bool _parseBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    return value == 'true' || value == '1';
  }
}
