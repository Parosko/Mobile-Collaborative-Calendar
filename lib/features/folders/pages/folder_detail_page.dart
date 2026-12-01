import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/database/supabase_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../calendar/models/calendar_event.dart';
import '../../calendar/services/folder_calendar_service.dart';
import '../../calendar/utils/schedule_resolver.dart';
import '../models/semester_folder.dart';
import '../services/semester_folder_service.dart';
import '../widgets/folder_name_dialog.dart';

// Halaman folder semester: kalender gabungan dari semua grup di folder ini
class FolderDetailPage extends StatefulWidget {
  const FolderDetailPage({
    super.key,
    required this.folder,
  });

  final SemesterFolder folder;

  @override
  State<FolderDetailPage> createState() => _FolderDetailPageState();
}

class _FolderDetailPageState extends State<FolderDetailPage> {
  late SemesterFolder _folder;
  late DateTime _focusedDay;
  late DateTime _selectedDay;
  CalendarFormat _calendarFormat = CalendarFormat.month;

  FolderCalendarData _calendarData = const FolderCalendarData(
    groups: [],
    schedules: [],
    changes: [],
  );
  Map<DateTime, List<CalendarEvent>> _eventsByDay = {};
  String? _selectedGroupId;

  bool _localeReady = false;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _folder = widget.folder;
    final today = ScheduleResolver.dateOnly(DateTime.now());
    _focusedDay = today;
    _selectedDay = today;
    _initLocaleAndLoad();
  }

  // Jaga-jaga kalau hot reload tanpa lewat main(), tetap init locale di sini
  Future<void> _initLocaleAndLoad() async {
    await initializeDateFormatting('id_ID');
    if (!mounted) return;
    setState(() => _localeReady = true);
    await _loadCalendar();
  }

  // Cache-first: tampilkan cache dulu, lalu ambil data terbaru dari Supabase
  Future<void> _loadCalendar() async {
    if (!SupabaseService.isInitialized) {
      setState(() => _isLoading = false);
      return;
    }

    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    try {
      final cached = await FolderCalendarService.instance
          .getCachedFolderCalendar(_folder.id);
      if (mounted &&
          (cached.groups.isNotEmpty || cached.schedules.isNotEmpty)) {
        _applyCalendarData(cached);
      }
    } catch (_) {
      // Abaikan error cache awal
    }

    try {
      final remote = await FolderCalendarService.instance
          .fetchRemoteFolderCalendar(_folder.id);
      if (!mounted) return;
      _applyCalendarData(remote, stopLoading: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _statusMessage =
            'Belum dapat menyegarkan jadwal dari server (menampilkan data lokal).';
      });
    }
  }

  void _applyCalendarData(
    FolderCalendarData data, {
    bool stopLoading = false,
  }) {
    final validGroupFilter = _selectedGroupId != null &&
        data.groups.any((g) => g.id == _selectedGroupId);

    setState(() {
      _calendarData = data;
      if (!validGroupFilter) {
        _selectedGroupId = null;
      }
      if (stopLoading) {
        _isLoading = false;
      }
    });
    _rebuildEventsForVisibleMonth();
  }

  void _rebuildEventsForVisibleMonth() {
    // Buffer +-1 bulan supaya tanggal pinggir kalender ikut terisi
    final rangeStart = DateTime(_focusedDay.year, _focusedDay.month - 1, 1);
    final rangeEnd = DateTime(_focusedDay.year, _focusedDay.month + 2, 0);

    final filteredSchedules = _selectedGroupId == null
        ? _calendarData.schedules
        : _calendarData.schedules
            .where((s) => s.groupId == _selectedGroupId)
            .toList();

    final resolved = ScheduleResolver.resolveForRange(
      schedules: filteredSchedules,
      changes: _calendarData.changes,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
    );

    setState(() => _eventsByDay = resolved);
  }

  List<CalendarEvent> _getEventsForDay(DateTime day) {
    return _eventsByDay[ScheduleResolver.dateOnly(day)] ?? const [];
  }

  Future<void> _renameFolder() async {
    final newName = await FolderNameDialog.show(
      context,
      title: 'Ubah Nama Folder',
      confirmLabel: 'Simpan',
      initialValue: _folder.name,
    );

    if (newName == null ||
        newName.isEmpty ||
        newName == _folder.name ||
        !mounted) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final updated = await SemesterFolderService.instance.renameFolder(
        folderId: _folder.id,
        newName: newName,
      );
      if (!mounted) return;
      setState(() {
        _folder = updated;
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengubah nama folder: $e')),
      );
    }
  }

  Future<void> _deleteFolder() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Folder'),
        content: Text(
          'Hapus folder "${_folder.name}"? Grup di dalamnya tidak ikut terhapus dari sistem.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await SemesterFolderService.instance.deleteFolder(_folder.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menghapus folder: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedEvents = _getEventsForDay(_selectedDay);
    final dateLabel = _localeReady
        ? DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(_selectedDay)
        : DateFormat('EEEE, d MMMM yyyy').format(_selectedDay);

    return Scaffold(
      appBar: AppBar(
        title: Text(_folder.name),
        actions: [
          IconButton(
            tooltip: 'Segarkan Jadwal',
            onPressed: _isLoading ? null : _loadCalendar,
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            enabled: !_isSubmitting,
            onSelected: (value) {
              if (value == 'rename') _renameFolder();
              if (value == 'delete') _deleteFolder();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'rename',
                child: ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Ubah Nama'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  leading: Icon(Icons.delete_outline),
                  title: Text('Hapus Folder'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading || _isSubmitting) const LinearProgressIndicator(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadCalendar,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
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
                      _focusedDay = ScheduleResolver.dateOnly(focusedDay);
                      _rebuildEventsForVisibleMonth();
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
                  ),
                  const Divider(height: 1),
                  if (_statusMessage != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Text(
                        _statusMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (_calendarData.groups.isNotEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Row(
                        children: [
                          FilterChip(
                            label: const Text('Semua Grup'),
                            selected: _selectedGroupId == null,
                            onSelected: (_) {
                              setState(() => _selectedGroupId = null);
                              _rebuildEventsForVisibleMonth();
                            },
                          ),
                          for (final group in _calendarData.groups) ...[
                            const SizedBox(width: 8),
                            FilterChip(
                              label: Text(group.name),
                              selected: _selectedGroupId == group.id,
                              onSelected: (_) {
                                setState(() => _selectedGroupId = group.id);
                                _rebuildEventsForVisibleMonth();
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
                  if (_calendarData.groups.isEmpty && !_isLoading)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Card(
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Padding(
                          padding: EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Icon(Icons.groups_outlined),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Belum ada grup di folder ini. Jadwal gabungan dari grup yang kamu ikuti akan tampil otomatis di kalender ini.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (selectedEvents.isEmpty && !_isLoading)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 20,
                      ),
                      child: Text(
                        'Tidak ada jadwal pada tanggal ini.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    for (final event in selectedEvents)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: _CalendarEventCard(event: event),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarEventCard extends StatelessWidget {
  const _CalendarEventCard({required this.event});

  final CalendarEvent event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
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
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    event.groupName,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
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
