import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/database/supabase_service.dart';
import '../../../core/widgets/app_bottom_navigation_bar.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/feature_placeholder_view.dart';
import '../../notifications/services/event_reminder_service.dart';
import '../../calendar/models/calendar_event.dart';
import '../../calendar/models/group_schedule.dart';
import '../../calendar/widgets/schedule_edit_scope_dialog.dart';
import '../../calendar/widgets/schedule_occurrence_form_dialog.dart';
import '../../calendar/widgets/schedule_form_dialog.dart';
import '../../calendar/widgets/schedule_calendar_view.dart';
import '../../tasks/models/group_task.dart';
import '../../tasks/services/task_service.dart';
import '../../tasks/widgets/task_form_dialog.dart';
import '../../tasks/widgets/task_list_view.dart';
import '../models/group_activity_log.dart';
import '../models/group_invite.dart';
import '../models/group_member.dart';
import '../models/study_group.dart';
import '../services/group_activity_service.dart';
import '../services/group_service.dart';
import '../widgets/group_activity_tab.dart';
import '../widgets/group_form_dialog.dart';
import '../../profile/widgets/profile_avatar.dart';

// Halaman grup kecil: struktur sama seperti folder, tapi scope khusus 1 grup
class GroupDetailPage extends StatefulWidget {
  const GroupDetailPage({
    super.key,
    required this.group,
    this.initialTabIndex = 0,
  });

  final StudyGroup group;
  final int initialTabIndex;

  @override
  State<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage> {
  late StudyGroup _group;
  int _currentTabIndex = 0;

  GroupCalendarData _calendarData = const GroupCalendarData(
    schedules: [],
    changes: [],
    tasks: [],
  );
  List<GroupMember> _members = [];
  List<GroupInvite> _invites = [];
  List<GroupActivityLog> _activityLogs = [];
  bool _hasUnreadActivity = false;

  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _isLoadingActivity = false;
  bool _hasMoreActivity = true;
  int _activityOffset = 0;
  String? _statusMessage;
  String? _activityError;

  @override
  void initState() {
    super.initState();
    _group = widget.group;
    _currentTabIndex = widget.initialTabIndex;
    _loadAll();
    if (_currentTabIndex == 2) {
      _loadActivity();
    } else {
      _refreshUnreadActivity();
    }
  }

  Future<void> _refreshUnreadActivity() async {
    if (!SupabaseService.isInitialized) return;
    try {
      final unreadGroupIds = await GroupActivityService.instance
          .fetchUnreadGroupIds([_group.id]);
      if (!mounted || _currentTabIndex == 2) return;
      setState(() => _hasUnreadActivity = unreadGroupIds.contains(_group.id));
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _activityError = 'Gagal memuat status aktivitas baru: $error',
      );
    }
  }

  Future<void> _loadAll() async {
    if (!SupabaseService.isInitialized) {
      setState(() => _isLoading = false);
      return;
    }

    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    try {
      final cachedCal = await GroupService.instance.getCachedGroupCalendar(
        _group,
      );
      if (mounted &&
          (cachedCal.schedules.isNotEmpty || cachedCal.tasks.isNotEmpty)) {
        setState(() => _calendarData = cachedCal);
      }
    } catch (_) {
      // Abaikan error cache awal
    }

    try {
      final results = await Future.wait([
        GroupService.instance.fetchGroupCalendar(_group),
        GroupService.instance.fetchGroupMembers(_group.id),
        if (_group.isOwner)
          GroupService.instance.fetchGroupInvites(_group.id)
        else
          Future.value(<GroupInvite>[]),
      ]);

      if (!mounted) return;
      final cal = results[0] as GroupCalendarData;
      final members = results[1] as List<GroupMember>;
      final invites = results[2] as List<GroupInvite>;

      final currentUid = SupabaseService.client.auth.currentUser?.id;
      final me = members.where((m) => m.userId == currentUid).firstOrNull;

      setState(() {
        _calendarData = cal;
        _members = members;
        _invites = invites;
        if (me != null) {
          _group = _group.copyWith(myRole: me.role);
        }
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _statusMessage =
            'Belum dapat memuat data terbaru dari server (menampilkan data lokal).';
      });
    }
  }

