import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/avatar_service.dart';
import '../theme.dart';

/// The member's picture: the copy on this phone first (works offline), then the one on
/// the server, then their initial. [onTap] usually opens [changeProfilePhoto].
class MemberAvatar extends StatefulWidget {
  final UserModel user;
  final double radius;
  final VoidCallback? onTap;
  final bool showCameraBadge;
  const MemberAvatar({super.key, required this.user, this.radius = 20, this.onTap, this.showCameraBadge = false});

  @override
  State<MemberAvatar> createState() => _MemberAvatarState();
}

class _MemberAvatarState extends State<MemberAvatar> {
  File? _local;

  @override
  void initState() {
    super.initState();
    AvatarService.changed.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(MemberAvatar old) {
    super.didUpdateWidget(old);
    if (old.user.id != widget.user.id) _load();
  }

  @override
  void dispose() {
    AvatarService.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final f = await AvatarService.localPhoto(widget.user.id);
    if (mounted) setState(() => _local = f);
  }

  @override
  Widget build(BuildContext context) {
    final net = widget.user.profileImage.startsWith('http') ? NetworkImage(widget.user.profileImage) : null;
    final ImageProvider? image = _local != null ? FileImage(_local!) : net;
    final name = widget.user.name.trim();
    final avatar = CircleAvatar(
      radius: widget.radius,
      backgroundColor: AppColors.brandStrong,
      foregroundImage: image,
      onForegroundImageError: image == null ? null : (_, _) {},
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
          style: TextStyle(color: AppColors.onBrand, fontWeight: FontWeight.bold, fontSize: widget.radius * 0.8)),
    );
    final badge = widget.showCameraBadge
        ? Stack(clipBehavior: Clip.none, children: [
            avatar,
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                padding: EdgeInsets.all(widget.radius * 0.14),
                decoration: BoxDecoration(color: AppColors.brand, shape: BoxShape.circle, border: Border.all(color: AppColors.background, width: 2)),
                child: Icon(Icons.photo_camera, size: widget.radius * 0.42, color: Colors.white),
              ),
            ),
          ])
        : avatar;
    if (widget.onTap == null) return badge;
    return Semantics(
      button: true,
      label: 'Profile picture',
      child: GestureDetector(onTap: widget.onTap, child: badge),
    );
  }
}

/// Asks Camera or Photo Library, then saves the picture on the phone and uploads it.
/// Returns the updated user when the server has it (null if cancelled or offline: an
/// offline picture stays on the phone and is uploaded later).
Future<UserModel?> changeProfilePhoto(BuildContext context, UserModel user) async {
  final bytes = await pickProfilePhoto(context);
  if (bytes == null || !context.mounted) return null;
  final updated = await AvatarService.save(user.id, bytes);
  if (!context.mounted) return updated;
  showMessage(
    context,
    updated != null
        ? 'Profile picture updated. 📸'
        : ApiService.lastFailureWasNetwork
            ? 'Picture saved on your phone. It will be sent to the gym when you are back online.'
            : 'Picture saved on your phone, but the gym server did not accept it yet: ${ApiService.lastError} '
                'The app will try again automatically.',
    error: updated == null,
  );
  return updated;
}

/// Camera or library sheet. Returns the picture bytes, or null if cancelled.
Future<Uint8List?> pickProfilePhoto(BuildContext context) async {
  final camera = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.surface,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text('Profile Picture', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
        ),
        ListTile(
          leading: const Icon(Icons.photo_camera, color: AppColors.brand),
          title: const Text('Take A Photo'),
          onTap: () => Navigator.pop(ctx, true),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library, color: AppColors.brand),
          title: const Text('Choose From Photos'),
          onTap: () => Navigator.pop(ctx, false),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (camera == null) return null;
  try {
    return await AvatarService.pick(camera: camera);
  } on PlatformException catch (e) {
    if (context.mounted) {
      final denied = e.code.contains('denied') || e.code.contains('access');
      showMessage(
        context,
        denied
            ? 'Access was not allowed. Turn on ${camera ? 'Camera' : 'Photos'} for CrossFit 1000 Hills in your phone Settings.'
            : 'Could not open the ${camera ? 'camera' : 'photo library'}.',
        error: true,
      );
    }
    return null;
  }
}
