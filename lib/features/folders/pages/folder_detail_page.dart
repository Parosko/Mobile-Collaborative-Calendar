import 'package:flutter/material.dart';

import '../../../core/database/supabase_service.dart';
import '../../../core/widgets/app_bottom_navigation_bar.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../attendance/services/attendance_reminder_service.dart';
import '../../notifications/services/event_reminder_service.dart';
import '../../attendance/widgets/attendance_tab.dart';
import '../../calendar/services/folder_calendar_service.dart';
import '../../calendar/widgets/schedule_calendar_view.dart';
import '../../groups/models/study_group.dart';
import '../../groups/pages/group_detail_page.dart';
import '../../groups/services/group_activity_service.dart';
import '../../groups/services/group_service.dart';
import '../../groups/widgets/folder_groups_tab.dart';
import '../../tasks/models/group_task.dart';
import '../../tasks/services/task_service.dart';
import '../../tasks/widgets/task_form_dialog.dart';
import '../../tasks/widgets/task_list_view.dart';
import '../models/semester_folder.dart';
import '../services/semester_folder_service.dart';
import '../widgets/folder_name_dialog.dart';

// Halaman utama folder semester dengan 4 tab: Kalender, Grup, Tugas, Kehadiran
class FolderDetailPage extends StatefulWidget {
  const FolderDetailPage({super.key, required this.folder});

  final SemesterFolder folder;

  @override
  State<FolderDetailPage> createState() => _FolderDetailPageState();
}

