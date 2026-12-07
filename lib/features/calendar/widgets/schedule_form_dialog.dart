import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/group_schedule.dart';

typedef _DayTimeRange = ({TimeOfDay start, TimeOfDay end});

class ScheduleFormResult {
  const ScheduleFormResult({
    required this.title,
    required this.dayTimes,
    required this.isRecurring,
    required this.startsOn,
    this.description,
    this.location,
    this.endsOn,
    this.isPrivate = false,
  });

  final String title;
  final String? description;
  final String? location;
  final List<ScheduleDayTime> dayTimes;
  final bool isRecurring;
  final bool isPrivate;
  final DateTime startsOn;
  final DateTime? endsOn;

  List<int> get daysOfWeek => dayTimes.map((day) => day.dayOfWeek).toList();
  String get startTime => dayTimes.first.startTime;
  String get endTime => dayTimes.first.endTime;
}

class ScheduleFormDialog extends StatefulWidget {
  const ScheduleFormDialog({
    super.key,
    this.initialSchedule,
    this.canChangePrivacy = true,
    this.lockStartDate = false,
  });

  final GroupSchedule? initialSchedule;
  final bool canChangePrivacy;
  final bool lockStartDate;

  static Future<ScheduleFormResult?> show(
    BuildContext context, {
    GroupSchedule? initialSchedule,
    bool canChangePrivacy = true,
    bool lockStartDate = false,
  }) {
    return showDialog<ScheduleFormResult>(
      context: context,
      builder: (_) => ScheduleFormDialog(
        initialSchedule: initialSchedule,
        canChangePrivacy: canChangePrivacy,
        lockStartDate: lockStartDate,
      ),
    );
  }

  @override
  State<ScheduleFormDialog> createState() => _ScheduleFormDialogState();
}

