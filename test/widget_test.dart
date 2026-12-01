import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_cc/features/auth/pages/login_page.dart';
import 'package:project_cc/features/auth/pages/register_page.dart';
import 'package:project_cc/main.dart';

void main() {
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
}
