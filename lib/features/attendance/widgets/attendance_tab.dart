import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../calendar/models/calendar_event.dart';
import '../../calendar/models/group_schedule.dart';
import '../../calendar/models/schedule_change.dart';
import '../../calendar/utils/schedule_resolver.dart';
import '../models/attendance_models.dart';
import '../services/attendance_reminder_service.dart';
import '../services/attendance_service.dart';

class AttendanceTab extends StatefulWidget {
  const AttendanceTab({
    super.key,
    required this.schedules,
    required this.changes,
    required this.isLoading,
    required this.onRefresh,
  });

  final List<GroupSchedule> schedules;
  final List<ScheduleChange> changes;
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
        !identical(oldWidget.changes, widget.changes)) {
      _resolvedOccurrences = null;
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

  Future<void> _toggleTracking(GroupSchedule schedule, bool enabled) async {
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
      if (!mounted) return;
      setState(() {
        _settings[schedule.id] = setting;
        _records.putIfAbsent(setting.id, () => {});
        _isSubmitting = false;
      });
      final warnings = <String>[];
      try {
        await AttendanceReminderService.instance.syncForCurrentUser();
      } catch (error) {
        warnings.add('Pengingat gagal diperbarui: $error');
      }
      if (permissionError != null) {
        warnings.add('Pengingat lokal tidak dapat disiapkan: $permissionError');
      } else if (enabled && !permissionGranted) {
        warnings.add('Izin notifikasi belum diberikan.');
      }
      if (warnings.isNotEmpty && mounted) {
        _showMessage('Pencatatan tersimpan. ${warnings.join(' ')}');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showMessage('Gagal mengubah pengaturan kehadiran: $error');
    }
  }

  Future<void> _editPreferences(
    GroupSchedule schedule,
    CourseAttendanceSetting setting,
  ) async {
    final preferences = await showDialog<_AttendancePreferences>(
      context: context,
      builder: (_) => _AttendancePreferencesDialog(setting: setting),
    );
    if (preferences == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final updated = await AttendanceService.instance.updatePreferences(
        schedule: schedule,
        maxAbsences: preferences.maxAbsences,
        countPermissionAsAbsence: preferences.countPermissionAsAbsence,
        countSickAsAbsence: preferences.countSickAsAbsence,
      );
      if (!mounted) return;
      setState(() {
        _settings[schedule.id] = updated;
        _isSubmitting = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showMessage('Gagal menyimpan batas kehadiran: $error');
    }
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
        await AttendanceReminderService.instance.syncForCurrentUser();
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

  AttendanceSummary _summary(
    GroupSchedule schedule,
    CourseAttendanceSetting setting,
  ) {
    final allRecords = _records[setting.id] ?? const {};
    return AttendanceSummary.calculate(
      occurrences: _occurrencesFor(schedule),
      recordsByDate: allRecords,
      setting: setting,
      now: DateTime.now(),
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
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_outline, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Pengaturan dan catatan kehadiran hanya tersimpan di akun Anda. '
                      'Jadwal bersama tidak akan diubah.',
                    ),
                  ),
                ],
              ),
            ),
          ),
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
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text(
                'Tambahkan jadwal ke grup di folder ini untuk mengatur pencatatan kehadiran.',
                textAlign: TextAlign.center,
              ),
            )
          else
            for (final schedule in widget.schedules)
              _buildScheduleCard(context, schedule),
        ],
      ),
    );
  }

  Widget _buildScheduleCard(BuildContext context, GroupSchedule schedule) {
    final theme = Theme.of(context);
    final setting = _settings[schedule.id];
    final enabled = setting?.attendanceEnabled ?? false;
    final summary = setting == null ? null : _summary(schedule, setting);

    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          SwitchListTile(
            value: enabled,
            onChanged: _isSubmitting
                ? null
                : (value) => _toggleTracking(schedule, value),
            title: Text(
              schedule.title,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              schedule.groupName.isEmpty
                  ? 'Pencatatan kehadiran'
                  : schedule.groupName,
            ),
            secondary: Icon(
              Icons.fact_check_outlined,
              color: theme.colorScheme.primary,
            ),
          ),
          if (summary != null && setting != null) ...[
            const Divider(height: 1),
            ExpansionTile(
              key: PageStorageKey<String>('attendance-${schedule.id}'),
              title: Text(
                '${summary.totalRecorded} tercatat · ${summary.pending} belum dicatat',
                style: theme.textTheme.bodyMedium,
              ),
              subtitle: Text(
                enabled
                    ? 'Hadir ${summary.present} · Izin ${summary.permission} · '
                          'Sakit ${summary.sick} · Alpa ${summary.absent}'
                    : 'Pencatatan nonaktif · riwayat tetap tersimpan',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Atur batas absen',
                    onPressed: _isSubmitting
                        ? null
                        : () => _editPreferences(schedule, setting),
                    icon: const Icon(Icons.tune),
                  ),
                  const Icon(Icons.expand_more),
                ],
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      Icon(
                        summary.remainingAbsences < 0
                            ? Icons.warning_amber_rounded
                            : Icons.event_available_outlined,
                        color: summary.remainingAbsences < 0
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          summary.remainingAbsences < 0
                              ? 'Batas absen terlampaui ${summary.remainingAbsences.abs()} kali'
                              : 'Sisa batas absen ${summary.remainingAbsences} dari ${setting.maxAbsences}',
                        ),
                      ),
                    ],
                  ),
                ),
                if (_recentOccurrences(schedule).isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Belum ada pertemuan yang perlu dicatat.'),
                  )
                else
                  for (final event in _recentOccurrences(schedule))
                    _buildOccurrenceRow(context, setting, event),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOccurrenceRow(
    BuildContext context,
    CourseAttendanceSetting setting,
    CalendarEvent event,
  ) {
    final date = _dateOnly(event.date);
    final record = _records[setting.id]?[date];
    return ListTile(
      dense: true,
      title: Text(DateFormat('EEEE, d MMMM y', 'id_ID').format(event.date)),
      subtitle: Text('${event.startTime}–${event.endTime}'),
      trailing: TextButton(
        onPressed: _isSubmitting
            ? null
            : () => _chooseStatus(setting, event, record),
        child: Text(
          record?.status.label ?? 'Catat',
          style: TextStyle(
            color: record == null
                ? Theme.of(context).colorScheme.primary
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

class _AttendancePreferences {
  const _AttendancePreferences({
    required this.maxAbsences,
    required this.countPermissionAsAbsence,
    required this.countSickAsAbsence,
  });

  final int maxAbsences;
  final bool countPermissionAsAbsence;
  final bool countSickAsAbsence;
}

class _AttendancePreferencesDialog extends StatefulWidget {
  const _AttendancePreferencesDialog({required this.setting});

  final CourseAttendanceSetting setting;

  @override
  State<_AttendancePreferencesDialog> createState() =>
      _AttendancePreferencesDialogState();
}

class _AttendancePreferencesDialogState
    extends State<_AttendancePreferencesDialog> {
  late final TextEditingController _maxAbsencesController;
  late bool _countPermission;
  late bool _countSick;

  @override
  void initState() {
    super.initState();
    _maxAbsencesController = TextEditingController(
      text: '${widget.setting.maxAbsences}',
    );
    _countPermission = widget.setting.countPermissionAsAbsence;
    _countSick = widget.setting.countSickAsAbsence;
  }

  @override
  void dispose() {
    _maxAbsencesController.dispose();
    super.dispose();
  }

  void _save() {
    final value = int.tryParse(_maxAbsencesController.text.trim());
    if (value == null || value < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan batas absen 0 atau lebih.')),
      );
      return;
    }
    Navigator.of(context).pop(
      _AttendancePreferences(
        maxAbsences: value,
        countPermissionAsAbsence: _countPermission,
        countSickAsAbsence: _countSick,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Batas Kehadiran'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _maxAbsencesController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Batas maksimal alpa',
                suffixText: 'pertemuan',
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _countPermission,
              onChanged: (value) =>
                  setState(() => _countPermission = value ?? false),
              title: const Text('Izin dihitung sebagai absen'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _countSick,
              onChanged: (value) => setState(() => _countSick = value ?? false),
              title: const Text('Sakit dihitung sebagai absen'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _save, child: const Text('Simpan')),
      ],
    );
  }
}