  Future<void> _loadActivity({bool reset = true}) async {
    if (_isLoadingActivity) return;
    if (!SupabaseService.isInitialized) {
      setState(() {
        _activityError = 'Riwayat aktivitas memerlukan koneksi ke server.';
      });
      return;
    }

    final offset = reset ? 0 : _activityOffset;
    setState(() {
      _isLoadingActivity = true;
      _activityError = null;
    });
    try {
      final page = await GroupActivityService.instance.fetchGroupActivity(
        groupId: _group.id,
        offset: offset,
      );
      if (!mounted) return;
      var markedRead = false;
      String? readError;
      if (reset) {
        try {
          await GroupActivityService.instance.markGroupActivityRead(_group.id);
          markedRead = true;
        } catch (error) {
          readError = 'Gagal menandai aktivitas sebagai dibaca: $error';
        }
      }
      if (!mounted) return;
      setState(() {
        _activityLogs = reset ? page : [..._activityLogs, ...page];
        _activityOffset = _activityLogs.length;
        _hasMoreActivity = page.length == GroupActivityService.pageSize;
        _isLoadingActivity = false;
        if (markedRead) _hasUnreadActivity = false;
        _activityError = readError;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _activityError = 'Gagal memuat riwayat aktivitas: $e';
        _isLoadingActivity = false;
      });
    }
  }

