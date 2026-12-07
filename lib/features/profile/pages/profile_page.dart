import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import '../../attendance/services/attendance_reminder_service.dart';
import '../../auth/models/user_profile.dart';
import '../../auth/services/auth_service.dart';
import '../../notifications/services/event_reminder_service.dart';
import '../widgets/profile_avatar.dart';

// Halaman profil pengguna (hasil recycle dari landing page awal)
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  UserProfile? _profile;
  bool _loadingProfile = true;
  bool _signingOut = false;
  bool _updatingAvatar = false;
  bool _updatingDisplayName = false;
  bool _loadingReminderPreferences = true;
  bool _updatingReminderPreferences = false;
  ReminderPreferences _reminderPreferences = const ReminderPreferences();
  String? _statusMessage;
  String? _reminderPreferencesError;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  // Cache-first: tampilkan cache dulu, lalu refresh dari Supabase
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
      // Abaikan error cache awal
    }

    try {
      final remote = await AuthService.instance.fetchRemoteProfile();
      if (!mounted) return;
      setState(() {
        _profile = remote ?? _profile;
        _loadingProfile = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingProfile = false;
        _statusMessage =
            'Belum dapat menyegarkan profil dari server (menampilkan data lokal).';
      });
    }

    await _loadReminderPreferences();
  }

  Future<void> _loadReminderPreferences() async {
    setState(() {
      _loadingReminderPreferences = true;
      _reminderPreferencesError = null;
    });
    try {
      final preferences = await EventReminderService.instance
          .fetchPreferences();
      if (!mounted) return;
      setState(() {
        _reminderPreferences = preferences;
        _loadingReminderPreferences = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingReminderPreferences = false;
        _reminderPreferencesError = 'Gagal memuat preferensi pengingat: $error';
      });
    }
  }

  Future<void> _updateReminderPreference({
    required bool scheduleRemindersEnabled,
    required bool taskRemindersEnabled,
    required bool enabling,
  }) async {
    if (_updatingReminderPreferences) return;
    setState(() => _updatingReminderPreferences = true);
    try {
      if (enabling &&
          !await AttendanceReminderService.instance.requestPermission()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Izin notifikasi belum diberikan. Aktifkan izin notifikasi '
                'aplikasi di pengaturan perangkat.',
              ),
            ),
          );
        }
        return;
      }

      final saved = await EventReminderService.instance.savePreferences(
        ReminderPreferences(
          scheduleRemindersEnabled: scheduleRemindersEnabled,
          taskRemindersEnabled: taskRemindersEnabled,
        ),
      );
      if (!mounted) return;
      setState(() {
        _reminderPreferences = saved;
        _reminderPreferencesError = null;
      });
      try {
        await EventReminderService.instance.syncForCurrentUser();
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Preferensi tersimpan, tetapi pengingat gagal diperbarui: '
                '$error',
              ),
            ),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan preferensi pengingat: $error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingReminderPreferences = false);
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
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _signingOut = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal keluar: $e')));
    }
  }

  Future<void> _changeProfilePicture() async {
    if (_updatingAvatar) return;
    setState(() => _updatingAvatar = true);

    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 90,
      );
      if (picked == null || !mounted) return;

      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        compressFormat: ImageCompressFormat.jpg,
        compressQuality: 85,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Atur Foto Profil',
            lockAspectRatio: true,
          ),
          IOSUiSettings(
            title: 'Atur Foto Profil',
            aspectRatioLockEnabled: true,
          ),
          WebUiSettings(context: context),
        ],
      );
      if (cropped == null || !mounted) return;

      final result = await AuthService.instance.uploadAvatar(
        await cropped.readAsBytes(),
      );
      if (!mounted) return;
      setState(() => _profile = result.profile);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.cleanupWarning == null
                ? 'Foto profil berhasil diperbarui.'
                : 'Foto profil diperbarui. ${result.cleanupWarning}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui foto profil: $error')),
      );
    } finally {
      if (mounted) setState(() => _updatingAvatar = false);
    }
  }

  Future<void> _editDisplayName(String currentName) async {
    if (_updatingDisplayName) return;
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _EditUsernameDialog(initialName: currentName),
    );
    if (newName == null || !mounted || newName.trim() == currentName.trim()) {
      return;
    }

    setState(() => _updatingDisplayName = true);
    try {
      final updated = await AuthService.instance.updateDisplayName(newName);
      if (!mounted) return;
      setState(() => _profile = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Username berhasil diperbarui.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui username: $error')),
      );
    } finally {
      if (mounted) setState(() => _updatingDisplayName = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = AuthService.instance.currentUser;
    final metadataName =
        (user?.userMetadata?['display_name'] as String?)?.trim() ?? '';
    final displayName =
        _profile?.effectiveName ??
        (metadataName.isNotEmpty
            ? metadataName
            : (user?.email?.split('@').first ?? 'Pengguna'));
    final email = user?.email ?? '-';

    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: RefreshIndicator(
        onRefresh: _loadProfile,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        ProfileAvatar(
                          avatarPath: _profile?.avatarUrl,
                          displayName: displayName,
                          radius: 28,
                          backgroundColor: theme.colorScheme.primaryContainer,
                          foregroundColor: theme.colorScheme.onPrimaryContainer,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayName,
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
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _updatingAvatar
                            ? null
                            : _changeProfilePicture,
                        icon: _updatingAvatar
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.photo_camera_outlined),
                        label: Text(
                          _updatingAvatar ? 'Menyimpan foto...' : 'Ubah foto',
                        ),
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
              'Informasi Akun',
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
                    title: const Text('Username'),
                    subtitle: Text(displayName),
                    trailing: _updatingDisplayName
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.edit_outlined),
                    onTap: _updatingDisplayName
                        ? null
                        : () => _editDisplayName(displayName),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.email_outlined),
                    title: const Text('Email'),
                    subtitle: Text(email),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Pengingat',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Notifikasi dikirim 24 jam dan 2 jam sebelumnya.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  if (_loadingReminderPreferences)
                    const LinearProgressIndicator(),
                  if (_reminderPreferencesError != null)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _reminderPreferencesError!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  SwitchListTile(
                    secondary: const Icon(Icons.event_outlined),
                    title: const Text('Pengingat jadwal'),
                    subtitle: const Text('Sebelum jadwal dimulai'),
                    value: _reminderPreferences.scheduleRemindersEnabled,
                    onChanged:
                        _loadingReminderPreferences ||
                            _updatingReminderPreferences
                        ? null
                        : (enabled) => _updateReminderPreference(
                            scheduleRemindersEnabled: enabled,
                            taskRemindersEnabled:
                                _reminderPreferences.taskRemindersEnabled,
                            enabling: enabled,
                          ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.assignment_outlined),
                    title: const Text('Pengingat deadline tugas'),
                    subtitle: const Text('Sebelum deadline tugas'),
                    value: _reminderPreferences.taskRemindersEnabled,
                    onChanged:
                        _loadingReminderPreferences ||
                            _updatingReminderPreferences
                        ? null
                        : (enabled) => _updateReminderPreference(
                            scheduleRemindersEnabled:
                                _reminderPreferences.scheduleRemindersEnabled,
                            taskRemindersEnabled: enabled,
                            enabling: enabled,
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: _signingOut ? null : _confirmAndSignOut,
              icon: _signingOut
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.logout),
              label: const Text('Keluar Akun'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditUsernameDialog extends StatefulWidget {
  const _EditUsernameDialog({required this.initialName});

  final String initialName;

  @override
  State<_EditUsernameDialog> createState() => _EditUsernameDialogState();
}

class _EditUsernameDialogState extends State<_EditUsernameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ubah Username'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _submit(),
          decoration: const InputDecoration(
            labelText: 'Username',
            border: OutlineInputBorder(),
          ),
          validator: (value) {
            final text = value?.trim() ?? '';
            if (text.isEmpty) return 'Username wajib diisi';
            if (text.length < 3) return 'Username minimal 3 karakter';
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Simpan')),
      ],
    );
  }
}
