import 'package:flutter/material.dart';

import '../../../core/database/supabase_service.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/feature_placeholder_view.dart';
import '../../calendar/services/folder_calendar_service.dart';
import '../../calendar/widgets/schedule_calendar_view.dart';
import '../../groups/models/study_group.dart';
import '../../groups/services/group_service.dart';
import '../../groups/widgets/folder_groups_tab.dart';
import '../models/semester_folder.dart';
import '../services/semester_folder_service.dart';
import '../widgets/folder_name_dialog.dart';

// Halaman utama folder semester dengan 4 tab: Kalender, Grup, Tugas, Kehadiran
class FolderDetailPage extends StatefulWidget {
  const FolderDetailPage({
    super.key,
    required this.folder,
  });

  final SemesterFolder folder;

  @override
  State<FolderDetailPage> createState() => _FolderDetailPageState();
}

class _FolderDetailPageState extends State<FolderDetailPage> {
  late SemesterFolder _folder;
  int _currentTabIndex = 0;

  FolderCalendarData _calendarData = const FolderCalendarData(
    groups: [],
    schedules: [],
    changes: [],
  );
  List<StudyGroup> _groups = [];

  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _folder = widget.folder;
    _loadFolderData();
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
        if (cal.groups.isNotEmpty || cal.schedules.isNotEmpty || groups.isNotEmpty) {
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengubah nama folder: $e')),
      );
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menghapus folder: $e')),
      );
    }
  }

  Widget _buildBody() {
    switch (_currentTabIndex) {
      case 0:
        return ScheduleCalendarView(
          groups: _calendarData.groups,
          schedules: _calendarData.schedules,
          changes: _calendarData.changes,
          isLoading: _isLoading,
          statusMessage: _statusMessage,
          onRefresh: _loadFolderData,
          emptyStateText: _calendarData.groups.isEmpty
              ? 'Belum ada grup di folder ini.'
              : 'Tidak ada jadwal pada tanggal ini.',
        );
      case 1:
        return FolderGroupsTab(
          folderId: _folder.id,
          folderName: _folder.name,
          groups: _groups,
          isLoading: _isLoading,
          onRefresh: _loadFolderData,
        );
      case 2:
        return FeaturePlaceholderView(
          icon: Icons.assignment_outlined,
          title: 'Tugas ${_folder.name}',
          description:
              'Daftar tugas gabungan dan status progres pribadi dari grup di folder ini akan hadir di tahap berikutnya.',
        );
      case 3:
        return const FeaturePlaceholderView(
          icon: Icons.fact_check_outlined,
          title: 'Kehadiran Pribadi',
          description:
              'Pencatatan kehadiran dan batas ketidakhadiran per mata kuliah akan ditambahkan di tahap berikutnya.',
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
          if (_currentTabIndex == 0 || _currentTabIndex == 1)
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
          Expanded(child: _buildBody()),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentTabIndex,
        onDestinationSelected: (index) {
          setState(() => _currentTabIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Kalender',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: 'Grup',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'Tugas',
          ),
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: 'Kehadiran',
          ),
        ],
      ),
    );
  }
}
