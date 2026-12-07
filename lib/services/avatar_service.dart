import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show FileImage;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_model.dart';
import 'api_service.dart';

/// The member's profile picture, kept in two places:
/// * on the phone (app documents folder), so it shows instantly and offline;
/// * on the server (same uploads/ folder and users.avatar column as the website's
///   Settings page), so coaches and the website see it too.
/// A photo taken offline is uploaded the next time [uploadPending] runs.
class AvatarService {
  AvatarService._();

  /// Bumped whenever a picture changes, so avatar widgets redraw.
  static final ValueNotifier<int> changed = ValueNotifier(0);

  static const _pendingKey = 'avatar_upload_pending';

  @visibleForTesting
  static ImagePicker picker = ImagePicker();

  static Future<File?> _file(int userId) async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/avatar_$userId.jpg');
    } catch (_) {
      return null;
    }
  }

  /// The photo saved on this phone, if any.
  static Future<File?> localPhoto(int userId) async {
    final f = await _file(userId);
    return f != null && await f.exists() ? f : null;
  }

  static Future<bool> hasPhoto(UserModel user) async => user.profileImage.startsWith('http') || await localPhoto(user.id) != null;

  /// Opens the camera or the photo library. Returns the picture (resized to at most
  /// 800 px, well under the server's 2 MB limit) or null if cancelled / not allowed.
  static Future<Uint8List?> pick({required bool camera}) async {
    final x = await picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );
    return x == null ? null : await x.readAsBytes();
  }

  /// Saves [bytes] on the phone, then sends them to the server.
  /// Returns the updated user, or null if the upload must wait (the photo is still
  /// kept on the phone and retried later; [ApiService.lastError] says why).
  static Future<UserModel?> save(int userId, Uint8List bytes) async {
    final f = await _file(userId);
    if (f != null) {
      await f.writeAsBytes(bytes, flush: true);
      // Evict the old picture from Flutter's image cache.
      await FileImage(f).evict();
    }
    changed.value++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_pendingKey, userId);
    final user = await ApiService.uploadAvatar(bytes);
    if (user != null) await prefs.remove(_pendingKey);
    return user;
  }

  /// Uploads a photo that couldn't be sent earlier (no connection). Returns the
  /// updated user when it was sent.
  static Future<UserModel?> uploadPending(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getInt(_pendingKey) != userId) return null;
    final f = await localPhoto(userId);
    if (f == null) {
      await prefs.remove(_pendingKey);
      return null;
    }
    final user = await ApiService.uploadAvatar(await f.readAsBytes());
    if (user != null) await prefs.remove(_pendingKey);
    return user;
  }

  /// Once a day at most: should the member be reminded to add a photo?
  static Future<bool> shouldRemind(UserModel user) async {
    if (!user.isMember || await hasPhoto(user)) return false;
    final prefs = await SharedPreferences.getInstance();
    final key = 'avatar_reminded_${user.id}';
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (prefs.getString(key) == today) return false;
    await prefs.setString(key, today);
    return true;
  }
}
