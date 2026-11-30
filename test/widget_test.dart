import 'package:flutter_test/flutter_test.dart';

import 'package:project_cc/main.dart';

void main() {
  testWidgets('Database setup screen renders Supabase and SQLite cards', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('Setup Database'), findsOneWidget);
    expect(find.text('Supabase (PostgreSQL)'), findsOneWidget);
    expect(find.text('SQLite (Cache Lokal)'), findsOneWidget);
  });
}
