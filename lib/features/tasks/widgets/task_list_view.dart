import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../models/group_task.dart';

class TaskListView extends StatefulWidget {
  const TaskListView({
    super.key,
    required this.tasks,
    required this.onRefresh,
    this.isLoading = false,
    this.statusMessage,
    this.emptyText = 'Belum ada tugas.',
    this.showGroupName = true,
    this.onEditTask,
    this.onDeleteTask,
    this.onProgressChanged,
  });

  final List<GroupTask> tasks;
  final Future<void> Function() onRefresh;
  final bool isLoading;
  final String? statusMessage;
  final String emptyText;
  final bool showGroupName;
  final Future<void> Function(String taskId)? onEditTask;
  final Future<void> Function(String taskId)? onDeleteTask;
  final Future<void> Function(String taskId, String status)? onProgressChanged;

  @override
  State<TaskListView> createState() => _TaskListViewState();
}

class _TaskListViewState extends State<TaskListView> {
  String _selectedStatus = 'all';

  @override
  Widget build(BuildContext context) {
    final filteredTasks = widget.tasks
        .where(
          (task) =>
              _selectedStatus == 'all' ||
              task.progressStatus == _selectedStatus,
        )
        .toList();
    final sortedTasks = [...filteredTasks]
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
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (widget.statusMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                widget.statusMessage!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          _buildProgressFilter(context),
          const SizedBox(height: 12),
          if (sortedTasks.isEmpty && !widget.isLoading)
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
                    widget.tasks.isEmpty
                        ? widget.emptyText
                        : 'Tidak ada tugas dengan progres ini.',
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
                  showGroupName: widget.showGroupName,
                  onEdit: widget.onEditTask == null
                      ? null
                      : () => widget.onEditTask!(task.id),
                  onDelete: widget.onDeleteTask == null
                      ? null
                      : () => widget.onDeleteTask!(task.id),
                  onProgressChanged: widget.onProgressChanged == null
                      ? null
                      : (status) => widget.onProgressChanged!(task.id, status),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildProgressFilter(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: PopupMenuButton<String>(
        initialValue: _selectedStatus,
        tooltip: 'Filter progres',
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(minWidth: 210, maxWidth: 210),
        onSelected: (value) => setState(() => _selectedStatus = value),
        itemBuilder: (context) => [
          _filterMenuItem('all', 'Semua status', Icons.filter_list, theme),
          _filterMenuItem(
            'not_started',
            'Belum dimulai',
            Icons.radio_button_unchecked,
            theme,
          ),
          _filterMenuItem(
            'in_progress',
            'Dikerjakan',
            Icons.pending_actions,
            theme,
          ),
          _filterMenuItem('completed', 'Selesai', Icons.check_circle, theme),
        ],
        child: Container(
          width: 210,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(Icons.filter_list, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _filterLabel(_selectedStatus),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _filterMenuItem(
    String value,
    String label,
    IconData icon,
    ThemeData theme,
  ) {
    final color = switch (value) {
      'not_started' => theme.colorScheme.onSurfaceVariant,
      'in_progress' => theme.colorScheme.primary,
      'completed' => AppColors.successText,
      _ => theme.colorScheme.primary,
    };
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }

  String _filterLabel(String status) => switch (status) {
    'not_started' => 'Belum dimulai',
    'in_progress' => 'Dikerjakan',
    'completed' => 'Selesai',
    _ => 'Semua status',
  };
}

class _TaskListCard extends StatelessWidget {
  const _TaskListCard({
    required this.task,
    required this.showGroupName,
    this.onEdit,
    this.onDelete,
    this.onProgressChanged,
  });

  final GroupTask task;
  final bool showGroupName;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final ValueChanged<String>? onProgressChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deadline = task.deadline == null
        ? 'Tanpa deadline'
        : DateFormat('d MMM yyyy • HH:mm', 'id_ID').format(task.deadline!);
    final progress = _progressVisual(task.progressStatus, theme);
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
            if (showGroupName && task.groupName.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.groups_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Grup: ${task.groupName}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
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
              Text('Progres pribadi', style: theme.textTheme.labelMedium),
              Row(
                children: [
                  Icon(progress.icon, color: progress.color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: task.progressStatus,
                      selectedItemBuilder: (context) =>
                          ['not_started', 'in_progress', 'completed'].map((
                            status,
                          ) {
                            final itemProgress = _progressVisual(status, theme);
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                itemProgress.label,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: itemProgress.color,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          }).toList(),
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

({String label, IconData icon, Color color}) _progressVisual(
  String status,
  ThemeData theme,
) {
  return switch (status) {
    'in_progress' => (
      label: 'Dikerjakan',
      icon: Icons.pending_actions,
      color: theme.colorScheme.primary,
    ),
    'completed' => (
      label: 'Selesai',
      icon: Icons.check_circle,
      color: AppColors.successText,
    ),
    _ => (
      label: 'Belum dimulai',
      icon: Icons.radio_button_unchecked,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  };
}