class _ScheduleFormDialogState extends State<ScheduleFormDialog> {
  static const _weekdays = [
    (value: 1, label: 'Senin'),
    (value: 2, label: 'Selasa'),
    (value: 3, label: 'Rabu'),
    (value: 4, label: 'Kamis'),
    (value: 5, label: 'Jumat'),
    (value: 6, label: 'Sabtu'),
    (value: 0, label: 'Minggu'),
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _locationController;
  final Set<int> _selectedDays = {};
  final Map<int, _DayTimeRange> _dayTimes = {};
  final Map<int, TextEditingController> _dayLocationControllers = {};
  bool _isRecurring = true;
  bool _useDifferentLocations = false;
  bool _isPrivate = false;
  late DateTime _startsOn;
  DateTime? _endsOn;
  bool _hasEndDate = false;

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    for (final controller in _dayLocationControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final schedule = widget.initialSchedule;
    _titleController = TextEditingController(text: schedule?.title ?? '');
    _descriptionController = TextEditingController(
      text: schedule?.description ?? '',
    );
    _locationController = TextEditingController(text: schedule?.location ?? '');
    _isRecurring = schedule?.isRecurring ?? true;
    _isPrivate = schedule?.isPrivate ?? false;
    _startsOn = schedule?.startsOn ?? DateUtils.dateOnly(DateTime.now());
    _endsOn = schedule?.endsOn;
    _hasEndDate = schedule?.endsOn != null;

    final defaultStart = _parseTime(schedule?.startTime ?? '09:00');
    final defaultEnd = _parseTime(schedule?.endTime ?? '10:00');
    for (final day in _weekdays) {
      _dayTimes[day.value] = (start: defaultStart, end: defaultEnd);
      _dayLocationControllers[day.value] = TextEditingController();
    }
    final hasPerDayLocations =
        schedule != null &&
        schedule.isRecurring &&
        schedule.effectiveDaysOfWeek.length >= 2 &&
        schedule.dayTimes.any(
          (dayTime) =>
              dayTime.location != null && dayTime.location!.trim().isNotEmpty,
        );
    _useDifferentLocations = hasPerDayLocations;
    for (final dayTime in schedule?.dayTimes ?? const <ScheduleDayTime>[]) {
      _dayTimes[dayTime.dayOfWeek] = (
        start: _parseTime(dayTime.startTime),
        end: _parseTime(dayTime.endTime),
      );
      _dayLocationControllers[dayTime.dayOfWeek]?.text =
          dayTime.location ??
          (hasPerDayLocations ? (schedule.location ?? '') : '');
    }

    _selectedDays.addAll(
      schedule == null
          ? [1]
          : schedule.isRecurring
          ? schedule.effectiveDaysOfWeek
          : [_startsOn.weekday % 7],
    );
  }

  String _formatDate(DateTime date) =>
      DateFormat('d MMMM yyyy', 'id_ID').format(date);

  TimeOfDay _parseTime(String value) {
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  String _formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  String _weekdayLabel(int dayOfWeek) =>
      _weekdays.firstWhere((day) => day.value == dayOfWeek).label;

  String get _selectedDaysSummary => _weekdays
      .where((day) => _selectedDays.contains(day.value))
      .map((day) => day.label)
      .join(', ');

  String get _dayTimesSummary => _weekdays
      .where((day) => _selectedDays.contains(day.value))
      .map((day) {
        final range = _dayTimes[day.value]!;
        return '${day.label} ${_formatTime(range.start)}–${_formatTime(range.end)}';
      })
      .join(' • ');

  Future<void> _selectDays() async {
    final selectedDays = Set<int>.of(_selectedDays);
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Pilih Hari'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final day in _weekdays)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(day.label),
                    value: selectedDays.contains(day.value),
                    onChanged: (selected) {
                      setDialogState(() {
                        if (selected == true) {
                          selectedDays.add(day.value);
                        } else {
                          selectedDays.remove(day.value);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(selectedDays),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _selectedDays
        ..clear()
        ..addAll(result);
    });
  }

  Future<void> _selectTime(int dayOfWeek, {required bool isStart}) async {
    final range = _dayTimes[dayOfWeek]!;
    final selected = await showTimePicker(
      context: context,
      initialTime: isStart ? range.start : range.end,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _dayTimes[dayOfWeek] = isStart
          ? (start: selected, end: range.end)
          : (start: range.start, end: selected);
    });
  }

  Future<void> _selectDate({required bool isStart}) async {
    final initialDate = isStart ? _startsOn : (_endsOn ?? _startsOn);
    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: isStart ? DateTime(2020) : _startsOn,
      lastDate: DateTime(2035, 12, 31),
      helpText: isStart ? 'Pilih tanggal mulai' : 'Pilih tanggal berakhir',
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startsOn = DateUtils.dateOnly(selected);
        if (_endsOn != null && _endsOn!.isBefore(_startsOn)) {
          _endsOn = _startsOn;
        }
      } else {
        _endsOn = DateUtils.dateOnly(selected);
      }
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (_isRecurring && _selectedDays.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih setidaknya satu hari.')),
      );
      return;
    }

    final description = _descriptionController.text.trim();
    final location = _locationController.text.trim();
    final selectedDays = _isRecurring
        ? _weekdays
              .where((day) => _selectedDays.contains(day.value))
              .map((day) => day.value)
              .toList()
        : [_startsOn.weekday % 7];
    for (final day in selectedDays) {
      final range = _dayTimes[day]!;
      final startMinutes = range.start.hour * 60 + range.start.minute;
      final endMinutes = range.end.hour * 60 + range.end.minute;
      if (endMinutes <= startMinutes) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Jam selesai pada ${_weekdayLabel(day)} harus setelah jam mulai.',
            ),
          ),
        );
        return;
      }
    }

    final usePerDayLocation =
        _isRecurring && selectedDays.length >= 2 && _useDifferentLocations;

    Navigator.of(context).pop(
      ScheduleFormResult(
        title: _titleController.text.trim(),
        description: description.isEmpty ? null : description,
        location: usePerDayLocation
            ? null
            : (location.isEmpty ? null : location),
        dayTimes: selectedDays.map((day) {
          final range = _dayTimes[day]!;
          final dayLocation = usePerDayLocation
              ? _dayLocationControllers[day]!.text.trim()
              : '';
          return ScheduleDayTime(
            dayOfWeek: day,
            startTime: _formatTime(range.start),
            endTime: _formatTime(range.end),
            location: dayLocation.isEmpty ? null : dayLocation,
          );
        }).toList(),
        isRecurring: _isRecurring,
        startsOn: _startsOn,
        endsOn: _isRecurring && _hasEndDate ? _endsOn : null,
        isPrivate: _isPrivate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final initialSchedule = widget.initialSchedule;
    return AlertDialog(
      title: Text(
        initialSchedule == null ? 'Tambah Jadwal Grup' : 'Ubah Jadwal Grup',
      ),
      content: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 8),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _titleController,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nama Jadwal',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Nama jadwal wajib diisi'
                    : null,
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ulangi setiap minggu'),
                subtitle: Text(
                  _isRecurring
                      ? 'Pilih satu atau beberapa hari.'
                      : 'Jadwal hanya berlaku satu kali.',
                ),
                value: _isRecurring,
                onChanged: (value) {
                  setState(() {
                    _isRecurring = value;
                    if (value && _selectedDays.isEmpty) {
                      _selectedDays.add(_startsOn.weekday % 7);
                    }
                  });
                },
              ),
              if (_isRecurring) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hari'),
                  subtitle: Text(
                    _selectedDays.isEmpty
                        ? 'Pilih hari jadwal'
                        : _selectedDaysSummary,
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _selectDays,
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Waktu per hari'),
                  subtitle: Text(
                    _dayTimesSummary.isEmpty
                        ? 'Pilih hari terlebih dahulu'
                        : _dayTimesSummary,
                  ),
                  children: [
                    for (final day in _weekdays)
                      if (_selectedDays.contains(day.value))
                        _buildDayTimeRow(day.value, day.label),
                  ],
                ),
              ] else ...[
                _buildOneTimeControls(),
              ],
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: Text(_isRecurring ? 'Mulai berlaku' : 'Tanggal jadwal'),
                subtitle: Text(_formatDate(_startsOn)),
                onTap: widget.lockStartDate
                    ? null
                    : () => _selectDate(isStart: true),
              ),
              if (_isRecurring) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Jadwal memiliki tanggal akhir'),
                  value: _hasEndDate,
                  onChanged: (value) {
                    setState(() {
                      _hasEndDate = value;
                      if (value && _endsOn == null) _endsOn = _startsOn;
                    });
                  },
                ),
                if (_hasEndDate)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_busy_outlined),
                    title: const Text('Berakhir pada'),
                    subtitle: Text(_formatDate(_endsOn ?? _startsOn)),
                    onTap: () => _selectDate(isStart: false),
                  ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Jadwal pribadi'),
                subtitle: Text(
                  widget.canChangePrivacy
                      ? _isPrivate
                            ? 'Hanya kamu yang bisa melihat jadwal ini.'
                            : 'Semua anggota grup bisa melihat jadwal ini.'
                      : 'Hanya pembuat jadwal yang bisa mengubah penanda ini.',
                ),
                value: _isPrivate,
                onChanged: widget.canChangePrivacy
                    ? (value) => setState(() => _isPrivate = value)
                    : null,
              ),
              const SizedBox(height: 8),
              if (_isRecurring && _selectedDays.length >= 2) ...[
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Lokasi berbeda per hari'),
                  subtitle: const Text(
                    'Atur lokasi berbeda untuk tiap hari yang dipilih.',
                  ),
                  value: _useDifferentLocations,
                  onChanged: (value) {
                    setState(() {
                      _useDifferentLocations = value ?? false;
                      if (_useDifferentLocations) {
                        final sharedLocation = _locationController.text.trim();
                        if (sharedLocation.isNotEmpty) {
                          for (final day in _selectedDays) {
                            final controller = _dayLocationControllers[day]!;
                            if (controller.text.trim().isEmpty) {
                              controller.text = sharedLocation;
                            }
                          }
                        }
                      }
                    });
                  },
                ),
                const SizedBox(height: 8),
              ],
              if (_isRecurring &&
                  _selectedDays.length >= 2 &&
                  _useDifferentLocations) ...[
                for (final day in _weekdays)
                  if (_selectedDays.contains(day.value)) ...[
                    TextFormField(
                      controller: _dayLocationControllers[day.value],
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Lokasi ${day.label} (opsional)',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
              ] else ...[
                TextFormField(
                  controller: _locationController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Lokasi (opsional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _descriptionController,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Deskripsi (opsional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              if (_isRecurring)
                Text(
                  'Jadwal ini berulang setiap minggu pada hari yang dipilih.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(initialSchedule == null ? 'Tambah' : 'Simpan'),
        ),
      ],
    );
  }

  Widget _buildDayTimeRow(int dayOfWeek, String label) {
    final range = _dayTimes[dayOfWeek]!;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => _selectTime(dayOfWeek, isStart: true),
            child: Text(_formatTime(range.start)),
          ),
          const Text('–'),
          TextButton(
            onPressed: () => _selectTime(dayOfWeek, isStart: false),
            child: Text(_formatTime(range.end)),
          ),
        ],
      ),
    );
  }

  Widget _buildOneTimeControls() {
    final dayOfWeek = _startsOn.weekday % 7;
    final range = _dayTimes[dayOfWeek]!;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _selectTime(dayOfWeek, isStart: true),
            icon: const Icon(Icons.schedule),
            label: Text(_formatTime(range.start)),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Text('-'),
        ),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _selectTime(dayOfWeek, isStart: false),
            icon: const Icon(Icons.schedule),
            label: Text(_formatTime(range.end)),
          ),
        ),
      ],
    );
  }
}
