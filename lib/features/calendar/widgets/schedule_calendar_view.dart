import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/theme/app_colors.dart';
import '../models/calendar_event.dart';
import '../models/group_schedule.dart';
import '../models/schedule_change.dart';
import '../models/schedule_revision.dart';
import '../services/folder_calendar_service.dart';
import '../utils/calendar_accent_colors.dart';
import '../utils/schedule_resolver.dart';
import '../../tasks/models/group_task.dart';

// Widget kalender reusable: bisa dipakai di Folder (gabungan grup) maupun di Grup (1 grup)
class ScheduleCalendarView extends StatefulWidget {
  const ScheduleCalendarView({
    super.key,
    required this.groups,
    required this.schedules,
    required this.changes,
    this.revisions = const [],
    this.tasks = const [],
    required this.onRefresh,
    this.isLoading = false,
    this.statusMessage,
    this.showGroupFilter = true,
    this.showGroupName = true,
    this.emptyStateText = 'Tidak ada jadwal pada tanggal ini.',
    this.onEditSchedule,
    this.onDeleteSchedule,
    this.onEditTask,
    this.onDeleteTask,
    this.onTapTask,
  });

  final List<JoinedGroupSummary> groups;
  final List<GroupSchedule> schedules;
  final List<ScheduleChange> changes;
  final List<ScheduleRevision> revisions;
  final List<GroupTask> tasks;
  final Future<void> Function() onRefresh;
  final bool isLoading;
  final String? statusMessage;
  final bool showGroupFilter;
  final bool showGroupName;
  final String emptyStateText;
  final Future<void> Function(CalendarEvent event)? onEditSchedule;
  final Future<void> Function(String scheduleId)? onDeleteSchedule;
  final Future<void> Function(String taskId)? onEditTask;
  final Future<void> Function(String taskId)? onDeleteTask;
  final Future<void> Function(GroupTask task)? onTapTask;

  @override
  State<ScheduleCalendarView> createState() => _ScheduleCalendarViewState();
}

class _ScheduleCalendarViewState extends State<ScheduleCalendarView> {
  late DateTime _focusedDay;
  late DateTime _selectedDay;
  CalendarFormat _calendarFormat = CalendarFormat.month;
  bool _localeReady = false;
  String? _selectedGroupId;
  Map<DateTime, List<CalendarEvent>> _eventsByDay = {};

  @override
  void initState() {
    super.initState();
    final today = ScheduleResolver.dateOnly(DateTime.now());
    _focusedDay = today;
    _selectedDay = today;
    _initLocale();
    _rebuildEvents();
  }

