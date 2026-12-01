import 'package:flutter/material.dart';

import '../../../core/database/database_setup_page.dart';
import '../../../core/database/supabase_service.dart';
import '../../auth/models/user_profile.dart';
import '../../auth/services/auth_service.dart';

/// Landing page sederhana setelah pengguna berhasil login.
class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  UserProfile? _profile;
  bool _loadingProfile = true;
  bool _signingOut = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  /// Alur online-first dengan cache lokal sederhana (sesuai rancangan sistem):
  /// 1. Tampilkan cache SQLite jika ada.
  /// 2. Ambil profil terbaru dari Supabase `public.profiles`.
  /// 3. Perbarui tampilan dan cache lokal.
  Future<void> _loadProfile() async {
    setState(() {
      _loadingProfile = true;
      _statusMessage = null;
    });

    try {
      final cached = await AuthService.instance.getCachedProfile();
      if (mounted && cached != null) {
        setState(() => _profile = cached);
      }
    } catch (_) {
      // Abaikan error cache awal.
    }

    try {
      final remote = await AuthService.instance.fetchRemoteProfile();
      if (!mounted) return;
      setState(() {
        _profile = remote ?? _profile;
        _loadingProfile = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingProfile = false;
        _statusMessage =
            'Belum dapat menyegarkan profil dari server (menampilkan data lokal).';
      });
    }
  }

  Future<void> _confirmAndSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar Akun'),
        content: const Text('Apakah kamu yakin ingin keluar dari akun ini?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _signingOut = true);
    try {
      await AuthService.instance.signOut();
    } catch (e) {
      if (!mounted) return;
      setState(() => _signingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal keluar: $e')),
      );
    }
  }

  void _openDatabaseDiagnostics() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DatabaseSetupPage(
          supabaseReady: SupabaseService.isInitialized,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = AuthService.instance.currentUser;
    final metadataName =
        (user?.userMetadata?['display_name'] as String?)?.trim() ?? '';
    final displayName = _profile?.effectiveName ??
        (metadataName.isNotEmpty
            ? metadataName
            : (user?.email?.split('@').first ?? 'Pengguna'));
    final email = user?.email ?? '-';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Beranda'),
        actions: [
          IconButton(
            tooltip: 'Cek Koneksi Database',
            onPressed: _openDatabaseDiagnostics,
            icon: const Icon(Icons.storage_outlined),
          ),
          IconButton(
            tooltip: 'Keluar',
            onPressed: _signingOut ? null : _confirmAndSignOut,
            icon: _signingOut
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.logout),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadProfile,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text(
                        displayName.isNotEmpty
                            ? displayName[0].toUpperCase()
                            : '?',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Halo, $displayName!',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            email,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_loadingProfile) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              'Status Autentikasi',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('Username (display_name)'),
                    subtitle: Text(displayName),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.email_outlined),
                    title: const Text('Email'),
                    subtitle: Text(email),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.fingerprint),
                    title: const Text('User ID'),
                    subtitle: Text(user?.id ?? '-'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Card(
              color: theme.colorScheme.surfaceContainerHighest,
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.info_outline),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Ini adalah landing page sementara. Fitur Folder Semester, Grup, Kalender, Tugas, dan Absensi akan ditambahkan di tahap berikutnya.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