  Future<void> _editGroupInfo() async {
    final result = await GroupFormDialog.show(
      context,
      title: 'Ubah Info Grup',
      confirmLabel: 'Simpan',
      initialName: _group.name,
      initialDescription: _group.description ?? '',
    );
    if (result == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final updated = await GroupService.instance.updateGroupInfo(
        groupId: _group.id,
        name: result.name,
        description: result.description,
        myRole: _group.myRole,
      );
      if (!mounted) return;
      setState(() {
        _group = updated;
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal memperbarui info grup: $e');
    }
  }

  Future<void> _createInvite() async {
    setState(() => _isSubmitting = true);
    try {
      final invite = await GroupService.instance.createInvite(_group.id);
      if (!mounted) return;
      setState(() {
        _invites = [invite, ..._invites];
        _isSubmitting = false;
      });
      await Clipboard.setData(ClipboardData(text: invite.code));
      if (mounted) {
        _showSnack('Kode ${invite.code} dibuat dan disalin.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal membuat kode undangan: $e');
    }
  }

  Future<void> _addSchedule() async {
    final result = await ScheduleFormDialog.show(context);
    if (result == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final schedule = await GroupService.instance.createGroupSchedule(
        group: _group,
        title: result.title,
        description: result.description,
        location: result.location,
        dayTimes: result.dayTimes,
        isRecurring: result.isRecurring,
        isPrivate: result.isPrivate,
        startsOn: result.startsOn,
        endsOn: result.endsOn,
      );
      if (!mounted) return;
      setState(() {
        _calendarData = GroupCalendarData(
          schedules: [..._calendarData.schedules, schedule],
          changes: _calendarData.changes,
          tasks: _calendarData.tasks,
          revisions: _calendarData.revisions,
        );
        _isSubmitting = false;
      });
      _showSnack('Jadwal berhasil ditambahkan.');
      await _syncReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal menambahkan jadwal: $e');
    }
  }

  Future<void> _editSchedule(CalendarEvent event) async {
    final scheduleId = event.scheduleId;
    final schedule = _calendarData.schedules
        .where((item) => item.id == scheduleId)
        .firstOrNull;
    if (schedule == null) return;

    final effectiveSchedule = _effectiveScheduleForEvent(schedule, event);
    final scope = effectiveSchedule.isRecurring
        ? await ScheduleEditScopeDialog.show(context)
        : ScheduleEditScope.occurrence;
    if (scope == null || !mounted) return;

    if (scope == ScheduleEditScope.occurrence) {
      final result = await ScheduleOccurrenceFormDialog.show(
        context,
        event: event,
      );
      if (result == null || !mounted) return;

      setState(() => _isSubmitting = true);
      try {
        final change = await GroupService.instance.saveScheduleOccurrenceChange(
          schedule: schedule,
          event: event,
          title: result.title,
          description: result.description,
          location: result.location,
          newDate: result.date,
          startTime: result.startTime,
          endTime: result.endTime,
        );
        if (!mounted) return;
        final originalDate = event.originalDate ?? event.date;
        setState(() {
          _calendarData = GroupCalendarData(
            schedules: _calendarData.schedules,
            changes: [
              for (final item in _calendarData.changes)
                if (item.scheduleId != scheduleId ||
                    item.originalDate != originalDate)
                  item,
              change,
            ],
            tasks: _calendarData.tasks,
            revisions: _calendarData.revisions,
          );
          _isSubmitting = false;
        });
        _showSnack('Pertemuan berhasil diperbarui.');
        _refreshUnreadActivity();
        await _syncReminders();
      } catch (e) {
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        _showSnack('Gagal memperbarui pertemuan: $e');
      }
      return;
    }

    final result = await ScheduleFormDialog.show(
      context,
      initialSchedule: effectiveSchedule,
      canChangePrivacy:
          schedule.createdBy ==
          (SupabaseService.isInitialized
              ? SupabaseService.client.auth.currentUser?.id
              : null),
      lockStartDate: true,
    );
    if (result == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final effectiveFrom = event.originalDate ?? event.date;
      final revision = await GroupService.instance.saveScheduleRevision(
        schedule: schedule,
        effectiveFrom: effectiveFrom,
        title: result.title,
        description: result.description,
        location: result.location,
        dayTimes: result.dayTimes,
        isRecurring: result.isRecurring,
        isPrivate: result.isPrivate,
        endsOn: result.endsOn,
      );
      if (!mounted) return;
      setState(() {
        _calendarData = GroupCalendarData(
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          tasks: _calendarData.tasks,
          revisions: [
            for (final item in _calendarData.revisions)
              if (item.scheduleId != scheduleId ||
                  item.effectiveFrom != effectiveFrom)
                item,
            revision,
          ],
        );
        _isSubmitting = false;
      });
      _showSnack('Jadwal diperbarui mulai pertemuan ini.');
      _refreshUnreadActivity();
      await _syncReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal memperbarui jadwal: $e');
    }
  }

  GroupSchedule _effectiveScheduleForEvent(
    GroupSchedule schedule,
    CalendarEvent event,
  ) {
    final effectiveFrom = event.originalDate ?? event.date;
    final dateOnly = DateTime(
      effectiveFrom.year,
      effectiveFrom.month,
      effectiveFrom.day,
    );
    final activeRevisions =
        _calendarData.revisions
            .where(
              (revision) =>
                  revision.scheduleId == schedule.id &&
                  !DateTime(
                    revision.effectiveFrom.year,
                    revision.effectiveFrom.month,
                    revision.effectiveFrom.day,
                  ).isAfter(dateOnly),
            )
            .toList()
          ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
    final revision = activeRevisions.isEmpty ? null : activeRevisions.last;
    final daysOfWeek = revision?.daysOfWeek ?? schedule.effectiveDaysOfWeek;
    final dayTimes = revision?.dayTimes ?? schedule.dayTimes;
    final fallbackTime =
        revision?.timeForDay(daysOfWeek.first) ??
        schedule.timeForDay(daysOfWeek.first);

    return GroupSchedule(
      id: schedule.id,
      groupId: schedule.groupId,
      groupName: schedule.groupName,
      createdBy: schedule.createdBy,
      title: revision?.title ?? schedule.title,
      description: revision?.description ?? schedule.description,
      location: revision?.location ?? schedule.location,
      dayOfWeek: daysOfWeek.first,
      daysOfWeek: daysOfWeek,
      isRecurring: revision?.isRecurring ?? schedule.isRecurring,
      isPrivate: schedule.isPrivate || (revision?.isPrivate ?? false),
      dayTimes: dayTimes,
      startTime: revision?.startTime ?? fallbackTime.startTime,
      endTime: revision?.endTime ?? fallbackTime.endTime,
      startsOn: dateOnly,
      endsOn: revision?.endsOn ?? schedule.endsOn,
      version: schedule.version,
    );
  }

  Future<void> _syncReminders() async {
    try {
      await EventReminderService.instance.syncForCurrentUser();
    } catch (error) {
      if (mounted) {
        _showSnack(
          'Perubahan tersimpan, tetapi pengingat lokal gagal diperbarui: '
          '$error',
        );
      }
    }
  }

  Future<void> _deleteSchedule(String scheduleId) async {
    final schedule = _calendarData.schedules
        .where((item) => item.id == scheduleId)
        .firstOrNull;
    if (schedule == null) return;

    final confirmed = await showConfirmDialog(
      context,
      title: 'Hapus Jadwal',
      message: 'Hapus jadwal "${schedule.title}" dari kalender grup?',
      confirmLabel: 'Hapus',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.deleteGroupSchedule(
        groupId: _group.id,
        scheduleId: scheduleId,
      );
      if (!mounted) return;
      setState(() {
        _calendarData = GroupCalendarData(
          schedules: _calendarData.schedules
              .where((item) => item.id != scheduleId)
              .toList(),
          changes: _calendarData.changes
              .where((change) => change.scheduleId != scheduleId)
              .toList(),
          tasks: _calendarData.tasks,
          revisions: _calendarData.revisions
              .where((revision) => revision.scheduleId != scheduleId)
              .toList(),
        );
        _isSubmitting = false;
      });
      _showSnack('Jadwal berhasil dihapus.');
      await _syncReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal menghapus jadwal: $e');
    }
  }

  Future<void> _addTask() async {
    final result = await TaskFormDialog.show(context);
    if (result == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final task = await TaskService.instance.createTask(
        groupId: _group.id,
        groupName: _group.name,
        title: result.title,
        description: result.description,
        assignedAt: result.assignedAt,
        deadline: result.deadline,
        isPrivate: result.isPrivate,
      );
      if (!mounted) return;
      setState(() {
        _calendarData = GroupCalendarData(
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          tasks: [..._calendarData.tasks, task],
          revisions: _calendarData.revisions,
        );
        _isSubmitting = false;
      });
      _showSnack('Tugas berhasil ditambahkan.');
      await _syncReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal menambahkan tugas: $e');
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
        _calendarData = GroupCalendarData(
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
      _showSnack('Tugas berhasil diperbarui.');
      await _syncReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal memperbarui tugas: $e');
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
        _calendarData = GroupCalendarData(
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          tasks: _calendarData.tasks
              .where((item) => item.id != taskId)
              .toList(),
          revisions: _calendarData.revisions,
        );
        _isSubmitting = false;
      });
      _showSnack('Tugas berhasil dihapus.');
      await _syncReminders();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal menghapus tugas: $e');
    }
  }

  Future<void> _updateTaskProgress(String taskId, String status) async {
    try {
      await TaskService.instance.updateProgress(taskId: taskId, status: status);
      if (!mounted) return;
      setState(() {
        _calendarData = GroupCalendarData(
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
      await _syncReminders();
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal memperbarui progres tugas: $e');
    }
  }

  Future<void> _revokeInvite(GroupInvite invite) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cabut Kode Undangan',
      message: 'Cabut kode "${invite.code}" agar tidak bisa dipakai lagi?',
      confirmLabel: 'Cabut',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.revokeInvite(invite.id);
      if (!mounted) return;
      setState(() {
        _invites = _invites.where((i) => i.id != invite.id).toList();
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal mencabut undangan: $e');
    }
  }

  Future<void> _transferOwnership(GroupMember member) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Pindah Kepemilikan',
      message:
          'Jadikan ${member.displayName} sebagai Owner baru? Peranmu akan menjadi Member.',
      confirmLabel: 'Pindahkan',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.transferOwnership(
        groupId: _group.id,
        newOwnerUserId: member.userId,
      );
      if (!mounted) return;
      setState(() {
        _group = _group.copyWith(myRole: 'member');
        _isSubmitting = false;
      });
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal memindahkan kepemilikan: $e');
    }
  }

  Future<void> _removeMember(GroupMember member) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Keluarkan Anggota',
      message: 'Keluarkan ${member.displayName} dari grup "${_group.name}"?',
      confirmLabel: 'Keluarkan',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.removeMember(
        groupId: _group.id,
        userId: member.userId,
      );
      if (!mounted) return;
      setState(() {
        _members = _members.where((m) => m.id != member.id).toList();
        _isSubmitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal mengeluarkan anggota: $e');
    }
  }

  Future<void> _leaveGroup() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Keluar Grup',
      message: 'Yakin ingin keluar dari grup "${_group.name}"?',
      confirmLabel: 'Keluar',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.leaveGroup(_group.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal keluar dari grup: $e');
    }
  }

  Future<void> _deleteGroup() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Hapus Grup',
      message:
          'Grup "${_group.name}" akan dihapus permanen untuk seluruh anggota. Lanjutkan?',
      confirmLabel: 'Hapus',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      await GroupService.instance.deleteGroup(_group.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Gagal menghapus grup: $e');
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openTaskFromCalendar(GroupTask task) async {
    if (_currentTabIndex != 1) {
      setState(() => _currentTabIndex = 1);
    }
  }

  Widget _buildBody() {
    switch (_currentTabIndex) {
      case 0:
        return ScheduleCalendarView(
          groups: const [],
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          isLoading: _isLoading,
          statusMessage: _statusMessage,
          showGroupFilter: false,
          showGroupName: false,
          onRefresh: _loadAll,
          onEditSchedule: _editSchedule,
          onDeleteSchedule: _deleteSchedule,
          tasks: _calendarData.tasks,
          onEditTask: _editTask,
          onDeleteTask: _deleteTask,
          onTapTask: _openTaskFromCalendar,
          emptyStateText: 'Belum ada jadwal di grup ini.',
        );
      case 1:
        return TaskListView(
          tasks: _calendarData.tasks,
          isLoading: _isLoading,
          statusMessage: _statusMessage,
          onRefresh: _loadAll,
          showGroupName: false,
          onEditTask: _editTask,
          onDeleteTask: _deleteTask,
          onProgressChanged: _updateTaskProgress,
          emptyText: 'Belum ada tugas di grup ini.',
        );
      case 2:
        return GroupActivityTab(
          activities: _activityLogs,
          isLoading: _isLoadingActivity,
          hasMore: _hasMoreActivity,
          errorMessage: _activityError,
          onRefresh: () => _loadActivity(),
          onLoadMore: () => _loadActivity(reset: false),
        );
      case 3:
        return _buildMembersTab();
      case 4:
        return _buildSettingsTab();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildMembersTab() {
    final theme = Theme.of(context);
    final currentUid = SupabaseService.isInitialized
        ? SupabaseService.client.auth.currentUser?.id
        : null;

    if (_members.isEmpty && !_isLoading) {
      return const FeaturePlaceholderView(
        icon: Icons.people_outline,
        title: 'Belum Ada Anggota',
        description: 'Daftar anggota grup akan tampil di sini.',
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _members.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final member = _members[index];
          final isSelf = member.userId == currentUid;

          return Card(
            child: ListTile(
              leading: ProfileAvatar(
                avatarPath: member.avatarUrl,
                displayName: member.displayName,
                radius: 20,
                backgroundColor: member.isOwner
                    ? theme.colorScheme.primaryContainer
                    : theme.colorScheme.surfaceContainerHighest,
                foregroundColor: member.isOwner
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
              title: Text(
                isSelf ? '${member.displayName} (Kamu)' : member.displayName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(member.isOwner ? 'Owner' : 'Member'),
              trailing: (_group.isOwner && !member.isOwner)
                  ? PopupMenuButton<String>(
                      enabled: !_isSubmitting,
                      onSelected: (value) {
                        if (value == 'transfer') _transferOwnership(member);
                        if (value == 'remove') _removeMember(member);
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'transfer',
                          child: Text('Jadikan Owner'),
                        ),
                        PopupMenuItem(
                          value: 'remove',
                          child: Text('Keluarkan'),
                        ),
                      ],
                    )
                  : null,
            ),
          );
        },
      ),
    );
  }

  Widget _buildSettingsTab() {
    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Informasi Grup',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              title: Text(
                _group.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                (_group.description != null && _group.description!.isNotEmpty)
                    ? _group.description!
                    : 'Tidak ada deskripsi',
              ),
              trailing: _group.isOwner
                  ? IconButton(
                      tooltip: 'Ubah Info Grup',
                      onPressed: _isSubmitting ? null : _editGroupInfo,
                      icon: const Icon(Icons.edit_outlined),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Kode Undangan',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (_group.isOwner)
                FilledButton.tonalIcon(
                  onPressed: _isSubmitting ? null : _createInvite,
                  icon: const Icon(Icons.add),
                  label: const Text('Buat Kode'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!_group.isOwner)
            const Card(
              child: ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Hanya Owner yang dapat mengelola undangan'),
              ),
            )
          else if (_invites.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.link_off_outlined),
                title: Text('Belum ada kode undangan aktif'),
                subtitle: Text('Ketuk "Buat Kode" untuk mengundang anggota.'),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < _invites.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.vpn_key_outlined),
                      title: Text(
                        _invites[i].code,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      subtitle: Text(
                        _invites[i].isActive
                            ? 'Dipakai ${_invites[i].usesCount}x'
                            : 'Kedaluwarsa',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Salin Kode',
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: _invites[i].code),
                              );
                              _showSnack('Kode ${_invites[i].code} disalin.');
                            },
                            icon: const Icon(Icons.copy_outlined),
                          ),
                          IconButton(
                            tooltip: 'Cabut Kode',
                            onPressed: _isSubmitting
                                ? null
                                : () => _revokeInvite(_invites[i]),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 20),
          Text(
            'Notifikasi',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          const Card(
            child: ListTile(
              enabled: false,
              leading: Icon(Icons.notifications_outlined),
              title: Text('Pembaruan Grup'),
              subtitle: Text(
                'Perubahan jadwal dan tugas ditandai di tab Aktivitas.',
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (_group.isOwner)
            OutlinedButton.icon(
              onPressed: _isSubmitting ? null : _deleteGroup,
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Hapus Grup untuk Semua Anggota'),
            )
          else
            OutlinedButton.icon(
              onPressed: _isSubmitting ? null : _leaveGroup,
              icon: const Icon(Icons.exit_to_app),
              label: const Text('Keluar dari Grup'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_group.name),
        actions: [
          if (_currentTabIndex == 0 ||
              _currentTabIndex == 1 ||
              _currentTabIndex == 2 ||
              _currentTabIndex == 3)
            IconButton(
              tooltip: 'Segarkan',
              onPressed: _currentTabIndex == 2
                  ? (_isLoadingActivity ? null : _loadActivity)
                  : (_isLoading ? null : _loadAll),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      floatingActionButton: _currentTabIndex == 0 || _currentTabIndex == 1
          ? FloatingActionButton.extended(
              onPressed: _isSubmitting
                  ? null
                  : _currentTabIndex == 0
                  ? _addSchedule
                  : _addTask,
              icon: const Icon(Icons.add),
              label: Text(
                _currentTabIndex == 0 ? 'Tambah Jadwal' : 'Tambah Tugas',
              ),
            )
          : null,
      body: Column(
        children: [
          if (_isLoading || _isSubmitting) const LinearProgressIndicator(),
          Expanded(child: _buildBody()),
        ],
      ),
      bottomNavigationBar: AppBottomNavigationBar(
        selectedIndex: _currentTabIndex,
        onDestinationSelected: (index) {
          setState(() => _currentTabIndex = index);
          if (index == 2) {
            _loadActivity();
          } else {
            _refreshUnreadActivity();
          }
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Kalender',
          ),
          const NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'Tugas',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _hasUnreadActivity,
              backgroundColor: Colors.red,
              smallSize: 9,
              child: Icon(Icons.history_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _hasUnreadActivity,
              backgroundColor: Colors.red,
              smallSize: 9,
              child: Icon(Icons.history),
            ),
            label: 'Aktivitas',
          ),
          const NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Anggota',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Pengaturan',
          ),
        ],
      ),
    );
  }
}
