import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/group_task.dart';

class TaskFormResult {
  const TaskFormResult({
    required this.title,
    required this.assignedAt,
    required this.isPrivate,
    this.description,
    this.deadline,
  });

  final String title;
  final String? description;
  final DateTime assignedAt;
  final DateTime? deadline;
  final bool isPrivate;
}

class TaskFormDialog extends StatefulWidget {
  const TaskFormDialog({
    super.key,
    this.initialTask,
    this.canChangePrivacy = true,
  });

  final GroupTask? initialTask;
  final bool canChangePrivacy;

  static Future<TaskFormResult?> show(
    BuildContext context, {
    GroupTask? initialTask,
    bool canChangePrivacy = true,
  }) {
    return showDialog<TaskFormResult>(
      context: context,
      builder: (_) => TaskFormDialog(
        initialTask: initialTask,
        canChangePrivacy: canChangePrivacy,
      ),
    );
  }

  @override
  State<TaskFormDialog> createState() => _TaskFormDialogState();
}

class _TaskFormDialogState extends State<TaskFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late DateTime _assignedAt;
  DateTime? _deadline;
  bool _isPrivate = false;

  @override
  void initState() {
    super.initState();
    final task = widget.initialTask;
    _titleController = TextEditingController(text: task?.title ?? '');
    _descriptionController = TextEditingController(
      text: task?.description ?? '',
    );
    _assignedAt = task?.assignedAt ?? DateTime.now();
    _deadline = task?.deadline;
    _isPrivate = task?.isPrivate ?? false;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime date) =>
      DateFormat('EEE, d MMM yyyy • HH:mm', 'id_ID').format(date);

  Future<DateTime?> _pickDateTime(DateTime initial) async {
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035, 12, 31),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (_deadline != null && _deadline!.isBefore(_assignedAt)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Deadline tidak boleh sebelum tanggal pemberian.'),
        ),
      );
      return;
    }
    Navigator.of(context).pop(
      TaskFormResult(
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        assignedAt: _assignedAt,
        deadline: _deadline,
        isPrivate: _isPrivate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.initialTask;
    return AlertDialog(
      title: Text(task == null ? 'Tambah Tugas' : 'Ubah Tugas'),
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
                  labelText: 'Nama Tugas',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Nama tugas wajib diisi'
                    : null,
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.assignment_turned_in_outlined),
                title: const Text('Tanggal diberikan'),
                subtitle: Text(_formatDateTime(_assignedAt)),
                onTap: () async {
                  final selected = await _pickDateTime(_assignedAt);
                  if (selected != null && mounted) {
                    setState(() => _assignedAt = selected);
                  }
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_available_outlined),
                title: const Text('Deadline'),
                subtitle: Text(
                  _deadline == null
                      ? 'Tidak ada deadline'
                      : _formatDateTime(_deadline!),
                ),
                trailing: _deadline == null
                    ? null
                    : IconButton(
                        tooltip: 'Hapus deadline',
                        onPressed: () => setState(() => _deadline = null),
                        icon: const Icon(Icons.close),
                      ),
                onTap: () async {
                  final selected = await _pickDateTime(
                    _deadline ?? _assignedAt,
                  );
                  if (selected != null && mounted) {
                    setState(() => _deadline = selected);
                  }
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tugas pribadi'),
                subtitle: Text(
                  widget.canChangePrivacy
                      ? _isPrivate
                            ? 'Hanya kamu yang bisa melihat tugas ini.'
                            : 'Semua anggota grup bisa melihat tugas ini.'
                      : 'Hanya pembuat tugas yang bisa mengubah penanda ini.',
                ),
                value: _isPrivate,
                onChanged: widget.canChangePrivacy
                    ? (value) => setState(() => _isPrivate = value)
                    : null,
              ),
              TextFormField(
                controller: _descriptionController,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Deskripsi (opsional)',
                  border: OutlineInputBorder(),
                ),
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
          child: Text(task == null ? 'Tambah' : 'Simpan'),
        ),
      ],
    );
  }
}
