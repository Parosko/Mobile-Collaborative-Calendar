import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/group_task.dart';

class TaskListView extends StatelessWidget {
  const TaskListView({
    super.key,
    required this.tasks,
    required this.onRefresh,
    this.isLoading = false,
    this.statusMessage,
    this.emptyText = 'Belum ada tugas.',
    this.showGroupBadge = true,
    this.onEditTask,
    this.onDeleteTask,
    this.onProgressChanged,
  });

  final List<GroupTask> tasks;
  final Future<void> Function() onRefresh;
  final bool isLoading;
  final String? statusMessage;
  final String emptyText;
  final bool showGroupBadge;
  final Future<void> Function(String taskId)? onEditTask;
  final Future<void> Function(String taskId)? onDeleteTask;
  final Future<void> Function(String taskId, String status)? onProgressChanged;

  static String progressLabel(String status) => switch (status) {
    'in_progress' => 'Dikerjakan',
    'completed' => 'Selesai',
    _ => 'Belum dimulai',
  };

  @override
  Widget build(BuildContext context) {
    final sortedTasks = [...tasks]
      ..sort((a, b) {
        final aDeadline = a.deadline;
        final bDeadline = b.deadline;
        if (aDeadline == null && bDeadline == null) {
          return a.title.compareTo(b.title);
        }
        if (aDeadline == null) return 1;
        if (bDeadline == null) return -1;
        return aDeadline.compareTo(bDeadline);
      });

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (statusMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                statusMessage!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (sortedTasks.isEmpty && !isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(
                    Icons.assignment_outlined,
                    size: 44,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    emptyText,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final task in sortedTasks)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TaskListCard(
                  task: task,
                  showGroupBadge: showGroupBadge,
                  onEdit: onEditTask == null
                      ? null
                      : () => onEditTask!(task.id),
                  onDelete: onDeleteTask == null
                      ? null
                      : () => onDeleteTask!(task.id),
                  onProgressChanged: onProgressChanged == null
                      ? null
                      : (status) => onProgressChanged!(task.id, status),
                ),
              ),
        ],
      ),
    );
  }
}

class _TaskListCard extends StatelessWidget {
  const _TaskListCard({
    required this.task,
    required this.showGroupBadge,
    this.onEdit,
    this.onDelete,
    this.onProgressChanged,
  });

  final GroupTask task;
  final bool showGroupBadge;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final ValueChanged<String>? onProgressChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deadline = task.deadline == null
        ? 'Tanpa deadline'
        : DateFormat('d MMM yyyy • HH:mm', 'id_ID').format(task.deadline!);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.assignment_outlined,
                  color: theme.colorScheme.tertiary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    task.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (task.isPrivate)
                  Tooltip(
                    message: 'Tugas pribadi',
                    child: Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: theme.colorScheme.secondary,
                    ),
                  ),
                if (onEdit != null || onDelete != null)
                  PopupMenuButton<String>(
                    tooltip: 'Kelola tugas',
                    onSelected: (value) {
                      if (value == 'edit') onEdit?.call();
                      if (value == 'delete') onDelete?.call();
                    },
                    itemBuilder: (context) => [
                      if (onEdit != null)
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Ubah tugas'),
                        ),
                      if (onDelete != null)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Hapus tugas'),
                        ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.event_available_outlined,
                  size: 16,
                  color: theme.colorScheme.tertiary,
                ),
                const SizedBox(width: 6),
                Text('Deadline: $deadline', style: theme.textTheme.bodySmall),
              ],
            ),
            if (showGroupBadge && task.groupName.isNotEmpty) ...[
              const SizedBox(height: 8),
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.groups_outlined, size: 16),
                label: Text(task.groupName),
              ),
            ],
            if (task.description?.isNotEmpty == true) ...[
              const SizedBox(height: 6),
              Text(
                task.description!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (onProgressChanged != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Progres pribadi', style: theme.textTheme.labelMedium),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: task.progressStatus,
                      onChanged: (value) {
                        if (value != null) onProgressChanged!(value);
                      },
                      items: const [
                        DropdownMenuItem(
                          value: 'not_started',
                          child: Text('Belum dimulai'),
                        ),
                        DropdownMenuItem(
                          value: 'in_progress',
                          child: Text('Dikerjakan'),
                        ),
                        DropdownMenuItem(
                          value: 'completed',
                          child: Text('Selesai'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
