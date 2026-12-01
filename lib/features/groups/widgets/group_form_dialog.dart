import 'package:flutter/material.dart';

class GroupFormResult {
  const GroupFormResult({
    required this.name,
    this.description,
  });

  final String name;
  final String? description;
}

// Dialog buat / edit grup (controller didispose aman setelah animasi tutup)
class GroupFormDialog extends StatefulWidget {
  const GroupFormDialog({
    super.key,
    required this.title,
    required this.confirmLabel,
    this.initialName = '',
    this.initialDescription = '',
  });

  final String title;
  final String confirmLabel;
  final String initialName;
  final String initialDescription;

  static Future<GroupFormResult?> show(
    BuildContext context, {
    required String title,
    required String confirmLabel,
    String initialName = '',
    String initialDescription = '',
  }) {
    return showDialog<GroupFormResult>(
      context: context,
      builder: (_) => GroupFormDialog(
        title: title,
        confirmLabel: confirmLabel,
        initialName: initialName,
        initialDescription: initialDescription,
      ),
    );
  }

  @override
  State<GroupFormDialog> createState() => _GroupFormDialogState();
}

class _GroupFormDialogState extends State<GroupFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _descController = TextEditingController(text: widget.initialDescription);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final desc = _descController.text.trim();
    Navigator.of(context).pop(
      GroupFormResult(
        name: _nameController.text.trim(),
        description: desc.isEmpty ? null : desc,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Nama Grup',
                hintText: 'Contoh: Pemrograman Mobile',
                border: OutlineInputBorder(),
              ),
              validator: (val) {
                if ((val?.trim() ?? '').isEmpty) {
                  return 'Nama grup wajib diisi';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _descController,
              textCapitalization: TextCapitalization.sentences,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Deskripsi (opsional)',
                hintText: 'Contoh: Kelas A • Ruang Lab 1',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
