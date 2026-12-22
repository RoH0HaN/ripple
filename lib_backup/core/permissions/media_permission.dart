import 'package:permission_handler/permission_handler.dart';

import '../../features/library/data/media_store_source.dart';

/// Android 13+ uses "Music and audio" permission; older versions use "Storage".
class MediaPermission {
  MediaPermission._();

  static Future<Permission> _permission() async =>
      await MediaStoreSource.sdkInt() >= 33
      ? Permission.audio
      : Permission.storage;

  static Future<bool> isGranted() async => (await _permission()).isGranted;

  static Future<PermissionStatus> request() async =>
      (await _permission()).request();
}
