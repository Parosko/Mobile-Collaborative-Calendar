import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/database_setup_page.dart';
import '../../home/pages/landing_page.dart';
import '../pages/login_page.dart';
import '../services/auth_service.dart';

/// Gerbang autentikasi utama:
/// - Jika Supabase belum terinisialisasi -> tampilkan [DatabaseSetupPage]
/// - Jika sudah login (session aktif) -> tampilkan [LandingPage]
/// - Jika belum login -> tampilkan [LoginPage]
class AuthGate extends StatelessWidget {
  const AuthGate({
    super.key,
    required this.supabaseReady,
    this.envError,
  });

  final bool supabaseReady;
  final String? envError;

  @override
  Widget build(BuildContext context) {
    if (!supabaseReady) {
      return DatabaseSetupPage(
        supabaseReady: false,
        envError: envError,
      );
    }

    return StreamBuilder<AuthState>(
      stream: AuthService.instance.authStateChanges,
      builder: (context, snapshot) {
        final session =
            snapshot.data?.session ?? AuthService.instance.currentSession;

        if (session != null) {
          return const LandingPage();
        }
        return const LoginPage();
      },
    );
  }
}
