import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/config/env_config.dart';
import 'core/database/supabase_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/widgets/auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID');

  String? envError;
  bool supabaseReady = false;

  try {
    await EnvConfig.load();
    supabaseReady = await SupabaseService.initialize();
  } catch (e) {
    envError = e.toString();
  }

  runApp(
    MyApp(
      supabaseReady: supabaseReady,
      envError: envError,
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({
    super.key,
    this.supabaseReady = false,
    this.envError,
  });

  final bool supabaseReady;
  final String? envError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kalender Akademis Kolaboratif',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: AuthGate(
        supabaseReady: supabaseReady,
        envError: envError,
      ),
    );
  }
}
