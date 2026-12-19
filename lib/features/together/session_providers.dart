import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'data/peer_link.dart';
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

/// This phone's connection to the partner (null = not connected).
/// Not autoDispose: the connection stays up while you browse the app.
final togetherProvider = NotifierProvider<TogetherController, PeerLink?>(
  TogetherController.new,
);

class TogetherController extends Notifier<PeerLink?> {
  @override
  PeerLink? build() {
    ref.onDispose(() => state?.close());
    return null;
  }

  PeerLink? _newLink() {
    final pairing = ref.read(pairingProvider).value;
    final user = ref.read(authUserProvider).value;
    if (pairing == null || user == null) return null;
    return PeerLink(
      db: FirebaseFirestore.instance,
      pairId: pairing.id,
      myUid: user.uid,
    );
  }

  /// Start a session and wait for the partner.
  Future<void> start() async {
    await state?.close();
    final link = _newLink();
    if (link == null) return;
    state = link;
    try {
      await link.host();
    } catch (_) {
      await link.close();
      state = null;
      rethrow;
    }
  }

  /// Join the session the partner started.
  Future<void> join() async {
    await state?.close();
    final link = _newLink();
    if (link == null) return;
    state = link;
    try {
      await link.join();
    } catch (_) {
      await link.close();
      state = null;
      rethrow;
    }
  }

  /// Leave and end the session for both phones.
  Future<void> leave() async {
    final link = state;
    state = null;
    await link?.close(endSession: true);
  }
}