  @override
  void didUpdateWidget(covariant ScheduleCalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.schedules != widget.schedules ||
        oldWidget.changes != widget.changes ||
        oldWidget.revisions != widget.revisions ||
        oldWidget.tasks != widget.tasks ||
        oldWidget.groups != widget.groups) {
      if (_selectedGroupId != null &&
          !widget.groups.any((g) => g.id == _selectedGroupId)) {
        _selectedGroupId = null;
      }
      _rebuildEvents();
    }
  }

  // Jaga-jaga kalau hot reload tanpa lewat main(), tetap init locale di sini
  Future<void> _initLocale() async {
    await initializeDateFormatting('id_ID');
    if (!mounted) return;
    setState(() => _localeReady = true);
  }

  void _rebuildEvents() {
    // Buffer +-1 bulan supaya tanggal pinggir kalender ikut terisi
    final rangeStart = DateTime(_focusedDay.year, _focusedDay.month - 1, 1);
    final rangeEnd = DateTime(_focusedDay.year, _focusedDay.month + 2, 0);

    final filteredSchedules = _selectedGroupId == null
        ? widget.schedules
        : widget.schedules.where((s) => s.groupId == _selectedGroupId).toList();

    _eventsByDay = ScheduleResolver.resolveForRange(
      schedules: filteredSchedules,
      changes: widget.changes,
      revisions: widget.revisions,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
    );
    final filteredTasks = widget.tasks.where(
      (task) =>
          task.deadline != null &&
          (_selectedGroupId == null || task.groupId == _selectedGroupId),
    );
    for (final task in filteredTasks) {
      final deadline = task.deadline!;
      final day = ScheduleResolver.dateOnly(deadline);
      if (day.isBefore(rangeStart) || day.isAfter(rangeEnd)) continue;
      _eventsByDay
          .putIfAbsent(day, () => [])
          .add(
            CalendarEvent(
              scheduleId: task.id,
              groupId: task.groupId,
              groupName: task.groupName,
              title: task.title,
              date: day,
              startTime:
                  '${deadline.hour.toString().padLeft(2, '0')}:'
                  '${deadline.minute.toString().padLeft(2, '0')}',
              endTime: '',
              description: task.description,
              isPrivate: task.isPrivate,
              task: task,
            ),
          );
    }
    for (final events in _eventsByDay.values) {
      events.sort((a, b) {
        if (a.isTask != b.isTask) return a.isTask ? 1 : -1;
        return a.startTime.compareTo(b.startTime);
      });
    }
  }

  List<CalendarEvent> _getEventsForDay(DateTime day) {
    return _eventsByDay[ScheduleResolver.dateOnly(day)] ?? const [];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedEvents = _getEventsForDay(_selectedDay);
    final dateLabel = _localeReady
        ? DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(_selectedDay)
        : DateFormat('EEEE, d MMMM yyyy').format(_selectedDay);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const _CalendarLegend(),
          TableCalendar<CalendarEvent>(
            locale: _localeReady ? 'id_ID' : 'en_US',
            firstDay: DateTime.utc(2020, 1, 1),
            lastDay: DateTime.utc(2035, 12, 31),
            focusedDay: _focusedDay,
            calendarFormat: _calendarFormat,
            startingDayOfWeek: StartingDayOfWeek.monday,
            selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
            eventLoader: _getEventsForDay,
            onDaySelected: (selectedDay, focusedDay) {
              setState(() {
                _selectedDay = ScheduleResolver.dateOnly(selectedDay);
                _focusedDay = ScheduleResolver.dateOnly(focusedDay);
              });
            },
            onFormatChanged: (format) {
              setState(() => _calendarFormat = format);
            },
            onPageChanged: (focusedDay) {
              setState(() {
                _focusedDay = ScheduleResolver.dateOnly(focusedDay);
                _rebuildEvents();
              });
            },
            headerStyle: const HeaderStyle(
              formatButtonShowsNext: false,
              titleCentered: true,
            ),
            calendarStyle: CalendarStyle(
              selectedDecoration: BoxDecoration(
                color: theme.colorScheme.primary,
                shape: BoxShape.circle,
              ),
              todayDecoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              todayTextStyle: TextStyle(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.bold,
              ),
              markerDecoration: BoxDecoration(
                color: theme.colorScheme.tertiary,
                shape: BoxShape.circle,
              ),
            ),
            calendarBuilders: CalendarBuilders<CalendarEvent>(
              markerBuilder: (context, day, events) {
                if (events.isEmpty) return null;
                return Positioned(
                  bottom: 1,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final event in events.take(3))
                        Transform.rotate(
                          key: event.isTask
                              ? ValueKey(
                                  'calendar-marker-diamond-${event.scheduleId}',
                                )
                              : null,
                          angle: event.isTask ? math.pi / 4 : 0,
                          child: Container(
                            key: ValueKey(
                              event.isTask
                                  ? 'calendar-marker-task-${event.scheduleId}'
                                  : 'calendar-marker-${event.scheduleId}',
                            ),
                            width: event.isTask ? 7 : 6,
                            height: event.isTask ? 7 : 6,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: event.isTask
                                  ? theme.colorScheme.tertiary
                                  : CalendarAccentColors.forSchedule(
                                      event.scheduleId,
                                    ),
                              shape: event.isTask
                                  ? BoxShape.rectangle
                                  : BoxShape.circle,
                              borderRadius: event.isTask
                                  ? BorderRadius.circular(1)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          if (widget.statusMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                widget.statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (widget.showGroupFilter && widget.groups.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  FilterChip(
                    label: const Text('Semua Grup'),
                    selected: _selectedGroupId == null,
                    onSelected: (_) {
                      setState(() {
                        _selectedGroupId = null;
                        _rebuildEvents();
                      });
                    },
                  ),
                  for (final group in widget.groups) ...[
                    const SizedBox(width: 8),
                    FilterChip(
                      avatar: CircleAvatar(
                        radius: 5,
                        backgroundColor: CalendarAccentColors.forGroup(
                          group.id,
                        ),
                      ),
                      label: Text(group.name),
                      selected: _selectedGroupId == group.id,
                      onSelected: (_) {
                        setState(() {
                          _selectedGroupId = group.id;
                          _rebuildEvents();
                        });
                      },
                    ),
                  ],
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              dateLabel,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (selectedEvents.isEmpty && !widget.isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Text(
                widget.emptyStateText,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final event in selectedEvents)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _CalendarEventCard(
                  event: event,
                  showGroupName: widget.showGroupName,
                  onEditSchedule: widget.onEditSchedule,
                  onDeleteSchedule: widget.onDeleteSchedule,
                  onEditTask: widget.onEditTask,
                  onDeleteTask: widget.onDeleteTask,
                  onTapTask: widget.onTapTask,
                ),
              ),
        ],
      ),
    );
  }
}

class _CalendarLegend extends StatelessWidget {
  const _CalendarLegend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text('Jadwal', style: theme.textTheme.labelSmall),
          const SizedBox(width: 16),
          Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: theme.colorScheme.tertiary,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text('Deadline tugas', style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}

class _CalendarEventCard extends StatelessWidget {
  const _CalendarEventCard({
    required this.event,
    required this.showGroupName,
    this.onEditSchedule,
    this.onDeleteSchedule,
    this.onEditTask,
    this.onDeleteTask,
    this.onTapTask,
  });

  final CalendarEvent event;
  final bool showGroupName;
  final Future<void> Function(CalendarEvent event)? onEditSchedule;
  final Future<void> Function(String scheduleId)? onDeleteSchedule;
  final Future<void> Function(String taskId)? onEditTask;
  final Future<void> Function(String taskId)? onDeleteTask;
  final Future<void> Function(GroupTask task)? onTapTask;

  @override
  Widget build(BuildContext context) {
    if (event.task case final task?) {
      return _TaskCalendarCard(
        task: task,
        showGroupName: showGroupName,
        onEdit: onEditTask,
        onDelete: onDeleteTask,
        onTap: onTapTask,
      );
    }
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  key: ValueKey('schedule-accent-${event.scheduleId}'),
                  width: 4,
                  height: 22,
                  decoration: BoxDecoration(
                    color: CalendarAccentColors.forSchedule(event.scheduleId),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.calendar_month_outlined,
                  key: ValueKey('schedule-type-icon-${event.scheduleId}'),
                  color: CalendarAccentColors.forSchedule(event.scheduleId),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    event.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      decoration: event.isCancelled
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ),
                if (event.isPrivate)
                  Tooltip(
                    message: 'Jadwal pribadi',
                    child: Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: theme.colorScheme.secondary,
                    ),
                  ),
                if (onEditSchedule != null || onDeleteSchedule != null)
                  PopupMenuButton<String>(
                    tooltip: 'Kelola jadwal',
                    onSelected: (value) {
                      if (value == 'edit') {
                        onEditSchedule?.call(event);
                      }
                      if (value == 'delete') {
                        onDeleteSchedule?.call(event.scheduleId);
                      }
                    },
                    itemBuilder: (context) => [
                      if (onEditSchedule != null)
                        const PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Ubah jadwal'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      if (onDeleteSchedule != null)
                        const PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            leading: Icon(Icons.delete_outline),
                            title: Text('Hapus jadwal'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.schedule,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  '${event.startTime} - ${event.endTime}',
                  style: theme.textTheme.bodySmall,
                ),
                if (event.location != null && event.location!.isNotEmpty) ...[
                  const SizedBox(width: 14),
                  Icon(
                    Icons.location_on_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      event.location!,
                      style: theme.textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
            if (showGroupName && event.groupName.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Grup: ${event.groupName}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (event.isCancelled || event.isRescheduled) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    event.isCancelled
                        ? Icons.cancel_outlined
                        : Icons.event_repeat_outlined,
                    size: 16,
                    color: event.isCancelled
                        ? AppColors.errorText
                        : AppColors.warning,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      event.isCancelled
                          ? 'Dibatalkan${event.note != null && event.note!.isNotEmpty ? ' • ${event.note}' : ''}'
                          : 'Perubahan Jadwal${event.note != null && event.note!.isNotEmpty ? ' • ${event.note}' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: event.isCancelled
                            ? AppColors.errorText
                            : AppColors.warning,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (event.description != null && event.description!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                event.description!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskCalendarCard extends StatelessWidget {
  const _TaskCalendarCard({
    required this.task,
    required this.showGroupName,
    this.onEdit,
    this.onDelete,
    this.onTap,
  });

  final GroupTask task;
  final bool showGroupName;
  final Future<void> Function(String taskId)? onEdit;
  final Future<void> Function(String taskId)? onDelete;
  final Future<void> Function(GroupTask task)? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deadline = task.deadline!;
    return Card(
      child: InkWell(
        onTap: onTap == null ? null : () => onTap!(task),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 4,
                    height: 22,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.tertiary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.assignment_outlined,
                    color: theme.colorScheme.tertiary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      task.title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
                        if (value == 'edit') onEdit?.call(task.id);
                        if (value == 'delete') onDelete?.call(task.id);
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
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.event_available_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Deadline ${DateFormat('HH:mm').format(deadline)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (showGroupName && task.groupName.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        task.groupName,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              ),
              if (task.description?.isNotEmpty == true) ...[
                const SizedBox(height: 6),
                Text(
                  task.description!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
