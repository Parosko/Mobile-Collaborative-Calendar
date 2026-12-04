import 'package:flutter/material.dart';

import '../../attendance/services/attendance_reminder_service.dart';
import '../../calendar/services/folder_calendar_service.dart';
import '../../folders/models/semester_folder.dart';
import '../../folders/pages/folder_detail_page.dart';
import '../../folders/services/semester_folder_service.dart';
import '../../folders/widgets/folder_name_dialog.dart';
import '../../groups/services/group_activity_service.dart';
import '../../profile/pages/profile_page.dart';
import '../../notifications/services/event_reminder_service.dart';

// Beranda utama: daftar folder semester pribadi
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  List<SemesterFolder> _folders = [];
  Set<String> _unreadFolderIds = {};
  bool _isLoading = true;
  bool _isSubmitting = false;
  int _folderBadgeGeneration = 0;
  String? _statusMessage;
  String? _reminderError;
  String? _folderBadgeError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadFolders();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncAttendanceReminders();
      _refreshFolderNotificationBadges();
    }
  }

  // Cache-first: tampilkan cache SQLite dulu, lalu refresh dari Supabase
  Future<void> _loadFolders() async {
    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    try {
      final cached = await SemesterFolderService.instance.getCachedFolders();
      if (mounted && cached.isNotEmpty) {
        setState(() => _folders = cached);
      }
    } catch (_) {
      // Abaikan error cache awal
    }

    try {
      final remote = await SemesterFolderService.instance.fetchRemoteFolders();
      if (!mounted) return;
      setState(() {
        _folders = remote;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _statusMessage =
            'Belum dapat memuat data terbaru dari server. Periksa koneksi internet.';
      });
    }

    await _syncAttendanceReminders();
    await _refreshFolderNotificationBadges();
  }

  Future<void> _syncAttendanceReminders() async {
    try {
      await EventReminderService.instance.syncForCurrentUser();
      if (mounted) setState(() => _reminderError = null);
    } catch (error) {
      if (mounted) {
        setState(
          () => _reminderError = 'Pengingat kehadiran belum tersinkron: $error',
        );
      }
    }
  }

  Future<void> _refreshFolderNotificationBadges() async {
    final generation = ++_folderBadgeGeneration;
    final folders = List<SemesterFolder>.of(_folders);
    if (folders.isEmpty) {
      if (mounted) {
        setState(() {
          _unreadFolderIds = {};
          _folderBadgeError = null;
        });
      }
      return;
    }

    try {
      final sourcesByFolder = await FolderCalendarService.instance
          .fetchCalendarSourcesForFolders(
            folders.map((folder) => folder.id).toList(),
          );
      final allGroupIds = sourcesByFolder.values
          .expand((source) => source.groups.map((group) => group.id))
          .toSet()
          .toList();
      final allSchedules = {
        for (final source in sourcesByFolder.values)
          for (final schedule in source.schedules) schedule.id: schedule,
      }.values.toList();
      final allChanges = {
        for (final source in sourcesByFolder.values)
          for (final change in source.changes) change.id: change,
      }.values.toList();
      final allRevisions = {
        for (final source in sourcesByFolder.values)
          for (final revision in source.revisions) revision.id: revision,
      }.values.toList();
      final unreadResults = await Future.wait([
        GroupActivityService.instance.fetchUnreadGroupIds(allGroupIds),
        AttendanceReminderService.instance
            .fetchUnreadAttendanceReminderScheduleIds(
              schedules: allSchedules,
              changes: allChanges,
              revisions: allRevisions,
            ),
      ]);
      final unreadGroupIds = unreadResults[0];
      final unreadScheduleIds = unreadResults[1];
      final unreadFolderIds = <String>{};

      for (final folder in folders) {
        final source = sourcesByFolder[folder.id];
        if (source == null) continue;
        if (source.groups.any((group) => unreadGroupIds.contains(group.id)) ||
            source.schedules.any(
              (schedule) => unreadScheduleIds.contains(schedule.id),
            )) {
          unreadFolderIds.add(folder.id);
        }
      }

      if (!mounted || generation != _folderBadgeGeneration) return;
      setState(() {
        _unreadFolderIds = unreadFolderIds;
        _folderBadgeError = null;
      });
    } catch (error) {
      if (!mounted || generation != _folderBadgeGeneration) return;
      setState(
        () =>
            _folderBadgeError = 'Status notifikasi folder gagal dimuat: $error',
      );
    }
  }

  Future<void> _showCreateFolderDialog() async {
    final folderName = await FolderNameDialog.show(
      context,
      title: 'Buat Folder Semester',
      confirmLabel: 'Buat',
      hintText: 'Contoh: Semester 6',
    );

    if (folderName == null || folderName.isEmpty || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final created = await SemesterFolderService.instance.createFolder(
        name: folderName,
        sortOrder: _folders.length,
      );
      if (!mounted) return;
      setState(() {
        _folders = [..._folders, created];
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal membuat folder: $e')));
    }
  }

  Future<void> _renameFolder(SemesterFolder folder) async {
    final newName = await FolderNameDialog.show(
      context,
      title: 'Ubah Nama Folder',
      confirmLabel: 'Simpan',
      initialValue: folder.name,
    );

    if (newName == null ||
        newName.isEmpty ||
        newName == folder.name ||
        !mounted) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final updated = await SemesterFolderService.instance.renameFolder(
        folderId: folder.id,
        newName: newName,
      );
      if (!mounted) return;
      setState(() {
        _folders = _folders
            .map((item) => item.id == updated.id ? updated : item)
            .toList();
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal mengubah nama folder: $e')));
    }
  }

  Future<void> _deleteFolder(SemesterFolder folder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Folder'),
        content: Text('Yakin ingin menghapus folder "${folder.name}"?'),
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
      await SemesterFolderService.instance.deleteFolder(folder.id);
      if (!mounted) return;
      setState(() {
        _folders = _folders.where((item) => item.id != folder.id).toList();
        _unreadFolderIds = _unreadFolderIds
            .where((id) => id != folder.id)
            .toSet();
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal menghapus folder: $e')));
    }
  }

  Future<void> _openFolder(SemesterFolder folder) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => FolderDetailPage(folder: folder)),
    );
    if (mounted) {
      _loadFolders();
    }
  }

  void _openProfile() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ProfilePage()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Folder Semester'),
        actions: [
          IconButton(
            tooltip: 'Profil',
            onPressed: _openProfile,
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isSubmitting ? null : _showCreateFolderDialog,
        icon: const Icon(Icons.create_new_folder_outlined),
        label: const Text('Buat Folder'),
      ),
      body: Column(
        children: [
          if (_isLoading || _isSubmitting) const LinearProgressIndicator(),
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
          if (_reminderError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                _reminderError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (_folderBadgeError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                _folderBadgeError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadFolders,
              child: _folders.isEmpty && !_isLoading
                  ? ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        const SizedBox(height: 80),
                        Icon(
                          Icons.folder_open_outlined,
                          size: 64,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Belum Ada Folder Semester',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Buat folder utama seperti untuk mengelompokkan grup akademikmu.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Center(
                          child: FilledButton.icon(
                            onPressed: _isSubmitting
                                ? null
                                : _showCreateFolderDialog,
                            icon: const Icon(Icons.add),
                            label: const Text('Buat Folder Pertama'),
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                      itemCount: _folders.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final folder = _folders[index];
                        return Card(
                          child: ListTile(
                            leading: Badge(
                              isLabelVisible: _unreadFolderIds.contains(
                                folder.id,
                              ),
                              backgroundColor: Colors.red,
                              smallSize: 9,
                              child: CircleAvatar(
                                backgroundColor:
                                    theme.colorScheme.primaryContainer,
                                child: Icon(
                                  Icons.folder_outlined,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                            title: Text(
                              folder.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text('Ketuk untuk membuka folder'),
                            onTap: () => _openFolder(folder),
                            trailing: PopupMenuButton<String>(
                              enabled: !_isSubmitting,
                              onSelected: (value) {
                                if (value == 'rename') _renameFolder(folder);
                                if (value == 'delete') _deleteFolder(folder);
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'rename',
                                  child: Text('Ubah Nama'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Hapus'),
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
      ),
    );
  }
}
