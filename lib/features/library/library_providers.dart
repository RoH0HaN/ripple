import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/permissions/media_permission.dart';
import 'data/media_store_source.dart';
import 'data/song.dart';

enum MediaAccess { granted, denied, permanentlyDenied }

/// Whether Ripple may read the music on this phone.
/// AsyncNotifier = state that loads asynchronously (like a Future you can update).
class MediaAccessNotifier extends AsyncNotifier<MediaAccess> {
  @override
  Future<MediaAccess> build() async => await MediaPermission.isGranted()
      ? MediaAccess.granted
      : MediaAccess.denied;

  Future<void> request() async {
    final status = await MediaPermission.request();
    // Android 13+: allow the playback notification (optional, but needed for controls).
    if (status.isGranted) await Permission.notification.request();
    state = AsyncData(
      status.isGranted
          ? MediaAccess.granted
          : status.isPermanentlyDenied
          ? MediaAccess.permanentlyDenied
          : MediaAccess.denied,
    );
  }
}

final mediaAccessProvider =
    AsyncNotifierProvider<MediaAccessNotifier, MediaAccess>(
      MediaAccessNotifier.new,
    );

/// All songs on the phone. ref.refresh(songsProvider) rescans.
final songsProvider = FutureProvider<List<Song>>(
  (ref) => MediaStoreSource.querySongs(),
);