class _FolderDetailPageState extends State<FolderDetailPage>
    with WidgetsBindingObserver {
  late SemesterFolder _folder;
  int _currentTabIndex = 0;

  FolderCalendarData _calendarData = const FolderCalendarData(
    groups: [],
    schedules: [],
    changes: [],
    tasks: [],
  );
  List<StudyGroup> _groups = [];
  Set<String> _unreadGroupIds = {};

  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _hasUnreadAttendanceReminders = false;
  int _badgeRefreshGeneration = 0;
  int _attendanceReadGeneration = 0;
  String? _statusMessage;
  String? _notificationBadgeError;

  @override
  void initState() {
    super.initState();
    _folder = widget.folder;
    WidgetsBinding.instance.addObserver(this);
    _loadFolderData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshNotificationBadges();
  }

  // Cache-first: tampilkan cache dulu, lalu ambil data terbaru dari Supabase
  Future<void> _loadFolderData() async {
    if (!SupabaseService.isInitialized) {
      setState(() => _isLoading = false);
      return;
    }

    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    try {
      final cached = await Future.wait([
        FolderCalendarService.instance.getCachedFolderCalendar(_folder.id),
        GroupService.instance.getCachedFolderGroups(_folder.id),
      ]);
      if (mounted) {
        final cal = cached[0] as FolderCalendarData;
        final groups = cached[1] as List<StudyGroup>;
        if (cal.groups.isNotEmpty ||
            cal.schedules.isNotEmpty ||
            cal.tasks.isNotEmpty ||
            groups.isNotEmpty) {
          setState(() {
            _calendarData = cal;
            _groups = groups;
          });
        }
      }
    } catch (_) {
      // Abaikan error cache awal
    }

    try {
      final remote = await Future.wait([
        FolderCalendarService.instance.fetchRemoteFolderCalendar(_folder.id),
        GroupService.instance.fetchFolderGroups(_folder.id),
      ]);
      if (!mounted) return;
      setState(() {
        _calendarData = remote[0] as FolderCalendarData;
        _groups = remote[1] as List<StudyGroup>;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _statusMessage =
            'Belum dapat menyegarkan data dari server (menampilkan data lokal).';
      });
    }

    try {
      await EventReminderService.instance.syncForCurrentUser();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage ??= 'Pengingat lokal belum tersinkron: $error';
      });
    }
    await _refreshNotificationBadges();
  }

  Future<void> _syncEventReminders() async {
    try {
      await EventReminderService.instance.syncForCurrentUser();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Perubahan tersimpan, tetapi pengingat lokal gagal diperbarui: '
            '$error',
          ),
        ),
      );
    }
  }

  Future<void> _refreshNotificationBadges() async {
    final refreshGeneration = ++_badgeRefreshGeneration;
    final attendanceReadGeneration = _attendanceReadGeneration;
    bool? hasUnreadAttendanceReminders;
    Set<String>? unreadGroupIds;
    final errors = <String>[];

    try {
      hasUnreadAttendanceReminders = await AttendanceReminderService.instance
          .hasUnreadAttendanceReminders(
            schedules: _calendarData.schedules,
            changes: _calendarData.changes,
            revisions: _calendarData.revisions,
          );
    } catch (error) {
      errors.add('Pengingat kehadiran: $error');
    }

    try {
      unreadGroupIds = await GroupActivityService.instance.fetchUnreadGroupIds(
        _groups.map((group) => group.id).toList(),
      );
    } catch (error) {
      errors.add('Aktivitas grup: $error');
    }

    if (!mounted || refreshGeneration != _badgeRefreshGeneration) return;
    setState(() {
      if (hasUnreadAttendanceReminders != null &&
          attendanceReadGeneration == _attendanceReadGeneration) {
        _hasUnreadAttendanceReminders = hasUnreadAttendanceReminders;
      }
      if (unreadGroupIds != null) _unreadGroupIds = unreadGroupIds;
      _notificationBadgeError = errors.isEmpty
          ? null
          : 'Status red dot gagal dimuat (${errors.join('; ')}).';
    });
  }

  Future<void> _markAttendanceRemindersRead() async {
    final readGeneration = ++_attendanceReadGeneration;
    try {
      await AttendanceReminderService.instance.markDueAttendanceRemindersRead(
        schedules: _calendarData.schedules,
        changes: _calendarData.changes,
        revisions: _calendarData.revisions,
      );
      if (!mounted) return;
      setState(() {
        if (readGeneration == _attendanceReadGeneration) {
          _hasUnreadAttendanceReminders = false;
          _notificationBadgeError = null;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _notificationBadgeError =
            'Gagal menandai pengingat kehadiran sebagai dibaca: $error',
      );
    }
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal mengubah nama folder: $e')));
    }
  }

  Future<void> _deleteFolder() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Hapus Folder',
      message:
          'Hapus folder "${_folder.name}"? Grup di dalamnya tidak ikut terhapus dari sistem.',
      confirmLabel: 'Hapus',
    );

    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await SemesterFolderService.instance.deleteFolder(_folder.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal menghapus folder: $e')));
    }
  }

  Future<void> _addTask() async {
    if (_groups.isEmpty) return;
    final selectedGroup = _groups.length == 1
        ? _groups.single
        : await showDialog<StudyGroup>(
            context: context,
            builder: (dialogContext) => SimpleDialog(
              title: const Text('Pilih Grup'),
              children: [
                for (final group in _groups)
                  SimpleDialogOption(
                    onPressed: () => Navigator.of(dialogContext).pop(group),
                    child: Text(group.name),
                  ),
              ],
            ),
          );
    if (selectedGroup == null || !mounted) return;
    final result = await TaskFormDialog.show(context);
    if (result == null || !mounted) return;
    setState(() => _isSubmitting = true);
    try {
      final task = await TaskService.instance.createTask(
        groupId: selectedGroup.id,
        groupName: selectedGroup.name,
        title: result.title,
        description: result.description,
        assignedAt: result.assignedAt,
        deadline: result.deadline,
        isPrivate: result.isPrivate,
      );
      if (!mounted) return;
      setState(() {
        _calendarData = FolderCalendarData(
          groups: _calendarData.groups,
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          tasks: [..._calendarData.tasks, task],
          revisions: _calendarData.revisions,
        );
        _isSubmitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tugas berhasil ditambahkan.')),
      );
      await _syncEventReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal menambahkan tugas: $e')));
    }
  }

  Future<void> _editTask(String taskId) async {
    final task = _calendarData.tasks
        .where((item) => item.id == taskId)
        .firstOrNull;
    if (task == null) return;
    final result = await TaskFormDialog.show(
      context,
      initialTask: task,
      canChangePrivacy:
          task.createdBy ==
          (SupabaseService.isInitialized
              ? SupabaseService.client.auth.currentUser?.id
              : null),
    );
    if (result == null || !mounted) return;
    setState(() => _isSubmitting = true);
    try {
      final updated = await TaskService.instance.updateTask(
        task: task,
        title: result.title,
        description: result.description,
        assignedAt: result.assignedAt,
        deadline: result.deadline,
        isPrivate: result.isPrivate,
      );
      if (!mounted) return;
      setState(() {
        _calendarData = FolderCalendarData(
          groups: _calendarData.groups,
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          tasks: [
            for (final item in _calendarData.tasks)
              if (item.id == taskId) updated else item,
          ],
          revisions: _calendarData.revisions,
        );
        _isSubmitting = false;
      });
      await _syncEventReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal memperbarui tugas: $e')));
    }
  }

  Future<void> _deleteTask(String taskId) async {
    final task = _calendarData.tasks
        .where((item) => item.id == taskId)
        .firstOrNull;
    if (task == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Hapus Tugas',
      message: 'Hapus tugas "${task.title}" dari grup?',
      confirmLabel: 'Hapus',
    );
    if (!confirmed || !mounted) return;
    setState(() => _isSubmitting = true);
    try {
      await TaskService.instance.deleteTask(task);
      if (!mounted) return;
      setState(() {
        _calendarData = FolderCalendarData(
          groups: _calendarData.groups,
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          tasks: _calendarData.tasks
              .where((item) => item.id != taskId)
              .toList(),
          revisions: _calendarData.revisions,
        );
        _isSubmitting = false;
      });
      await _syncEventReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal menghapus tugas: $e')));
    }
  }

  Future<void> _updateTaskProgress(String taskId, String status) async {
    try {
      await TaskService.instance.updateProgress(taskId: taskId, status: status);
      if (!mounted) return;
      setState(() {
        _calendarData = FolderCalendarData(
          groups: _calendarData.groups,
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          tasks: [
            for (final task in _calendarData.tasks)
              if (task.id == taskId)
                task.copyWith(progressStatus: status)
              else
                task,
          ],
          revisions: _calendarData.revisions,
        );
      });
      await _syncEventReminders();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui progres tugas: $e')),
      );
    }
  }

  Future<void> _openTaskFromCalendar(GroupTask task) async {
    final group = _groups.where((item) => item.id == task.groupId).firstOrNull;
    if (group == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Grup asal tugas tidak tersedia.')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GroupDetailPage(group: group, initialTabIndex: 1),
      ),
    );
    if (mounted) await _loadFolderData();
  }

  Widget _buildBody() {
    switch (_currentTabIndex) {
      case 0:
        return ScheduleCalendarView(
          groups: _calendarData.groups,
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          revisions: _calendarData.revisions,
          tasks: _calendarData.tasks,
          isLoading: _isLoading,
          statusMessage: _statusMessage,
          onRefresh: _loadFolderData,
          onTapTask: _openTaskFromCalendar,
          onEditTask: _editTask,
          onDeleteTask: _deleteTask,
          emptyStateText: _calendarData.groups.isEmpty
              ? 'Belum ada grup di folder ini.'
              : 'Tidak ada jadwal pada tanggal ini.',
        );
      case 1:
        return FolderGroupsTab(
          folderId: _folder.id,
          folderName: _folder.name,
          groups: _groups,
          unreadGroupIds: _unreadGroupIds,
          isLoading: _isLoading,
          onRefresh: _loadFolderData,
        );
      case 2:
        return TaskListView(
          tasks: _calendarData.tasks,
          isLoading: _isLoading,
          statusMessage: _statusMessage,
          onRefresh: _loadFolderData,
          onEditTask: _editTask,
          onDeleteTask: _deleteTask,
          onProgressChanged: _updateTaskProgress,
          emptyText: _calendarData.groups.isEmpty
              ? 'Tambahkan grup ke folder untuk mulai mengelola tugas.'
              : 'Belum ada tugas di folder ini.',
        );
      case 3:
        return AttendanceTab(
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          revisions: _calendarData.revisions,
          isLoading: _isLoading,
          onRefresh: _loadFolderData,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_folder.name),
        actions: [
          if (_currentTabIndex == 0 ||
              _currentTabIndex == 1 ||
              _currentTabIndex == 2 ||
              _currentTabIndex == 3)
            IconButton(
              tooltip: 'Segarkan',
              onPressed: _isLoading ? null : _loadFolderData,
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
          if (_notificationBadgeError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                _notificationBadgeError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(child: _buildBody()),
        ],
      ),
      floatingActionButton: _currentTabIndex == 2 && _groups.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: _isSubmitting ? null : _addTask,
              icon: const Icon(Icons.add),
              label: const Text('Tambah Tugas'),
            )
          : null,
      bottomNavigationBar: AppBottomNavigationBar(
        selectedIndex: _currentTabIndex,
        onDestinationSelected: (index) {
          setState(() => _currentTabIndex = index);
          if (index == 3) {
            _markAttendanceRemindersRead();
          } else {
            _refreshNotificationBadges();
          }
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Kalender',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _unreadGroupIds.isNotEmpty,
              backgroundColor: Colors.red,
              smallSize: 9,
              child: const Icon(Icons.groups_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _unreadGroupIds.isNotEmpty,
              backgroundColor: Colors.red,
              smallSize: 9,
              child: const Icon(Icons.groups),
            ),
            label: 'Grup',
          ),
          const NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'Tugas',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _hasUnreadAttendanceReminders,
              backgroundColor: Colors.red,
              smallSize: 9,
              child: const Icon(Icons.fact_check_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _hasUnreadAttendanceReminders,
              backgroundColor: Colors.red,
              smallSize: 9,
              child: const Icon(Icons.fact_check),
            ),
            label: 'Kehadiran',
          ),
        ],
      ),
    );
  }
}
