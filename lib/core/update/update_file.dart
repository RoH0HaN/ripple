import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'updater.dart';

/// The APK of an update on this phone (MainActivity.kt, "ripple/update").
/// ota_update downloads it, but always starts from nothing and never cleans
/// up. This looks whether it's here already, opens the installer for it,
/// and deletes the ones of other versions.
///
/// If anything here fails, the answer is "no", and Ripple simply downloads
/// the update again.
class UpdateFile {
  UpdateFile._();

  static const _channel = MethodChannel('ripple/update');

  static String nameOf(AppUpdate update) => 'ripple-${update.version}.apk';

  /// Is it here, complete? With [check], every byte is compared with
  /// GitHub's checksum too (takes a moment).
  static Future<bool> ready(AppUpdate update, {bool check = true}) async =>
      await _ask<bool>('ready', {
        'name': nameOf(update),
        'size': update.sizeBytes,
        'sha256': check ? update.sha256 : null,
      }) ??
      false;

  /// Opens Android's installer.
  static Future<bool> open(AppUpdate update) async =>
      await _ask<bool>('open', {'name': nameOf(update)}) ?? false;

  /// Deletes every downloaded update, except the one for [keep].
  static Future<void> tidy({AppUpdate? keep}) async {
    final freed = await _ask<int>('tidy', {
      'name': keep == null ? null : nameOf(keep),
    });
    if (freed != null && freed > 0) {
      debugPrint(
        'Update: old downloads deleted (${freed ~/ (1024 * 1024)} MB)',
      );
    }
  }

  static Future<T?> _ask<T>(String method, Map<String, Object?> about) async {
    try {
      return await _channel.invokeMethod<T>(method, about);
    } catch (e) {
      debugPrint('Update: $method failed: $e');
      return null;
    }
  }
}
