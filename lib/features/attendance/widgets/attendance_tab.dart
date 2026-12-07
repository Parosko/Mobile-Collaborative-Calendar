import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../calendar/models/calendar_event.dart';
import '../../calendar/models/group_schedule.dart';
import '../../calendar/models/schedule_change.dart';
import '../../calendar/models/schedule_revision.dart';
import '../../calendar/utils/schedule_resolver.dart';
import '../models/attendance_models.dart';
import '../services/attendance_reminder_service.dart';
import '../../notifications/services/event_reminder_service.dart';
import '../services/attendance_service.dart';
import '../pages/attendance_archive_page.dart';

class AttendanceTab extends StatefulWidget {
  const AttendanceTab({
    super.key,
    required this.schedules,
    required this.changes,
    this.revisions = const [],
    required this.isLoading,
    required this.onRefresh,
  });

  final List<GroupSchedule> schedules;
  final List<ScheduleChange> changes;
  final List<ScheduleRevision> revisions;
  final bool isLoading;
  final Future<void> Function() onRefresh;

  @override
  State<AttendanceTab> createState() => _AttendanceTabState();
}

class _AttendanceTabState extends State<AttendanceTab> {
  final Map<String, CourseAttendanceSetting> _settings = {};
  final Map<String, Map<DateTime, AttendanceRecord>> _records = {};
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;
  String? _selectedGroupId;
  Map<String, List<CalendarEvent>>? _resolvedOccurrences;

  @override
  void initState() {
    super.initState();
    _loadAttendance();
  }

