import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/push/push.dart';
import '../settings/settings_provider.dart';
import '../auth/auth_providers.dart';
import '../library/library_providers.dart';
import '../player/player_providers.dart';
import 'data/peer_link.dart';
import 'data/sync_engine.dart';
import 'jam_providers.dart';
import 'pairing_providers.dart';

/// The shared session document for our pair, live.
/// null = nobody has started listening together.
final sessionDocProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final pairing = ref.watch(pairingProvider).value;
  if (pairing == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('sessions')
      .doc(pairing.id)
      .snapshots()
      .map((s) => s.data());
});

/// A running Listen Together session on this phone:
/// the connection + the engine that shares and syncs the music.
class TogetherSession {
  TogetherSession(this.link, this.sync);
  final PeerLink link;
  final SyncEngine sync;

  Future<void> close({bool endSession = false}) async {
    await sync.dispose();
    await link.close(endSession: endSession);
  }
}

/// This phone's session (null = not in one).
/// Not autoDispose: it stays up while you browse the app.
final togetherProvider = NotifierProvider<TogetherController, TogetherSession?>(
  TogetherController.new,
);

class TogetherController extends Notifier<TogetherSession?> {
  @override
  TogetherSession? build() {
    ref.onDispose(() {
      if (state != null) debugPrint('Together: session closed (app part disposed)');
      state?.close();
    });
    return null;
  }

  Future<TogetherSession?> _newSession() async {
    final pairing = ref.read(pairingProvider).value;
    final user = ref.read(authUserProvider).value;
    if (pairing == null || user == null) return null;
    final link = PeerLink(
      db: FirebaseFirestore.instance,
      pairId: pairing.id,
      myUid: user.uid,
      useRelay: ref.read(settingsProvider).longDistance,
    );
    final sync = SyncEngine(
      link: link,
      handler: ref.read(audioHandlerProvider),
      // Read fresh each time, so a rescan is picked up.
      songById: (id) => ref.read(songsByIdProvider)[id],
      // Partner: play your own copy if you have the same song.
      findLocal: (title, artist, durationMs) => SyncEngine.matchSong(
        ref.read(songsProvider).value ?? const [],
        title,
        artist,
        durationMs,
      ),
    );
    return TogetherSession(link, sync);
  }

  /// Start a session and wait for the partner.
  Future<void> start() => _open(host: true);

  /// Join the session the partner started.
  Future<void> join() => _open(host: false);

  Future<void> _open({required bool host}) async {
    // One shared-listening thing at a time.
    if (ref.read(jamProvider) != null) {
      throw StateError('Leave the Jam first');
    }
    if (state != null) {
      debugPrint('Together: closing the old session to ${host ? 'start' : 'join'} again');
    }
    await state?.close();
    state = null;
    final session = await _newSession();
    if (session == null) return;
    state = session;
    try {
      if (host) {
        // host() marks this phone as the host; then the engine starts and
        // sends the current song as soon as the partner connects.
        await session.link.host();
        await session.sync.start();
        Push.sendInvite(); // wakes their phone even if Ripple is closed
      } else {
        // The engine listens first, so not a single piece of the song
        // arriving right after connecting is missed.
        await session.sync.start();
        await session.link.join();
      }
    } catch (e) {
      debugPrint('Together: ${host ? 'start' : 'join'} failed: $e');
      await session.close();
      state = null;
      rethrow;
    }
  }

  /// Leave and end the session for both phones.
  Future<void> leave() async {
    debugPrint('Together: Leave tapped');
    final session = state;
    state = null;
    // Left before they joined: take back the invite on their phone.
    if (session != null &&
        session.link.isHost &&
        session.link.status.value != LinkStatus.connected) {
      Push.cancelInvite();
    }
    await session?.close(endSession: true);
    // The partner gets their own music back (the host kept theirs).
    await ref
        .read(audioHandlerProvider)
        .restoreOwnQueue(ref.read(songsByIdProvider));
  }
}
