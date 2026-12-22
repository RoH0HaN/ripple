import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'data/pairing_repository.dart';

final pairingRepositoryProvider = Provider<PairingRepository>(
  (ref) => PairingRepository(FirebaseFirestore.instance),
);

/// Who you're linked with, live. null = signed out or not linked yet.
final pairingProvider = StreamProvider<Pairing?>((ref) {
  final user = ref.watch(authUserProvider).value;
  if (user == null) return Stream.value(null);
  return ref.watch(pairingRepositoryProvider).watch(user.uid);
});
