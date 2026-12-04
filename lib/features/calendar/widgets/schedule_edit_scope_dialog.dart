import 'package:flutter/material.dart';

enum ScheduleEditScope { occurrence, thisAndFuture }

class ScheduleEditScopeDialog extends StatelessWidget {
  const ScheduleEditScopeDialog({super.key});

  static Future<ScheduleEditScope?> show(BuildContext context) {
    return showDialog<ScheduleEditScope>(
      context: context,
      builder: (_) => const ScheduleEditScopeDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ubah jadwal'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pertemuan ini saja'),
            subtitle: const Text(
              'Perubahan hanya berlaku untuk pertemuan ini.',
            ),
            onTap: () => Navigator.pop(context, ScheduleEditScope.occurrence),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pertemuan ini dan seterusnya'),
            subtitle: const Text(
              'Pertemuan sebelumnya tetap memakai jadwal lama.',
            ),
            onTap: () =>
                Navigator.pop(context, ScheduleEditScope.thisAndFuture),
          ),
        ],
      ),
    );
  }
}
