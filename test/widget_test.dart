import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:project_cc/core/theme/app_colors.dart';
import 'package:project_cc/core/theme/app_theme.dart';
import 'package:project_cc/features/auth/pages/login_page.dart';
import 'package:project_cc/features/auth/pages/register_page.dart';
import 'package:project_cc/features/folders/models/semester_folder.dart';
import 'package:project_cc/features/folders/pages/folder_detail_page.dart';
import 'package:project_cc/features/folders/widgets/folder_name_dialog.dart';
import 'package:project_cc/main.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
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

  testWidgets('Database setup screen renders when Supabase is not ready', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('Setup Database'), findsOneWidget);
    expect(find.text('Supabase (PostgreSQL)'), findsOneWidget);
    expect(find.text('SQLite (Cache Lokal)'), findsOneWidget);
  });

  testWidgets('Login page renders form and navigates to Register page', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: LoginPage()),
    );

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

  testWidgets('FolderDetailPage displays folder name and empty group state', (
    WidgetTester tester,
  ) async {
    const folder = SemesterFolder(
      id: 'f-1',
      userId: 'u-1',
      name: 'Semester 6',
    );

    await tester.pumpWidget(
      const MaterialApp(home: FolderDetailPage(folder: folder)),
    );

    expect(find.text('Semester 6'), findsOneWidget);
    expect(find.text('Belum Ada Grup di Folder Ini'), findsOneWidget);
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
