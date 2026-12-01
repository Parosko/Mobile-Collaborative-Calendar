import 'package:flutter/material.dart';

import '../../../core/widgets/confirm_dialog.dart';
import '../models/study_group.dart';
import '../pages/group_detail_page.dart';
import '../services/group_service.dart';
import 'group_form_dialog.dart';
import 'join_group_dialog.dart';

// Tab daftar grup di dalam folder semester
class FolderGroupsTab extends StatefulWidget {
  const FolderGroupsTab({
    super.key,
    required this.folderId,
    required this.folderName,
    required this.groups,
    required this.isLoading,
    required this.onRefresh,
  });

  final String folderId;
  final String folderName;
  final List<StudyGroup> groups;
  final bool isLoading;
  final Future<void> Function() onRefresh;

  @override
  State<FolderGroupsTab> createState() => _FolderGroupsTabState();
}

class _FolderGroupsTabState extends State<FolderGroupsTab> {
  bool _isSubmitting = false;

  Future<void> _createGroup() async {
    final result = await GroupFormDialog.show(
      context,
      title: 'Buat Grup Baru',
      confirmLabel: 'Buat',
    );
    if (result == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.createGroupInFolder(
        folderId: widget.folderId,
        name: result.name,
        description: result.description,
      );
      if (!mounted) return;
      await widget.onRefresh();
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal membuat grup: $e');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _joinByCode() async {
    final code = await JoinGroupDialog.show(context);
    if (code == null || code.isEmpty || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.joinGroupByCode(
        folderId: widget.folderId,
        code: code,
      );
      if (!mounted) return;
      await widget.onRefresh();
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal bergabung ke grup: $e');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _removeFromFolder(StudyGroup group) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Keluarkan dari Folder',
      message:
          'Keluarkan "${group.name}" dari folder ${widget.folderName}? Grup tidak akan terhapus.',
      confirmLabel: 'Keluarkan',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.removeGroupFromFolder(
        folderId: widget.folderId,
        groupId: group.id,
      );
      if (!mounted) return;
      await widget.onRefresh();
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal mengeluarkan grup: $e');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _openGroup(StudyGroup group) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => GroupDetailPage(group: group),
      ),
    );
    if (mounted) {
      await widget.onRefresh();
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = widget.isLoading || _isSubmitting;

    return Column(
      children: [
        if (_isSubmitting) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : _createGroup,
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Text('Buat Grup'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : _joinByCode,
                  icon: const Icon(Icons.vpn_key_outlined),
                  label: const Text('Gabung Kode'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: widget.groups.isEmpty && !widget.isLoading
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 56),
                      Icon(
                        Icons.groups_outlined,
                        size: 64,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Belum Ada Grup di ${widget.folderName}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Buat grup mata kuliah baru atau gabung dengan kode undangan temanmu.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: widget.groups.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final group = widget.groups[index];
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: theme.colorScheme.primaryContainer,
                            child: Icon(
                              Icons.groups_outlined,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                          title: Text(
                            group.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            group.description?.isNotEmpty == true
                                ? '${group.isOwner ? 'Owner' : 'Member'} • ${group.description}'
                                : (group.isOwner ? 'Owner' : 'Member'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _openGroup(group),
                          trailing: PopupMenuButton<String>(
                            enabled: !busy,
                            onSelected: (value) {
                              if (value == 'remove') _removeFromFolder(group);
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'remove',
                                child: Text('Keluarkan dari Folder'),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
