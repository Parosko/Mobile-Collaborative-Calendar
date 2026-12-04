import 'package:flutter/material.dart';

import '../../attendance/services/attendance_reminder_service.dart';
import '../../calendar/services/folder_calendar_service.dart';
import '../../auth/models/user_profile.dart';
import '../../auth/services/auth_service.dart';
import '../../../core/database/supabase_service.dart';
import '../../folders/models/semester_folder.dart';
import '../../folders/pages/folder_detail_page.dart';
import '../../folders/services/semester_folder_service.dart';
import '../../folders/widgets/folder_name_dialog.dart';
import '../../groups/services/group_activity_service.dart';
import '../../profile/pages/profile_page.dart';
import '../../profile/widgets/profile_avatar.dart';
import '../../notifications/services/event_reminder_service.dart';

// Beranda utama: daftar folder semester pribadi
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  List<SemesterFolder> _folders = [];
  UserProfile? _profile;
  Set<String> _unreadFolderIds = {};
  int _unreadActivityGroupCount = 0;
  int _unreadAttendanceScheduleCount = 0;
  bool _isLoading = true;
  bool _isSubmitting = false;
  int _folderBadgeGeneration = 0;
  String? _statusMessage;
  String? _profileError;
  String? _reminderError;
  String? _folderBadgeError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadFolders();
    _loadProfile();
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

  Future<void> _loadProfile() async {
    if (!SupabaseService.isInitialized) return;

    try {
      final cached = await AuthService.instance.getCachedProfile();
      if (mounted && cached != null) {
        setState(() => _profile = cached);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _profileError = 'Profil lokal gagal dimuat: $error');
      }
    }

    try {
      final remote = await AuthService.instance.fetchRemoteProfile();
      if (!mounted) return;
      setState(() {
        _profile = remote ?? _profile;
        _profileError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _profileError = 'Profil gagal disegarkan: $error');
    }
  }

  String get _displayName {
    final profileName = _profile?.displayName.trim() ?? '';
    if (profileName.isNotEmpty) return profileName;
    if (!SupabaseService.isInitialized) return 'Pengguna';

    final user = AuthService.instance.currentUser;
    final metadataName = user?.userMetadata?['display_name'];
    if (metadataName is String && metadataName.trim().isNotEmpty) {
      return metadataName.trim();
    }
    final email = user?.email;
    if (email != null && email.contains('@')) return email.split('@').first;
    return 'Pengguna';
  }

  Future<void> _refreshHome() async {
    await Future.wait([_loadFolders(), _loadProfile()]);
  }

  Future<void> _refreshFolderNotificationBadges() async {
    final generation = ++_folderBadgeGeneration;
    final folders = List<SemesterFolder>.of(_folders);
    if (folders.isEmpty) {
      if (mounted) {
        setState(() {
          _unreadFolderIds = {};
          _unreadActivityGroupCount = 0;
          _unreadAttendanceScheduleCount = 0;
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
        _unreadActivityGroupCount = unreadGroupIds.length;
        _unreadAttendanceScheduleCount = unreadScheduleIds.length;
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

  Future<void> _openProfile() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ProfilePage()));
    if (mounted) await _loadProfile();
  }

  bool get _hasWelcomeUpdates =>
      _folderBadgeError == null &&
      (_unreadActivityGroupCount > 0 || _unreadAttendanceScheduleCount > 0);

  String get _welcomeSubtitle {
    final hasGroupActivity = _unreadActivityGroupCount > 0;
    final hasAttendanceReminders = _unreadAttendanceScheduleCount > 0;

    if (_folderBadgeError != null ||
        (!hasGroupActivity && !hasAttendanceReminders)) {
      return 'Atur jadwal kuliahmu dengan lebih mudah.';
    }

    final groupActivity = hasGroupActivity
        ? 'aktivitas baru di $_unreadActivityGroupCount grup'
        : '';
    final attendanceReminders = hasAttendanceReminders
        ? 'pengingat kehadiran di $_unreadAttendanceScheduleCount jadwal'
        : '';
    final updates = hasGroupActivity && hasAttendanceReminders
        ? '$groupActivity dan $attendanceReminders'
        : groupActivity + attendanceReminders;

    return 'Ada $updates. Ketuk untuk melihat folder terkait.';
  }

  Future<void> _openUnreadFolder() async {
    if (!_hasWelcomeUpdates) return;

    for (final folder in _folders) {
      if (_unreadFolderIds.contains(folder.id)) {
        await _openFolder(folder);
        return;
      }
    }
  }

  Widget _buildWelcomeCard(ThemeData theme) {
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.primaryContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _hasWelcomeUpdates ? _openUnreadFolder : null,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              ProfileAvatar(
                avatarPath: _profile?.avatarUrl,
                displayName: _displayName,
                radius: 28,
                backgroundColor: theme.colorScheme.surface,
                foregroundColor: theme.colorScheme.onSurface,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Selamat datang,',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _welcomeSubtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                _hasWelcomeUpdates
                    ? Icons.arrow_forward_rounded
                    : Icons.waving_hand_rounded,
                color: theme.colorScheme.primary,
                size: 24,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyFoldersState(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          children: [
            Icon(
              Icons.folder_open_rounded,
              size: 52,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              'Belum Ada Folder Semester',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Buat folder untuk mulai mengelompokkan grup akademikmu.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _isSubmitting ? null : _showCreateFolderDialog,
              icon: const Icon(Icons.add),
              label: const Text('Buat Folder Pertama'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Jadwalin',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              tooltip: 'Profil',
              onPressed: _openProfile,
              icon: ProfileAvatar(
                avatarPath: _profile?.avatarUrl,
                displayName: _displayName,
                radius: 18,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                foregroundColor: theme.colorScheme.onSurfaceVariant,
              ),
            ),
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
              onRefresh: _refreshHome,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  _buildWelcomeCard(theme),
                  if (_profileError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _profileError!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Folder Semester',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _folders.isEmpty
                                  ? 'Kelompokkan grup akademikmu di sini'
                                  : '${_folders.length} folder semester',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_folders.isNotEmpty)
                        Icon(
                          Icons.folder_copy_outlined,
                          color: theme.colorScheme.primary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_folders.isEmpty && !_isLoading)
                    _buildEmptyFoldersState(theme)
                  else
                    for (final folder in _folders) ...[
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          leading: Badge(
                            isLabelVisible: _unreadFolderIds.contains(
                              folder.id,
                            ),
                            backgroundColor: theme.colorScheme.error,
                            smallSize: 9,
                            child: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              child: Icon(
                                Icons.folder_rounded,
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                          title: Text(
                            folder.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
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
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
