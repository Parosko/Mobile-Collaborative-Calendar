import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class ScheduleFormResult {
  const ScheduleFormResult({
    required this.title,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.startsOn,
    this.description,
    this.location,
    this.endsOn,
  });

  final String title;
  final String? description;
  final String? location;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final DateTime startsOn;
  final DateTime? endsOn;
}

class ScheduleFormDialog extends StatefulWidget {
  const ScheduleFormDialog({super.key});

  static Future<ScheduleFormResult?> show(BuildContext context) {
    return showDialog<ScheduleFormResult>(
      context: context,
      builder: (_) => const ScheduleFormDialog(),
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
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();

  int _dayOfWeek = 1;
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 10, minute: 0);
  DateTime _startsOn = DateUtils.dateOnly(DateTime.now());
  DateTime? _endsOn;
  bool _hasEndDate = false;

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) =>
      DateFormat('d MMMM yyyy', 'id_ID').format(date);

  String _formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  Future<void> _selectTime({required bool isStart}) async {
    final selected = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startTime = selected;
      } else {
        _endTime = selected;
      }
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

    final startMinutes = _startTime.hour * 60 + _startTime.minute;
    final endMinutes = _endTime.hour * 60 + _endTime.minute;
    if (endMinutes <= startMinutes) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Jam selesai harus setelah jam mulai.')),
      );
      return;
    }

    final description = _descriptionController.text.trim();
    final location = _locationController.text.trim();
    Navigator.of(context).pop(
      ScheduleFormResult(
        title: _titleController.text.trim(),
        description: description.isEmpty ? null : description,
        location: location.isEmpty ? null : location,
        dayOfWeek: _dayOfWeek,
        startTime: _formatTime(_startTime),
        endTime: _formatTime(_endTime),
        startsOn: _startsOn,
        endsOn: _hasEndDate ? _endsOn : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tambah Jadwal Grup'),
      content: SingleChildScrollView(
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
              DropdownButtonFormField<int>(
                initialValue: _dayOfWeek,
                decoration: const InputDecoration(
                  labelText: 'Hari',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final day in _weekdays)
                    DropdownMenuItem(value: day.value, child: Text(day.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _dayOfWeek = value);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _selectTime(isStart: true),
                      icon: const Icon(Icons.schedule),
                      label: Text(_formatTime(_startTime)),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('-'),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _selectTime(isStart: false),
                      icon: const Icon(Icons.schedule),
                      label: Text(_formatTime(_endTime)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Mulai berlaku'),
                subtitle: Text(_formatDate(_startsOn)),
                onTap: () => _selectDate(isStart: true),
              ),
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
              const SizedBox(height: 8),
              TextFormField(
                controller: _locationController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Lokasi (opsional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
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
        FilledButton(onPressed: _submit, child: const Text('Tambah')),
      ],
    );
  }
}
