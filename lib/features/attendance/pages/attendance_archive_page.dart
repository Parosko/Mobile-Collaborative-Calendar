import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../calendar/models/calendar_event.dart';
import '../../calendar/models/group_schedule.dart';
import '../models/attendance_models.dart';

class AttendanceArchiveEntry {
  const AttendanceArchiveEntry({
    required this.schedule,
    required this.recordsByDate,
    required this.recentOccurrences,
    this.summary,
  });

  final GroupSchedule schedule;
  final AttendanceSummary? summary;
  final Map<DateTime, AttendanceRecord> recordsByDate;
  final List<CalendarEvent> recentOccurrences;
}

class AttendanceArchivePage extends StatefulWidget {
  const AttendanceArchivePage({
    super.key,
    required this.entries,
    required this.groupLabels,
    required this.onActivate,
  });

  final List<AttendanceArchiveEntry> entries;
  final Map<String, String> groupLabels;
  final Future<bool> Function(GroupSchedule schedule) onActivate;

  @override
  State<AttendanceArchivePage> createState() => _AttendanceArchivePageState();
}

class _AttendanceArchivePageState extends State<AttendanceArchivePage> {
  late final List<AttendanceArchiveEntry> _entries = List.of(widget.entries);
  bool _isActivating = false;

  Future<void> _activate(AttendanceArchiveEntry entry) async {
    setState(() => _isActivating = true);
    final activated = await widget.onActivate(entry.schedule);
    if (!mounted) return;
    setState(() {
      _isActivating = false;
      if (activated) {
        _entries.removeWhere((item) => item.schedule.id == entry.schedule.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupedEntries = <String, List<AttendanceArchiveEntry>>{};
    for (final entry in _entries) {
      groupedEntries.putIfAbsent(entry.schedule.groupId, () => []).add(entry);
    }

    final groupIds = groupedEntries.keys.toList()
      ..sort(
        (left, right) =>
            widget.groupLabels[left]!.compareTo(widget.groupLabels[right]!),
      );
    for (final entries in groupedEntries.values) {
      entries.sort(
        (left, right) => left.schedule.title.toLowerCase().compareTo(
          right.schedule.title.toLowerCase(),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Arsip Kehadiran')),
      body: _entries.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.archive_outlined, size: 48),
                    SizedBox(height: 12),
                    Text('Tidak ada jadwal di arsip.'),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final groupId in groupIds)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ExpansionTile(
                      key: ValueKey('attendance-archive-group-$groupId'),
                      initiallyExpanded: groupIds.length == 1,
                      leading: const Icon(Icons.groups_outlined),
                      title: Text(widget.groupLabels[groupId]!),
                      subtitle: Text(
                        '${groupedEntries[groupId]!.length} jadwal nonaktif',
                      ),
                      children: [
                        for (final entry in groupedEntries[groupId]!)
                          _buildEntry(context, entry),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildEntry(BuildContext context, AttendanceArchiveEntry entry) {
    final summary = entry.summary;
    final summaryText = summary == null
        ? 'Belum pernah diaktifkan'
        : '${summary.totalRecorded} tercatat · ${summary.pending} belum dicatat\n'
              'Hadir ${summary.present} · Izin ${summary.permission} · '
              'Sakit ${summary.sick} · Alpa ${summary.absent}';

    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.event_busy_outlined),
          title: Text(entry.schedule.title),
          subtitle: Text(summaryText),
          trailing: FilledButton.tonalIcon(
            onPressed: _isActivating ? null : () => _activate(entry),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Aktifkan'),
          ),
        ),
        if (entry.recentOccurrences.isNotEmpty)
          ExpansionTile(
            key: ValueKey('attendance-archive-history-${entry.schedule.id}'),
            tilePadding: const EdgeInsets.only(left: 24, right: 16),
            title: const Text('Riwayat pertemuan'),
            subtitle: Text(
              '${entry.recentOccurrences.length} pertemuan terakhir',
            ),
            children: [
              for (final event in entry.recentOccurrences)
                _buildOccurrenceRow(entry, event),
            ],
          ),
      ],
    );
  }

  Widget _buildOccurrenceRow(
    AttendanceArchiveEntry entry,
    CalendarEvent event,
  ) {
    final date = DateTime(event.date.year, event.date.month, event.date.day);
    final record = entry.recordsByDate[date];
    return ListTile(
      dense: true,
      title: Text(DateFormat('EEEE, d MMMM y', 'id_ID').format(event.date)),
      subtitle: Text('${event.startTime}–${event.endTime}'),
      trailing: Text(record?.status.label ?? 'Belum dicatat'),
    );
  }
}
