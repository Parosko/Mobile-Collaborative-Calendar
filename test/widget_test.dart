import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:table_calendar/table_calendar.dart';

import 'package:project_cc/core/theme/app_colors.dart';
import 'package:project_cc/core/theme/app_theme.dart';
import 'package:project_cc/core/widgets/app_bottom_navigation_bar.dart';
import 'package:project_cc/features/attendance/pages/attendance_archive_page.dart';
import 'package:project_cc/features/attendance/widgets/attendance_tab.dart';
import 'package:project_cc/features/auth/pages/login_page.dart';
import 'package:project_cc/features/auth/pages/register_page.dart';
import 'package:project_cc/features/calendar/models/calendar_event.dart';
import 'package:project_cc/features/calendar/models/group_schedule.dart';
import 'package:project_cc/features/calendar/models/schedule_change.dart';
import 'package:project_cc/features/calendar/models/schedule_revision.dart';
import 'package:project_cc/features/calendar/utils/schedule_resolver.dart';
import 'package:project_cc/features/calendar/widgets/schedule_calendar_view.dart';
import 'package:project_cc/features/calendar/widgets/schedule_form_dialog.dart';
import 'package:project_cc/features/calendar/widgets/schedule_occurrence_form_dialog.dart';
import 'package:project_cc/features/folders/models/semester_folder.dart';
import 'package:project_cc/features/folders/pages/folder_detail_page.dart';
import 'package:project_cc/features/folders/widgets/folder_name_dialog.dart';
import 'package:project_cc/features/groups/models/group_activity_log.dart';
import 'package:project_cc/features/groups/models/group_member.dart';
import 'package:project_cc/features/groups/models/study_group.dart';
import 'package:project_cc/features/groups/pages/group_detail_page.dart';
import 'package:project_cc/features/groups/widgets/group_activity_tab.dart';
import 'package:project_cc/features/groups/widgets/group_form_dialog.dart';
import 'package:project_cc/features/groups/widgets/folder_groups_tab.dart';
import 'package:project_cc/features/home/pages/home_page.dart';
import 'package:project_cc/features/profile/widgets/profile_avatar.dart';
import 'package:project_cc/features/tasks/models/group_task.dart';
import 'package:project_cc/features/tasks/widgets/task_list_view.dart';
import 'package:project_cc/main.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('id_ID');
  });

  test('AppTheme uses standardized ColorScheme and Poppins typography', () {
    final theme = AppTheme.light;

    expect(theme.colorScheme.primary, AppColors.lightColorScheme.primary);
    expect(theme.textTheme.bodyMedium?.fontFamily, contains('Poppins'));
  });

  test('SemesterFolder converts to and from database map', () {
    final folder = SemesterFolder.fromMap({
      'id': 'f-1',
      'user_id': 'u-1',
      'name': 'Semester 6',
      'sort_order': 2,
    });
    expect(folder.id, 'f-1');
    expect(folder.userId, 'u-1');
    expect(folder.name, 'Semester 6');
    expect(folder.sortOrder, 2);

    final dbMap = folder.toDbMap();
    expect(dbMap['name'], 'Semester 6');
    expect(dbMap['sort_order'], 2);
  });

  test('GroupMember reads avatar storage path returned by group RPC', () {
    final member = GroupMember.fromMap({
      'id': 'membership-1',
      'group_id': 'group-1',
      'user_id': 'user-1',
      'role': 'member',
      'avatar_url': 'user-1/avatar.jpg',
    }, displayName: 'Ayu');

    expect(member.displayName, 'Ayu');
    expect(member.avatarUrl, 'user-1/avatar.jpg');
  });

  testWidgets('Database setup screen renders when Supabase is not ready', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('Setup Database'), findsOneWidget);
    expect(find.text('Supabase (PostgreSQL)'), findsOneWidget);
    expect(find.text('SQLite (Cache Lokal)'), findsOneWidget);
  });

  testWidgets('Profile avatar falls back to the member initial', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProfileAvatar(
            avatarPath: null,
            displayName: 'Ayu',
            radius: 20,
            backgroundColor: Colors.blue,
            foregroundColor: Colors.white,
          ),
        ),
      ),
    );

    expect(find.text('A'), findsOneWidget);
  });

  testWidgets('Login page renders form and navigates to Register page', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    expect(find.text('Masuk ke Akun'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);

    await tester.tap(find.text('Daftar'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterPage), findsOneWidget);
    expect(find.text('Buat Akun Baru'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Konfirmasi Password'), findsOneWidget);
  });

  testWidgets(
    'FolderDetailPage renders calendar tab and 4-item NavigationBar',
    (WidgetTester tester) async {
      const folder = SemesterFolder(
        id: 'f-1',
        userId: 'u-1',
        name: 'Semester 6',
      );

      await tester.pumpWidget(
        const MaterialApp(home: FolderDetailPage(folder: folder)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Semester 6'), findsOneWidget);
      expect(find.byType(TableCalendar<CalendarEvent>), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Belum ada grup di folder ini.'), findsOneWidget);

      expect(find.byType(AppBottomNavigationBar), findsOneWidget);
      expect(find.text('Kalender'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).labelBehavior,
        NavigationDestinationLabelBehavior.onlyShowSelected,
      );

      await tester.tap(find.byIcon(Icons.groups_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Buat Grup'), findsOneWidget);
      expect(find.text('Gabung Kode'), findsOneWidget);
      expect(find.text('Belum Ada Grup di Semester 6'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.assignment_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(TaskListView), findsOneWidget);
      expect(
        find.text('Tambahkan grup ke folder untuk mulai mengelola tugas.'),
        findsOneWidget,
      );

      await tester.tap(find.byIcon(Icons.fact_check_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceTab), findsOneWidget);
      expect(
        find.textContaining(
          'Pengaturan dan catatan kehadiran hanya tersimpan di akun Anda.',
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'GroupDetailPage renders Activity, Anggota, and Pengaturan tabs',
    (WidgetTester tester) async {
      const group = StudyGroup(
        id: 'g-1',
        name: 'Pemrograman Mobile',
        createdBy: 'u-1',
        myRole: 'owner',
      );

      await tester.pumpWidget(
        const MaterialApp(home: GroupDetailPage(group: group)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pemrograman Mobile'), findsOneWidget);
      expect(find.byType(TableCalendar<CalendarEvent>), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);

      await tester.tap(find.byIcon(Icons.assignment_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada tugas di grup ini.'), findsOneWidget);
      expect(find.text('Tambah Tugas'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.history_outlined));
      await tester.pumpAndSettle();
      expect(
        find.text('Riwayat aktivitas memerlukan koneksi ke server.'),
        findsOneWidget,
      );

      await tester.tap(find.byIcon(Icons.people_outline));
      await tester.pumpAndSettle();
      expect(find.text('Belum Ada Anggota'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Kode Undangan'), findsOneWidget);
      expect(find.text('Buat Kode'), findsOneWidget);
      expect(find.byTooltip('Ubah Info Grup'), findsOneWidget);
      expect(find.text('Notifikasi'), findsNothing);
      expect(find.text('Pembaruan Grup'), findsNothing);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).labelBehavior,
        NavigationDestinationLabelBehavior.onlyShowSelected,
      );
    },
  );

  testWidgets('HomePage shows Jadwalin welcome and semester folders', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();

    final title = tester.widget<Text>(find.text('Jadwalin'));
    expect(title.style?.fontWeight, FontWeight.bold);
    expect(find.text('Selamat datang,'), findsOneWidget);
    expect(find.text('Folder Semester'), findsOneWidget);
    expect(
      find.text('Atur jadwal kuliahmu dengan lebih mudah.'),
      findsOneWidget,
    );
  });

  testWidgets('Group members cannot access owner-only settings', (
    WidgetTester tester,
  ) async {
    const group = StudyGroup(
      id: 'g-2',
      name: 'Pemrograman Mobile',
      createdBy: 'u-1',
      myRole: 'member',
    );

    await tester.pumpWidget(
      const MaterialApp(home: GroupDetailPage(group: group)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Ubah Info Grup'), findsNothing);
    expect(find.text('Buat Kode'), findsNothing);
    expect(find.text('Hapus Grup untuk Semua Anggota'), findsNothing);
    expect(find.text('Keluar dari Grup'), findsOneWidget);
  });

  testWidgets('Attendance schedules can be filtered by group', (
    WidgetTester tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final schedules = [
      GroupSchedule(
        id: 'schedule-a',
        groupId: 'group-a',
        groupName: 'Grup A',
        title: 'Jadwal A',
        dayOfWeek: today.weekday % 7,
        isRecurring: false,
        startTime: '09:00',
        endTime: '10:00',
        startsOn: today,
      ),
      GroupSchedule(
        id: 'schedule-b',
        groupId: 'group-b',
        groupName: 'Grup B',
        title: 'Jadwal B',
        dayOfWeek: today.weekday % 7,
        isRecurring: false,
        startTime: '11:00',
        endTime: '12:00',
        startsOn: today,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttendanceTab(
            schedules: schedules,
            changes: const [],
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('attendance-group-filter')),
      findsOneWidget,
    );
    expect(
      find.text(
        'Belum ada pencatatan aktif. Buka arsip untuk mengaktifkan jadwal.',
      ),
      findsOneWidget,
    );
    expect(find.text('Jadwal A'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('attendance-group-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grup A').last);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Tidak ada pencatatan aktif di grup ini. Jadwal nonaktif ada di arsip.',
      ),
      findsOneWidget,
    );
    expect(find.text('Arsip (1)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('attendance-archive-button')));
    await tester.pumpAndSettle();

    expect(find.text('Arsip Kehadiran'), findsOneWidget);
    expect(find.text('Jadwal A'), findsOneWidget);
    expect(find.text('Jadwal B'), findsNothing);
  });

  testWidgets('Archived schedule returns to active attendance when enabled', (
    WidgetTester tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final schedule = GroupSchedule(
      id: 'schedule-a',
      groupId: 'group-a',
      groupName: 'Grup A',
      title: 'Jadwal A',
      dayOfWeek: today.weekday % 7,
      isRecurring: false,
      startTime: '09:00',
      endTime: '10:00',
      startsOn: today,
    );
    String? activatedScheduleId;

    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceArchivePage(
          entries: [
            AttendanceArchiveEntry(
              schedule: schedule,
              recordsByDate: const {},
              recentOccurrences: const [],
            ),
          ],
          groupLabels: const {'group-a': 'Grup A'},
          onActivate: (schedule) async {
            activatedScheduleId = schedule.id;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Aktifkan'));
    await tester.pumpAndSettle();

    expect(activatedScheduleId, 'schedule-a');
    expect(find.text('Tidak ada jadwal di arsip.'), findsOneWidget);
  });

  testWidgets('GroupActivityTab shows who changed an item and what changed', (
    WidgetTester tester,
  ) async {
    final activity = GroupActivityLog(
      id: 'a-1',
      groupId: 'g-1',
      actorName: 'Nadia',
      entityType: 'task',
      entityId: 't-1',
      action: 'UPDATE',
      itemTitle: 'Final',
      createdAt: DateTime(2026, 12, 2, 15),
      beforeData: const {'title': 'Draft'},
      afterData: const {'title': 'Final'},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupActivityTab(
            activities: [activity],
            isLoading: false,
            hasMore: false,
            onRefresh: () async {},
            onLoadMore: () {},
          ),
        ),
      ),
    );

    expect(find.text('Nadia mengubah tugas'), findsOneWidget);
    await tester.tap(find.text('Nadia mengubah tugas'));
    await tester.pumpAndSettle();
    expect(find.text('Nama: Draft → Final'), findsOneWidget);
  });

  testWidgets('Schedule cards expose edit and delete actions when enabled', (
    WidgetTester tester,
  ) async {
    var edited = false;
    var deleted = false;
    final today = DateUtils.dateOnly(DateTime.now());
    final dayOfWeek = today.weekday % 7;
    final schedule = GroupSchedule(
      id: 's-1',
      groupId: 'g-1',
      title: 'Rapat Kelompok',
      dayOfWeek: dayOfWeek,
      isRecurring: false,
      startTime: '09:00',
      endTime: '10:00',
      startsOn: today,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleCalendarView(
            groups: const [],
            schedules: [schedule],
            changes: const [],
            showGroupFilter: false,
            onRefresh: () async {},
            onEditSchedule: (_) async {
              edited = true;
            },
            onDeleteSchedule: (_) async {
              deleted = true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rapat Kelompok'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Ubah jadwal'), findsOneWidget);
    expect(find.text('Hapus jadwal'), findsOneWidget);

    await tester.tap(find.text('Ubah jadwal'));
    await tester.pumpAndSettle();
    expect(edited, isTrue);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus jadwal'));
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
  });

  testWidgets('Calendar visuals distinguish schedules and their groups', (
    WidgetTester tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final dayOfWeek = today.weekday % 7;
    final schedules = [
      GroupSchedule(
        id: 'schedule-a',
        groupId: 'group-a',
        groupName: 'Grup A',
        title: 'Kuliah Matematika',
        isPrivate: true,
        dayOfWeek: dayOfWeek,
        isRecurring: false,
        startTime: '09:00',
        endTime: '10:00',
        startsOn: today,
      ),
      GroupSchedule(
        id: 'schedule-b',
        groupId: 'group-b',
        groupName: 'Grup B',
        title: 'Rapat Proyek',
        dayOfWeek: dayOfWeek,
        isRecurring: false,
        startTime: '11:00',
        endTime: '12:00',
        startsOn: today,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleCalendarView(
            groups: const [],
            schedules: schedules,
            changes: const [],
            showGroupFilter: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kuliah Matematika'), findsOneWidget);
    expect(find.text('Rapat Proyek'), findsOneWidget);
    expect(find.text('Grup: Grup A'), findsOneWidget);
    expect(find.text('Grup: Grup B'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('schedule-type-icon-schedule-a')),
      findsOneWidget,
    );

    final scheduleAAccent = tester.widget<Container>(
      find.byKey(const ValueKey('schedule-accent-schedule-a')),
    );
    final scheduleBAccent = tester.widget<Container>(
      find.byKey(const ValueKey('schedule-accent-schedule-b')),
    );
    final scheduleAColor = (scheduleAAccent.decoration! as BoxDecoration).color;
    final scheduleBColor = (scheduleBAccent.decoration! as BoxDecoration).color;
    expect(scheduleAColor, isNot(scheduleBColor));

    expect(find.byType(Chip), findsNothing);

    expect(
      find.byKey(const ValueKey('calendar-marker-schedule-a')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('calendar-marker-schedule-b')),
      findsOneWidget,
    );
    expect(find.byTooltip('Jadwal pribadi'), findsOneWidget);
  });

  testWidgets('Calendar renders task deadlines with distinct task visuals', (
    WidgetTester tester,
  ) async {
    String? openedTaskId;
    final deadline = DateUtils.dateOnly(
      DateTime.now(),
    ).add(const Duration(hours: 15));
    final task = GroupTask(
      id: 'task-1',
      groupId: 'group-a',
      groupName: 'Grup A',
      title: 'Kumpulkan laporan',
      assignedAt: DateTime.now(),
      deadline: deadline,
      createdBy: 'u-1',
      version: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleCalendarView(
            groups: const [],
            schedules: const [],
            changes: const [],
            tasks: [task],
            showGroupFilter: false,
            onRefresh: () async {},
            onTapTask: (task) async {
              openedTaskId = task.id;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kumpulkan laporan'), findsOneWidget);
    expect(find.text('TUGAS'), findsNothing);
    expect(find.text('Deadline 15:00'), findsOneWidget);
    expect(find.byType(Chip), findsNothing);
    expect(
      find.byKey(const ValueKey('calendar-marker-task-task-1')),
      findsOneWidget,
    );
    final marker = tester.widget<Container>(
      find.byKey(const ValueKey('calendar-marker-task-task-1')),
    );
    expect((marker.decoration! as BoxDecoration).shape, BoxShape.rectangle);
    expect(
      find.byKey(const ValueKey('calendar-marker-diamond-task-1')),
      findsOneWidget,
    );
    await tester.tap(find.text('Kumpulkan laporan'));
    await tester.pumpAndSettle();
    expect(openedTaskId, 'task-1');
  });

  testWidgets('Group detail can open directly on its task tab', (
    WidgetTester tester,
  ) async {
    const group = StudyGroup(
      id: 'group-1',
      name: 'Grup A',
      createdBy: 'user-1',
      myRole: 'owner',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: GroupDetailPage(group: group, initialTabIndex: 1),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Belum ada tugas di grup ini.'), findsOneWidget);
    expect(find.text('Tambah Tugas'), findsOneWidget);
  });

  testWidgets('Task list filters by personal progress and shows status icons', (
    WidgetTester tester,
  ) async {
    GroupTask createTask(String id, String status) => GroupTask(
      id: id,
      groupId: 'group-1',
      groupName: 'Grup',
      title: 'Tugas $id',
      assignedAt: DateTime(2026, 12, 1),
      createdBy: 'user-1',
      version: 1,
      progressStatus: status,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskListView(
            tasks: [
              createTask('awal', 'not_started'),
              createTask('proses', 'in_progress'),
              createTask('selesai', 'completed'),
            ],
            onRefresh: () async {},
            onProgressChanged: (_, _) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tugas awal'), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
    expect(find.byIcon(Icons.pending_actions), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    await tester.tap(find.byTooltip('Filter progres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selesai').last);
    await tester.pumpAndSettle();

    expect(find.text('Tugas selesai'), findsOneWidget);
    expect(find.text('Tugas awal'), findsNothing);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.pending_actions), findsNothing);
  });

  testWidgets('Group owner can move or delete a group from the folder menu', (
    WidgetTester tester,
  ) async {
    const group = StudyGroup(
      id: 'g-1',
      name: 'Pemrograman Mobile',
      createdBy: 'u-1',
      myRole: 'owner',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FolderGroupsTab(
            folderId: 'f-1',
            folderName: 'Semester 6',
            groups: const [group],
            unreadGroupIds: const {'g-1'},
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );

    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();

    expect(find.text('Pindahkan ke Folder'), findsOneWidget);
    expect(find.text('Hapus Grup'), findsOneWidget);
  });

  testWidgets('Group member cannot delete a group from the folder menu', (
    WidgetTester tester,
  ) async {
    const group = StudyGroup(
      id: 'g-1',
      name: 'Pemrograman Mobile',
      createdBy: 'u-1',
      myRole: 'member',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FolderGroupsTab(
            folderId: 'f-1',
            folderName: 'Semester 6',
            groups: const [group],
            unreadGroupIds: const {},
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();

    expect(find.text('Pindahkan ke Folder'), findsOneWidget);
    expect(find.text('Hapus Grup'), findsNothing);
  });

  testWidgets('GroupFormDialog submits and disposes cleanly', (
    WidgetTester tester,
  ) async {
    GroupFormResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await GroupFormDialog.show(
                    context,
                    title: 'Buat Grup Baru',
                    confirmLabel: 'Buat',
                  );
                },
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'Basis Data');
    await tester.tap(find.text('Buat'));
    await tester.pumpAndSettle();

    expect(result?.name, 'Basis Data');
  });

  testWidgets('ScheduleFormDialog supports multiple weekly days', (
    WidgetTester tester,
  ) async {
    ScheduleFormResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await ScheduleFormDialog.show(context);
                },
                child: const Text('Buka Form Jadwal'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka Form Jadwal'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Hari'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rabu'));
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah'));
    await tester.pumpAndSettle();
    expect(find.text('Nama jadwal wajib diisi'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).first,
      '  Kuliah Mobile  ',
    );
    await tester.ensureVisible(find.text('Tambah'));
    await tester.tap(find.text('Tambah'));
    await tester.pumpAndSettle();

    expect(result?.title, 'Kuliah Mobile');
    expect(result?.isRecurring, isTrue);
    expect(result?.daysOfWeek, [1, 3]);
    expect(result?.startTime, '09:00');
    expect(result?.endTime, '10:00');
    expect(result?.description, isNull);
    expect(result?.location, isNull);
    expect(result?.endsOn, isNull);
  });

  testWidgets('ScheduleFormDialog supports a one-time date', (
    WidgetTester tester,
  ) async {
    ScheduleFormResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await ScheduleFormDialog.show(context);
                },
                child: const Text('Buka Form Jadwal'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka Form Jadwal'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(find.text('Tanggal jadwal'), findsOneWidget);
    expect(find.text('Hari jadwal'), findsNothing);

    await tester.enterText(
      find.byType(TextFormField).first,
      'Diskusi Kelompok',
    );
    await tester.ensureVisible(find.text('Tambah'));
    await tester.tap(find.text('Tambah'));
    await tester.pumpAndSettle();

    expect(result?.isRecurring, isFalse);
    expect(result?.daysOfWeek, [DateTime.now().weekday % 7]);
    expect(result?.endsOn, isNull);
  });

  testWidgets('ScheduleFormDialog preloads independent weekday times on edit', (
    WidgetTester tester,
  ) async {
    final schedule = GroupSchedule(
      id: 's-1',
      groupId: 'g-1',
      title: 'Kuliah Matematika',
      dayOfWeek: 1,
      daysOfWeek: [1, 3],
      dayTimes: [
        ScheduleDayTime(dayOfWeek: 1, startTime: '08:00', endTime: '10:00'),
        ScheduleDayTime(dayOfWeek: 3, startTime: '13:00', endTime: '15:00'),
      ],
      startTime: '08:00',
      endTime: '10:00',
      startsOn: DateTime(2026, 12, 7),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    ScheduleFormDialog.show(context, initialSchedule: schedule),
                child: const Text('Ubah Jadwal'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Ubah Jadwal'));
    await tester.pumpAndSettle();
    expect(find.text('Ubah Jadwal Grup'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .controller!
          .text,
      'Kuliah Matematika',
    );

    await tester.tap(find.text('Waktu per hari'));
    await tester.pumpAndSettle();
    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('13:00'), findsOneWidget);
    expect(find.text('15:00'), findsOneWidget);
  });

  testWidgets('ScheduleFormDialog supports different locations per weekday', (
    WidgetTester tester,
  ) async {
    ScheduleFormResult? result;
    final schedule = GroupSchedule(
      id: 's-loc',
      groupId: 'g-1',
      title: 'Praktikum',
      dayOfWeek: 1,
      daysOfWeek: [1, 3],
      dayTimes: const [
        ScheduleDayTime(
          dayOfWeek: 1,
          startTime: '08:00',
          endTime: '10:00',
          location: 'Gedung A',
        ),
        ScheduleDayTime(
          dayOfWeek: 3,
          startTime: '13:00',
          endTime: '15:00',
          location: 'Gedung B',
        ),
      ],
      startTime: '08:00',
      endTime: '10:00',
      startsOn: DateTime(2026, 12, 7),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await ScheduleFormDialog.show(
                    context,
                    initialSchedule: schedule,
                  );
                },
                child: const Text('Ubah Jadwal'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Ubah Jadwal'));
    await tester.pumpAndSettle();

    expect(find.text('Lokasi berbeda per hari'), findsOneWidget);
    expect(find.text('Lokasi Senin (opsional)'), findsOneWidget);
    expect(find.text('Lokasi Rabu (opsional)'), findsOneWidget);
    expect(find.text('Gedung A'), findsOneWidget);
    expect(find.text('Gedung B'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Lokasi Rabu (opsional)'),
      'Gedung C',
    );
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result?.location, isNull);
    expect(result?.dayTimes[0].location, 'Gedung A');
    expect(result?.dayTimes[1].location, 'Gedung C');
  });

  testWidgets(
    'ScheduleOccurrenceFormDialog uses 24-hour OutlinedButton time controls',
    (WidgetTester tester) async {
      final event = CalendarEvent(
        scheduleId: 's-1',
        groupId: 'g-1',
        groupName: 'Pemrograman Mobile',
        title: 'Kuliah',
        date: DateTime(2026, 12, 7),
        startTime: '08:00',
        endTime: '14:30',
        location: 'Gedung A',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () =>
                      ScheduleOccurrenceFormDialog.show(context, event: event),
                  child: const Text('Ubah Pertemuan'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ubah Pertemuan'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.schedule), findsNWidgets(2));
      expect(find.text('08:00'), findsOneWidget);
      expect(find.text('14:30'), findsOneWidget);
      expect(find.text('Mulai'), findsNothing);
      expect(find.text('Selesai'), findsNothing);
    },
  );

  testWidgets('ScheduleFormDialog preloads and changes privacy setting', (
    WidgetTester tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final schedule = GroupSchedule(
      id: 's-private',
      groupId: 'g-1',
      createdBy: 'u-1',
      title: 'Rencana pribadi',
      dayOfWeek: today.weekday % 7,
      isRecurring: false,
      isPrivate: true,
      startTime: '09:00',
      endTime: '10:00',
      startsOn: today,
    );
    ScheduleFormResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await ScheduleFormDialog.show(
                    context,
                    initialSchedule: schedule,
                  );
                },
                child: const Text('Ubah Jadwal Pribadi'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Ubah Jadwal Pribadi'));
    await tester.pumpAndSettle();
    final privacySwitch = find.widgetWithText(SwitchListTile, 'Jadwal pribadi');
    expect(tester.widget<SwitchListTile>(privacySwitch).value, isTrue);

    await tester.ensureVisible(privacySwitch);
    await tester.tap(privacySwitch);
    await tester.ensureVisible(find.text('Simpan'));
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(result?.isPrivate, isFalse);
  });

  test('GroupSchedule parses recurrence fields from the local cache', () {
    final schedule = GroupSchedule.fromMap({
      'id': 's-1',
      'group_id': 'g-1',
      'title': 'Kuliah Mobile',
      'day_of_week': 1,
      'days_of_week': '[1,3]',
      'day_times':
          '[{"day_of_week":1,"start_time":"09:00:00","end_time":"10:00:00"}]',
      'is_recurring': 0,
      'is_private': 1,
      'created_by': 'u-1',
      'start_time': '09:00:00',
      'end_time': '10:00:00',
      'starts_on': '2026-12-07',
    });

    expect(schedule.daysOfWeek, [1, 3]);
    expect(schedule.isRecurring, isFalse);
    expect(schedule.isPrivate, isTrue);
    expect(schedule.createdBy, 'u-1');
    expect(schedule.dayTimes.single.startTime, '09:00');
    expect(schedule.dayTimes.single.endTime, '10:00');
  });

  test('GroupSchedule and ScheduleResolver resolve per-day locations', () {
    final schedule = GroupSchedule.fromMap({
      'id': 's-per-day-loc',
      'group_id': 'g-1',
      'title': 'Basis Data',
      'day_of_week': 1,
      'days_of_week': [1, 3],
      'day_times': [
        {
          'day_of_week': 1,
          'start_time': '08:00:00',
          'end_time': '10:00:00',
          'location': 'Gedung A',
        },
        {
          'day_of_week': 3,
          'start_time': '13:00:00',
          'end_time': '15:00:00',
          'location': 'Gedung B',
        },
      ],
      'is_recurring': true,
      'start_time': '08:00:00',
      'end_time': '10:00:00',
      'starts_on': '2026-12-07',
    });

    final resolved = ScheduleResolver.resolveForRange(
      schedules: [schedule],
      changes: const [],
      rangeStart: DateTime(2026, 12, 7),
      rangeEnd: DateTime(2026, 12, 9),
    );

    expect(resolved[DateTime(2026, 12, 7)]?.single.location, 'Gedung A');
    expect(resolved[DateTime(2026, 12, 9)]?.single.location, 'Gedung B');
  });

  test('ScheduleResolver expands weekly schedules and applies exceptions', () {
    // 2026-12-07 adalah hari Senin (dayOfWeek = 1)
    final schedules = [
      GroupSchedule(
        id: 's-1',
        groupId: 'g-1',
        groupName: 'Pemrograman Mobile',
        title: 'Kuliah Mobile',
        location: 'Lab 1',
        dayOfWeek: 1,
        daysOfWeek: [1, 3],
        isPrivate: true,
        dayTimes: const [
          ScheduleDayTime(dayOfWeek: 1, startTime: '08:00', endTime: '10:00'),
          ScheduleDayTime(dayOfWeek: 3, startTime: '13:00', endTime: '15:00'),
        ],
        startTime: '08:00',
        endTime: '10:00',
        startsOn: DateTime(2026, 12, 1),
      ),
      GroupSchedule(
        id: 's-2',
        groupId: 'g-1',
        groupName: 'Pemrograman Mobile',
        title: 'Diskusi Kelompok',
        dayOfWeek: 2,
        daysOfWeek: [2],
        isRecurring: false,
        startTime: '13:00',
        endTime: '14:00',
        startsOn: DateTime(2026, 12, 8),
      ),
    ];

    final changes = [
      ScheduleChange(
        id: 'c-1',
        scheduleId: 's-1',
        originalDate: DateTime(2026, 12, 7),
        changeType: 'cancelled',
        note: 'Dosen berhalangan',
      ),
      ScheduleChange(
        id: 'c-2',
        scheduleId: 's-1',
        originalDate: DateTime(2026, 12, 14),
        changeType: 'rescheduled',
        newDate: DateTime(2026, 12, 15),
        newStartTime: '13:00',
        newEndTime: '15:00',
        newLocation: 'Ruang 202',
      ),
    ];

    final resolved = ScheduleResolver.resolveForRange(
      schedules: schedules,
      changes: changes,
      rangeStart: DateTime(2026, 12, 1),
      rangeEnd: DateTime(2026, 12, 31),
    );

    expect(resolved[DateTime(2026, 12, 7)]?.single.isCancelled, isTrue);
    expect(resolved[DateTime(2026, 12, 7)]?.single.isPrivate, isTrue);
    expect(resolved[DateTime(2026, 12, 14)], isNull);
    expect(resolved[DateTime(2026, 12, 8)]?.single.title, 'Diskusi Kelompok');
    expect(resolved[DateTime(2026, 12, 9)]?.single.title, 'Kuliah Mobile');
    expect(resolved[DateTime(2026, 12, 9)]?.single.startTime, '13:00');
    expect(resolved[DateTime(2026, 12, 15)]?.single.isRescheduled, isTrue);
    expect(resolved[DateTime(2026, 12, 15)]?.single.isPrivate, isTrue);
    expect(resolved[DateTime(2026, 12, 15)]?.single.startTime, '13:00');
    expect(resolved[DateTime(2026, 12, 15)]?.single.location, 'Ruang 202');
    expect(resolved[DateTime(2026, 12, 21)]?.single.isCancelled, isFalse);
    expect(resolved[DateTime(2026, 12, 21)]?.single.startTime, '08:00');
    expect(resolved[DateTime(2026, 12, 23)]?.single.title, 'Kuliah Mobile');
    expect(resolved[DateTime(2026, 12, 15)]?.length, 1);
  });

  test('ScheduleResolver keeps the old series before a future revision', () {
    final schedule = GroupSchedule(
      id: 'schedule',
      groupId: 'group',
      title: 'Jadwal lama',
      dayOfWeek: 1,
      daysOfWeek: [1, 4],
      dayTimes: const [
        ScheduleDayTime(dayOfWeek: 1, startTime: '08:00', endTime: '09:00'),
        ScheduleDayTime(dayOfWeek: 4, startTime: '10:00', endTime: '11:00'),
      ],
      startTime: '08:00',
      endTime: '09:00',
      startsOn: DateTime(2026, 12, 1),
    );
    final revision = ScheduleRevision(
      id: 'revision',
      scheduleId: 'schedule',
      effectiveFrom: DateTime(2026, 12, 14),
      title: 'Jadwal baru',
      daysOfWeek: [3],
      isRecurring: true,
      dayTimes: const [
        ScheduleDayTime(dayOfWeek: 3, startTime: '13:00', endTime: '15:00'),
      ],
      startTime: '13:00',
      endTime: '15:00',
    );

    final resolved = ScheduleResolver.resolveForRange(
      schedules: [schedule],
      changes: const [],
      revisions: [revision],
      rangeStart: DateTime(2026, 12, 1),
      rangeEnd: DateTime(2026, 12, 31),
    );

    expect(resolved[DateTime(2026, 12, 7)]?.single.title, 'Jadwal lama');
    expect(resolved[DateTime(2026, 12, 10)]?.single.title, 'Jadwal lama');
    expect(resolved[DateTime(2026, 12, 14)], isNull);
    expect(resolved[DateTime(2026, 12, 16)]?.single.title, 'Jadwal baru');
    expect(resolved[DateTime(2026, 12, 16)]?.single.startTime, '13:00');
    expect(resolved[DateTime(2026, 12, 16)]?.single.scheduleId, 'schedule');
    expect(resolved[DateTime(2026, 12, 17)], isNull);
  });

  test('ScheduleRevision parses persisted recurrence overrides', () {
    final revision = ScheduleRevision.fromMap({
      'id': 'revision',
      'schedule_id': 'schedule',
      'effective_from': '2026-12-14',
      'title': 'Jadwal baru',
      'days_of_week': [3],
      'day_times': [
        {'day_of_week': 3, 'start_time': '13:00:00', 'end_time': '15:00:00'},
      ],
      'is_recurring': true,
      'start_time': '13:00:00',
      'end_time': '15:00:00',
      'ends_on': null,
      'is_private': false,
    });

    expect(revision.effectiveFrom, DateTime(2026, 12, 14));
    expect(revision.daysOfWeek, [3]);
    expect(revision.timeForDay(3).startTime, '13:00');
    expect(revision.endsOn, isNull);
  });

  test('ScheduleResolver changes only the selected occurrence', () {
    final schedule = GroupSchedule(
      id: 'schedule',
      groupId: 'group',
      title: 'Jadwal rutin',
      dayOfWeek: 1,
      daysOfWeek: [1],
      startTime: '08:00',
      endTime: '10:00',
      startsOn: DateTime(2026, 12, 1),
    );
    final change = ScheduleChange(
      id: 'change',
      scheduleId: 'schedule',
      originalDate: DateTime(2026, 12, 7),
      changeType: 'rescheduled',
      newDate: DateTime(2026, 12, 9),
      newStartTime: '13:00',
      newEndTime: '15:00',
      newTitle: 'Pertemuan pengganti',
      newDescription: 'Ubah hanya kali ini',
    );

    final resolved = ScheduleResolver.resolveForRange(
      schedules: [schedule],
      changes: [change],
      rangeStart: DateTime(2026, 12, 1),
      rangeEnd: DateTime(2026, 12, 31),
    );

    expect(resolved[DateTime(2026, 12, 7)], isNull);
    expect(
      resolved[DateTime(2026, 12, 9)]?.single.title,
      'Pertemuan pengganti',
    );
    expect(
      resolved[DateTime(2026, 12, 9)]?.single.description,
      'Ubah hanya kali ini',
    );
    expect(
      resolved[DateTime(2026, 12, 9)]?.single.originalDate,
      DateTime(2026, 12, 7),
    );
    expect(resolved[DateTime(2026, 12, 14)]?.single.title, 'Jadwal rutin');
  });

  test('latest occurrence edit takes precedence over a series revision', () {
    final schedule = GroupSchedule(
      id: 'schedule',
      groupId: 'group',
      title: 'Jadwal lama',
      dayOfWeek: 1,
      daysOfWeek: [1],
      startTime: '08:00',
      endTime: '10:00',
      startsOn: DateTime(2026, 12, 1),
    );
    final revision = ScheduleRevision(
      id: 'revision',
      scheduleId: 'schedule',
      effectiveFrom: DateTime(2026, 12, 7),
      title: 'Jadwal baru',
      daysOfWeek: [1],
      isRecurring: true,
      startTime: '10:00',
      endTime: '12:00',
      updatedAt: DateTime(2026, 12, 2),
    );

    final earlierChange = ScheduleChange(
      id: 'older-change',
      scheduleId: 'schedule',
      originalDate: DateTime(2026, 12, 7),
      changeType: 'rescheduled',
      newDate: DateTime(2026, 12, 7),
      newTitle: 'Perubahan lama',
      updatedAt: DateTime(2026, 12, 1),
    );
    final latestChange = ScheduleChange(
      id: 'latest-change',
      scheduleId: 'schedule',
      originalDate: DateTime(2026, 12, 7),
      changeType: 'rescheduled',
      newDate: DateTime(2026, 12, 7),
      newTitle: 'Pertemuan ini saja',
      updatedAt: DateTime(2026, 12, 3),
    );

    final oldResult = ScheduleResolver.resolveForRange(
      schedules: [schedule],
      changes: [earlierChange],
      revisions: [revision],
      rangeStart: DateTime(2026, 12, 7),
      rangeEnd: DateTime(2026, 12, 14),
    );
    final latestResult = ScheduleResolver.resolveForRange(
      schedules: [schedule],
      changes: [latestChange],
      revisions: [revision],
      rangeStart: DateTime(2026, 12, 7),
      rangeEnd: DateTime(2026, 12, 14),
    );

    expect(oldResult[DateTime(2026, 12, 7)]?.single.title, 'Jadwal baru');
    expect(
      latestResult[DateTime(2026, 12, 7)]?.single.title,
      'Pertemuan ini saja',
    );
    expect(latestResult[DateTime(2026, 12, 14)]?.single.title, 'Jadwal baru');
  });

  testWidgets('FolderNameDialog submits and disposes cleanly', (
    WidgetTester tester,
  ) async {
    String? submitted;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  submitted = await FolderNameDialog.show(
                    context,
                    title: 'Buat Folder Semester',
                    confirmLabel: 'Buat',
                  );
                },
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '  Semester 6  ');
    await tester.tap(find.text('Buat'));
    await tester.pumpAndSettle();

    expect(submitted, 'Semester 6');
  });
}
