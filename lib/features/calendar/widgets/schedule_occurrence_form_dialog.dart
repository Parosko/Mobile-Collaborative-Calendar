import 'package:flutter/material.dart';

import '../models/calendar_event.dart';

class ScheduleOccurrenceFormResult {
  const ScheduleOccurrenceFormResult({
    required this.title,
    required this.description,
    required this.location,
    required this.date,
    required this.startTime,
    required this.endTime,
  });

  final String title;
  final String description;
  final String location;
  final DateTime date;
  final String startTime;
  final String endTime;
}

class ScheduleOccurrenceFormDialog extends StatefulWidget {
  const ScheduleOccurrenceFormDialog({super.key, required this.event});

  final CalendarEvent event;

  static Future<ScheduleOccurrenceFormResult?> show(
    BuildContext context, {
    required CalendarEvent event,
  }) {
    return showDialog<ScheduleOccurrenceFormResult>(
      context: context,
      builder: (_) => ScheduleOccurrenceFormDialog(event: event),
    );
  }

  @override
  State<ScheduleOccurrenceFormDialog> createState() =>
      _ScheduleOccurrenceFormDialogState();
}

class _ScheduleOccurrenceFormDialogState
    extends State<ScheduleOccurrenceFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _locationController;
  late DateTime _date;
  late TimeOfDay _start;
  late TimeOfDay _end;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.event.title);
    _descriptionController = TextEditingController(
      text: widget.event.description ?? '',
    );
    _locationController = TextEditingController(
      text: widget.event.location ?? '',
    );
    _date = DateUtils.dateOnly(widget.event.date);
    _start = _parseTime(widget.event.startTime);
    _end = _parseTime(widget.event.endTime);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  TimeOfDay _parseTime(String value) {
    final parts = value.split(':');
    final hour = int.tryParse(parts.first) ?? 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return TimeOfDay(hour: hour, minute: minute);
  }

  String _formatTime(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;
    setState(() => _date = DateUtils.dateOnly(selected));
  }

  Future<void> _selectTime({required bool start}) async {
    final selected = await showTimePicker(
      context: context,
      initialTime: start ? _start : _end,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (start) {
        _start = selected;
      } else {
        _end = selected;
      }
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final startMinutes = _start.hour * 60 + _start.minute;
    final endMinutes = _end.hour * 60 + _end.minute;
    if (endMinutes <= startMinutes) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Jam selesai harus setelah jam mulai.')),
      );
      return;
    }
    Navigator.pop(
      context,
      ScheduleOccurrenceFormResult(
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim(),
        location: _locationController.text.trim(),
        date: _date,
        startTime: _formatTime(_start),
        endTime: _formatTime(_end),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ubah pertemuan'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _titleController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nama jadwal'),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Nama jadwal wajib diisi'
                    : null,
              ),
              TextFormField(
                controller: _descriptionController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Deskripsi'),
                minLines: 1,
                maxLines: 3,
              ),
              TextFormField(
                controller: _locationController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Lokasi'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tanggal'),
                subtitle: Text(
                  MaterialLocalizations.of(context).formatFullDate(_date),
                ),
                onTap: _selectDate,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _selectTime(start: true),
                      icon: const Icon(Icons.schedule),
                      label: Text(_formatTime(_start)),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('-'),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _selectTime(start: false),
                      icon: const Icon(Icons.schedule),
                      label: Text(_formatTime(_end)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Simpan')),
      ],
    );
  }
}