  @override
  void didUpdateWidget(covariant AttendanceTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.schedules, widget.schedules) ||
        !identical(oldWidget.changes, widget.changes) ||
        !identical(oldWidget.revisions, widget.revisions)) {
      _resolvedOccurrences = null;
    }
    if (_selectedGroupId != null &&
        !widget.schedules.any(
          (schedule) => schedule.groupId == _selectedGroupId,
        )) {
      _selectedGroupId = null;
    }
  }

  Future<void> _loadAttendance() async {
    if (widget.schedules.isEmpty) {
      setState(() {
        _settings.clear();
        _records.clear();
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final cached = await AttendanceService.instance.getCachedForSchedules(
        widget.schedules,
      );
      if (mounted && cached.settings.isNotEmpty) {
        _applyData(cached);
      }
    } catch (_) {
      // Cache is refreshed from the server below.
    }

    try {
      final data = await AttendanceService.instance.fetchForSchedules(
        widget.schedules,
      );
      if (!mounted) return;
      _applyData(data);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Gagal memuat data kehadiran: $error';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyData(AttendanceData data) {
    setState(() {
      _settings
        ..clear()
        ..addEntries(
          data.settings.map((setting) => MapEntry(setting.scheduleId, setting)),
        );
      _records
        ..clear()
        ..addEntries(
          data.settings.map(
            (setting) => MapEntry(setting.id, {
              for (final record in data.records)
                if (record.courseSettingId == setting.id)
                  record.classDate: record,
            }),
          ),
        );
    });
  }

  Future<void> _refresh() async {
    await widget.onRefresh();
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _loadAttendance();
  }

  Future<bool> _toggleTracking(GroupSchedule schedule, bool enabled) async {
    setState(() => _isSubmitting = true);
    var permissionGranted = !enabled;
    Object? permissionError;
    try {
      if (enabled) {
        try {
          permissionGranted = await AttendanceReminderService.instance
              .requestPermission();
        } catch (error) {
          permissionError = error;
        }
      }
      final setting = await AttendanceService.instance.setAttendanceEnabled(
        schedule: schedule,
        enabled: enabled,
      );
      if (!mounted) return false;
      setState(() {
        _settings[schedule.id] = setting;
        _records.putIfAbsent(setting.id, () => {});
        _isSubmitting = false;
      });
      final warnings = <String>[];
      try {
        await EventReminderService.instance.syncForCurrentUser();
      } catch (error) {
        warnings.add('Pengingat gagal diperbarui: $error');
      }
      if (permissionError != null) {
        warnings.add('Pengingat lokal tidak dapat disiapkan: $permissionError');
      } else if (enabled && !permissionGranted) {
        warnings.add('Izin notifikasi belum diberikan.');
      }
      if (warnings.isNotEmpty && mounted) {
        _showMessage(
          '${_trackingStatusMessage(enabled)} ${warnings.join(' ')}',
        );
      } else if (mounted) {
        _showMessage(_trackingStatusMessage(enabled));
      }
      return true;
    } catch (error) {
      if (!mounted) return false;
      setState(() => _isSubmitting = false);
      _showMessage('Gagal mengubah pengaturan kehadiran: $error');
      return false;
    }
  }

  String _trackingStatusMessage(bool enabled) => enabled
      ? 'Pencatatan dan pengingat diaktifkan.'
      : 'Pencatatan dinonaktifkan. Jadwal dipindahkan ke Arsip.';

  Future<void> _openArchive(
    List<GroupSchedule> schedules,
    Map<String, String> groupLabels,
  ) async {
    final entries = schedules.map((schedule) {
      final setting = _settings[schedule.id];
      return AttendanceArchiveEntry(
        schedule: schedule,
        summary: setting == null ? null : _summary(schedule),
        recordsByDate: setting == null
            ? const {}
            : _records[setting.id] ?? const {},
        recentOccurrences: setting == null
            ? const []
            : _recentOccurrences(schedule),
      );
    }).toList();

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AttendanceArchivePage(
          entries: entries,
          groupLabels: groupLabels,
          onActivate: (schedule) => _toggleTracking(schedule, true),
        ),
      ),
    );
  }

  Future<void> _chooseStatus(
    CourseAttendanceSetting setting,
    CalendarEvent event,
    AttendanceRecord? currentRecord,
  ) async {
    final status = await showModalBottomSheet<AttendanceStatus>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Pilih status kehadiran',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final item in AttendanceStatus.values)
              ListTile(
                leading: Icon(
                  _statusIcon(item),
                  color: _statusColor(context, item),
                ),
                title: Text(item.label),
                trailing: currentRecord?.status == item
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(context).pop(item),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (status == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final record = await AttendanceService.instance.saveRecord(
        setting: setting,
        classDate: event.date,
        status: status,
      );
      if (!mounted) return;
      setState(() {
        _records.putIfAbsent(setting.id, () => {})[_dateOnly(event.date)] =
            record;
        _isSubmitting = false;
      });
      _showMessage('Status kehadiran disimpan.');
      try {
        await EventReminderService.instance.syncForCurrentUser();
      } catch (error) {
        if (mounted) {
          _showMessage(
            'Kehadiran tersimpan, tetapi pengingat gagal diperbarui: $error',
          );
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showMessage('Gagal menyimpan kehadiran: $error');
    }
  }

  List<CalendarEvent> _occurrencesFor(GroupSchedule schedule) {
    return _occurrencesBySchedule[schedule.id] ?? const [];
  }

  Map<String, List<CalendarEvent>> get _occurrencesBySchedule {
    final cached = _resolvedOccurrences;
    if (cached != null) return cached;

    final now = DateTime.now();
    final end = ScheduleResolver.dateOnly(now);
    if (widget.schedules.isEmpty) return const {};
    final starts = widget.schedules
        .map((schedule) => ScheduleResolver.dateOnly(schedule.startsOn))
        .toList();
    starts.sort();
    final resolved = ScheduleResolver.resolveForRange(
      schedules: widget.schedules,
      changes: widget.changes,
      revisions: widget.revisions,
      rangeStart: starts.first,
      rangeEnd: end,
    );
    final occurrences = <String, List<CalendarEvent>>{};
    for (final dailyEvents in resolved.values) {
      for (final event in dailyEvents) {
        occurrences.putIfAbsent(event.scheduleId, () => []).add(event);
      }
    }
    return _resolvedOccurrences = occurrences;
  }

  AttendanceSummary _summary(GroupSchedule schedule) {
    final setting = _settings[schedule.id];
    final allRecords = setting == null
        ? const <DateTime, AttendanceRecord>{}
        : _records[setting.id] ?? const {};
    return AttendanceSummary.calculate(
      occurrences: _occurrencesFor(schedule),
      recordsByDate: allRecords,
      now: DateTime.now(),
    );
  }

  Map<String, String> _groupLabels(List<GroupSchedule> schedules) {
    final namesById = <String, String>{};
    for (final schedule in schedules) {
      namesById.putIfAbsent(schedule.groupId, () {
        final name = schedule.groupName.trim();
        if (name.isNotEmpty) return name;
        return 'Grup ${_shortGroupId(schedule.groupId)}';
      });
    }

    final nameCounts = <String, int>{};
    for (final name in namesById.values) {
      nameCounts.update(name, (count) => count + 1, ifAbsent: () => 1);
    }

    return {
      for (final entry in namesById.entries)
        entry.key: nameCounts[entry.value]! > 1
            ? '${entry.value} · ${_shortGroupId(entry.key)}'
            : entry.value,
    };
  }

  String _shortGroupId(String groupId) {
    return groupId.length <= 4
        ? groupId
        : groupId.substring(groupId.length - 4);
  }

  Widget _buildGroupFilter(Map<String, String> groupLabels) {
    final theme = Theme.of(context);
    final groupIds = groupLabels.keys.toList()
      ..sort(
        (left, right) => groupLabels[left]!.compareTo(groupLabels[right]!),
      );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String?>(
        key: const ValueKey('attendance-group-filter'),
        initialValue: _selectedGroupId,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'Filter grup',
          prefixIcon: const Icon(Icons.filter_list),
          filled: true,
          fillColor: theme.colorScheme.surfaceContainerLowest,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('Semua grup'),
          ),
          for (final groupId in groupIds)
            DropdownMenuItem<String?>(
              value: groupId,
              child: Text(
                groupLabels[groupId]!,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: _isSubmitting
            ? null
            : (groupId) => setState(() => _selectedGroupId = groupId),
      ),
    );
  }

  Widget _buildArchiveLink(
    List<GroupSchedule> schedules,
    Map<String, String> groupLabels,
  ) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        key: const ValueKey('attendance-archive-button'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            Icons.archive_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        title: Text(
          'Arsip (${schedules.length})',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: const Text('Kelola jadwal nonaktif'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _isSubmitting
            ? null
            : () => _openArchive(schedules, groupLabels),
      ),
    );
  }

  Widget _buildGroupSection(
    BuildContext context,
    String groupId,
    String groupName,
    List<GroupSchedule> schedules,
    bool initiallyExpanded,
  ) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey<String>('attendance-group-$groupId'),
          initiallyExpanded: initiallyExpanded,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: EdgeInsets.zero,
          leading: Icon(
            Icons.groups_outlined,
            color: theme.colorScheme.primary,
          ),
          title: Text(
            groupName,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${schedules.length} jadwal',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          children: [
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            for (var index = 0; index < schedules.length; index++) ...[
              if (index > 0)
                Divider(height: 1, color: theme.colorScheme.outlineVariant),
              _buildScheduleCard(context, schedules[index], inGroup: true),
            ],
          ],
        ),
      ),
    );
  }

  List<CalendarEvent> _recentOccurrences(GroupSchedule schedule) {
    final records = _records[_settings[schedule.id]?.id] ?? const {};
    final now = DateTime.now();
    final events = List<CalendarEvent>.of(_occurrencesFor(schedule))
      ..removeWhere((event) => event.isCancelled || !_hasEnded(event, now));
    events.sort((left, right) {
      final leftPending = records[_dateOnly(left.date)] == null;
      final rightPending = records[_dateOnly(right.date)] == null;
      if (leftPending != rightPending) return leftPending ? -1 : 1;
      return right.date.compareTo(left.date);
    });
    return events.take(12).toList();
  }

  bool _hasEnded(CalendarEvent event, DateTime now) {
    final parts = event.endTime.split(':');
    final end = DateTime(
      event.date.year,
      event.date.month,
      event.date.day,
      int.tryParse(parts.first) ?? 0,
      parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
    return !end.isAfter(now);
  }

  DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeSchedules = widget.schedules
        .where((schedule) => _settings[schedule.id]?.attendanceEnabled ?? false)
        .toList();
    final archivedSchedules = widget.schedules
        .where(
          (schedule) => !(_settings[schedule.id]?.attendanceEnabled ?? false),
        )
        .toList();
    final groupLabels = _groupLabels(widget.schedules);
    final selectedGroupId = groupLabels.containsKey(_selectedGroupId)
        ? _selectedGroupId
        : null;
    final visibleArchivedSchedules = selectedGroupId == null
        ? archivedSchedules
        : archivedSchedules
              .where((schedule) => schedule.groupId == selectedGroupId)
              .toList();
    final visibleActiveSchedules = <String, List<GroupSchedule>>{};
    for (final schedule in activeSchedules) {
      if (selectedGroupId != null && schedule.groupId != selectedGroupId) {
        continue;
      }
      visibleActiveSchedules
          .putIfAbsent(schedule.groupId, () => [])
          .add(schedule);
    }
    for (final schedules in visibleActiveSchedules.values) {
      schedules.sort(
        (left, right) =>
            left.title.toLowerCase().compareTo(right.title.toLowerCase()),
      );
    }
    final groupIds = visibleActiveSchedules.keys.toList()
      ..sort(
        (left, right) => groupLabels[left]!.compareTo(groupLabels[right]!),
      );

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (widget.isLoading || _isLoading || _isSubmitting)
            const LinearProgressIndicator(),
          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _errorMessage!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (widget.schedules.isEmpty)
            _buildEmptyState(
              context,
              icon: Icons.fact_check_outlined,
              message:
                  'Tambahkan jadwal ke grup di folder ini untuk mengatur pencatatan kehadiran.',
            )
          else ...[
            if (groupLabels.length > 1) _buildGroupFilter(groupLabels),
            if (selectedGroupId != null)
              if (visibleActiveSchedules[selectedGroupId] == null ||
                  visibleActiveSchedules[selectedGroupId]!.isEmpty)
                _buildEmptyState(
                  context,
                  icon: Icons.event_busy_outlined,
                  message:
                      'Tidak ada pencatatan aktif di grup ini. Jadwal nonaktif ada di arsip.',
                )
              else
                for (final schedule in visibleActiveSchedules[selectedGroupId]!)
                  _buildScheduleCard(context, schedule)
            else if (activeSchedules.isEmpty)
              _buildEmptyState(
                context,
                icon: Icons.archive_outlined,
                message:
                    'Belum ada pencatatan aktif. Buka arsip untuk mengaktifkan jadwal.',
              )
            else
              for (final groupId in groupIds)
                _buildGroupSection(
                  context,
                  groupId,
                  groupLabels[groupId]!,
                  visibleActiveSchedules[groupId]!,
                  groupIds.length == 1,
                ),
            if (visibleArchivedSchedules.isNotEmpty)
              _buildArchiveLink(visibleArchivedSchedules, groupLabels),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required IconData icon,
    required String message,
  }) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 16),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, size: 36, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleCard(
    BuildContext context,
    GroupSchedule schedule, {
    bool inGroup = false,
  }) {
    final theme = Theme.of(context);
    final setting = _settings[schedule.id];
    final enabled = setting?.attendanceEnabled ?? false;
    final summary = setting == null ? null : _summary(schedule);
    final recentOccurrences = setting == null
        ? const <CalendarEvent>[]
        : _recentOccurrences(schedule);
    final pendingCount = summary?.pending ?? 0;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      schedule.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (summary != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        pendingCount > 0
                            ? '$pendingCount belum dicatat · ${summary.totalRecorded} tercatat'
                            : '${summary.totalRecorded} tercatat',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: pendingCount > 0
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: pendingCount > 0
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              TextButton(
                key: ValueKey('attendance-actions-${schedule.id}'),
                onPressed: _isSubmitting
                    ? null
                    : () => _toggleTracking(schedule, false),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.onSurfaceVariant,
                ),
                child: const Text('Matikan'),
              ),
            ],
          ),
        ),
        if (summary != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                _buildStatColumn(
                  context,
                  label: 'Hadir',
                  count: summary.present,
                  color: Colors.green.shade700,
                ),
                _buildStatDivider(context),
                _buildStatColumn(
                  context,
                  label: 'Izin',
                  count: summary.permission,
                  color: theme.colorScheme.tertiary,
                ),
                _buildStatDivider(context),
                _buildStatColumn(
                  context,
                  label: 'Sakit',
                  count: summary.sick,
                  color: Colors.orange.shade800,
                ),
                _buildStatDivider(context),
                _buildStatColumn(
                  context,
                  label: 'Alpa',
                  count: summary.absent,
                  color: theme.colorScheme.error,
                ),
              ],
            ),
          ),
        if (summary != null && setting != null) ...[
          Divider(
            height: 1,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: ValueKey<String>('attendance-${schedule.id}'),
              tilePadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(
                enabled
                    ? 'Riwayat & catat pertemuan'
                    : 'Pencatatan nonaktif · riwayat tersimpan',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
              children: [
                if (recentOccurrences.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Text('Belum ada pertemuan yang perlu dicatat.'),
                  )
                else
                  for (var index = 0; index < recentOccurrences.length; index++) ...[
                    if (index > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.4,
                        ),
                      ),
                    _buildOccurrenceRow(
                      context,
                      setting,
                      recentOccurrences[index],
                    ),
                  ],
                const SizedBox(height: 4),
              ],
            ),
          ),
        ],
      ],
    );

    if (inGroup) {
      return content;
    }

    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  Widget _buildStatColumn(
    BuildContext context, {
    required String label,
    required int count,
    required Color color,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(
            '$count',
            style: theme.textTheme.titleMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatDivider(BuildContext context) {
    return Container(
      width: 1,
      height: 28,
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
    );
  }

  Widget _buildOccurrenceRow(
    BuildContext context,
    CourseAttendanceSetting setting,
    CalendarEvent event,
  ) {
    final theme = Theme.of(context);
    final date = _dateOnly(event.date);
    final record = _records[setting.id]?[date];
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      title: Text(
        DateFormat('EEEE, d MMMM y', 'id_ID').format(event.date),
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text('${event.startTime}–${event.endTime}'),
      trailing: TextButton(
        onPressed: _isSubmitting
            ? null
            : () => _chooseStatus(setting, event, record),
        child: Text(
          record?.status.label ?? 'Catat',
          style: TextStyle(
            color: record == null
                ? theme.colorScheme.primary
                : _statusColor(context, record.status),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  IconData _statusIcon(AttendanceStatus status) => switch (status) {
    AttendanceStatus.present => Icons.check_circle_outline,
    AttendanceStatus.permission => Icons.assignment_turned_in_outlined,
    AttendanceStatus.sick => Icons.sick_outlined,
    AttendanceStatus.absent => Icons.cancel_outlined,
  };

  Color _statusColor(BuildContext context, AttendanceStatus status) {
    final colors = Theme.of(context).colorScheme;
    return switch (status) {
      AttendanceStatus.present => Colors.green.shade700,
      AttendanceStatus.permission => colors.tertiary,
      AttendanceStatus.sick => Colors.orange.shade800,
      AttendanceStatus.absent => colors.error,
    };
  }
}
