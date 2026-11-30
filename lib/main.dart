import 'package:flutter/material.dart';

import 'core/config/env_config.dart';
import 'core/database/local_database.dart';
import 'core/database/supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: DatabaseSetupPage(
        supabaseReady: supabaseReady,
        envError: envError,
      ),
    );
  }
}

/// Halaman sementara untuk memverifikasi koneksi Supabase dan SQLite lokal.
class DatabaseSetupPage extends StatefulWidget {
  const DatabaseSetupPage({
    super.key,
    required this.supabaseReady,
    this.envError,
  });

  final bool supabaseReady;
  final String? envError;

  @override
  State<DatabaseSetupPage> createState() => _DatabaseSetupPageState();
}

class _DatabaseSetupPageState extends State<DatabaseSetupPage> {
  bool _testingSupabase = false;
  String? _supabaseTestMessage;
  bool? _supabaseConnected;

  bool _testingSqlite = false;
  String? _sqliteStatusMessage;
  bool? _sqliteReady;

  Future<void> _runSupabaseTest() async {
    setState(() {
      _testingSupabase = true;
      _supabaseTestMessage = null;
    });

    final result = await SupabaseService.testConnection();
    if (!mounted) return;
    setState(() {
      _testingSupabase = false;
      _supabaseConnected = result.isConnected;
      _supabaseTestMessage = result.message;
    });
  }

  Future<void> _runSqliteTest() async {
    setState(() {
      _testingSqlite = true;
      _sqliteStatusMessage = null;
    });

    try {
      final db = LocalDatabase.instance;
      const testKey = 'setup_health_check';
      final testPayload = '{"status":"ok","checked_at":"${DateTime.now().toIso8601String()}"}';

      await db.putJsonCache(testKey, testPayload);
      await db.setLastSyncedAt(testKey);

      final saved = await db.getJsonCache(testKey);
      final tables = await db.listTables();
      final dbPath = await db.getDatabasePath();

      if (!mounted) return;
      setState(() {
        _testingSqlite = false;
        _sqliteReady = saved == testPayload;
        _sqliteStatusMessage =
            'SQLite aktif!\nPath: $dbPath\nTabel lokal: ${tables.join(', ')}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testingSqlite = false;
        _sqliteReady = false;
        _sqliteStatusMessage = 'Gagal mengakses SQLite: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Setup Database'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Kalender Akademis Kolaboratif',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Status inisialisasi Supabase (utama) & SQLite (cache lokal).',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        widget.supabaseReady
                            ? Icons.cloud_done
                            : Icons.cloud_off,
                        color: widget.supabaseReady
                            ? Colors.green
                            : Colors.orange,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Supabase (PostgreSQL)',
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.envError != null
                        ? 'Error memuat .env: ${widget.envError}'
                        : widget.supabaseReady
                            ? 'Inisialisasi berhasil dari file .env.'
                            : 'Belum dikonfigurasi. Isi SUPABASE_URL dan SUPABASE_ANON_KEY di file .env lalu restart aplikasi.',
                  ),
                  if (_supabaseTestMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _supabaseTestMessage!,
                      style: TextStyle(
                        color: _supabaseConnected == true
                            ? Colors.green.shade800
                            : Colors.red.shade800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _testingSupabase ? null : _runSupabaseTest,
                    icon: const Icon(Icons.network_check),
                    label: Text(
                      _testingSupabase ? 'Menguji...' : 'Tes Koneksi Supabase',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _sqliteReady == true
                            ? Icons.storage
                            : Icons.sd_storage_outlined,
                        color: _sqliteReady == true
                            ? Colors.green
                            : theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'SQLite (Cache Lokal)',
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _sqliteStatusMessage ??
                        'Tekan tombol di bawah untuk menguji pembuatan file database, tulis, dan baca cache lokal.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: _testingSqlite ? null : _runSqliteTest,
                    icon: const Icon(Icons.play_arrow),
                    label: Text(
                      _testingSqlite ? 'Menguji...' : 'Tes SQLite Lokal',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
