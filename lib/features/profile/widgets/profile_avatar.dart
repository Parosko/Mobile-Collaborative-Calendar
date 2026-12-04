import 'package:flutter/material.dart';

import '../../auth/services/auth_service.dart';

class ProfileAvatar extends StatefulWidget {
  const ProfileAvatar({
    super.key,
    required this.avatarPath,
    required this.displayName,
    required this.radius,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String? avatarPath;
  final String displayName;
  final double radius;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar> {
  late Future<String?> _signedUrl;

  @override
  void initState() {
    super.initState();
    _loadSignedUrl();
  }

  @override
  void didUpdateWidget(covariant ProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarPath != widget.avatarPath) {
      _loadSignedUrl();
    }
  }

  void _loadSignedUrl() {
    _signedUrl = AuthService.instance.createAvatarSignedUrl(widget.avatarPath);
  }

  Widget _fallback() {
    final name = widget.displayName.trim();
    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: widget.backgroundColor,
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '?',
        style: TextStyle(
          color: widget.foregroundColor,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _signedUrl,
      builder: (context, snapshot) {
        final url = snapshot.data;
        if (url == null || url.isEmpty || snapshot.hasError) {
          return _fallback();
        }

        final diameter = widget.radius * 2;
        return ClipOval(
          child: Image.network(
            url,
            width: diameter,
            height: diameter,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => _fallback(),
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return _fallback();
            },
          ),
        );
      },
    );
  }
}
