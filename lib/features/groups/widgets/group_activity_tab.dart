import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/group_activity_log.dart';

class GroupActivityTab extends StatelessWidget {
  const GroupActivityTab({
    super.key,
    required this.activities,
    required this.isLoading,
    required this.hasMore,
    required this.onRefresh,
    required this.onLoadMore,
    this.errorMessage,
  });

  final List<GroupActivityLog> activities;
  final bool isLoading;
  final bool hasMore;
  final String? errorMessage;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;

  String _formatDate(DateTime date) =>
      DateFormat('d MMM yyyy, HH:mm', 'id_ID').format(date);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                errorMessage!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (activities.isEmpty && isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (activities.isEmpty && errorMessage == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Icon(Icons.history, size: 40),
                  SizedBox(height: 8),
                  Text('Belum ada aktivitas di grup ini.'),
                ],
              ),
            )
          else
            for (final activity in activities)
              Card(
                child: ExpansionTile(
                  leading: CircleAvatar(child: Icon(_iconFor(activity.action))),
                  title: Text(
                    '${activity.actorLabel} ${activity.actionLabel} '
                    '${activity.entityLabel}',
                  ),
                  subtitle: Text(
                    '"${activity.itemTitle}" • '
                    '${_formatDate(activity.createdAt)}',
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
                  children: [
                    for (final detail in activity.details)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(detail),
                        ),
                      ),
                    if (activity.details.isEmpty)
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Tidak ada rincian perubahan.'),
                      ),
                  ],
                ),
              ),
          if (hasMore)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: isLoading ? null : onLoadMore,
                child: Text(isLoading ? 'Memuat...' : 'Muat aktivitas lama'),
              ),
            ),
        ],
      ),
    );
  }

  IconData _iconFor(String action) => switch (action.toUpperCase()) {
    'INSERT' => Icons.add_circle_outline,
    'UPDATE' => Icons.edit_outlined,
    'DELETE' => Icons.delete_outline,
    _ => Icons.history,
  };
}
