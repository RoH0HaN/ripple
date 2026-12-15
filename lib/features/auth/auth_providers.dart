import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_service.dart';

final authServiceProvider = Provider<AuthService>(
  (ref) => AuthService(FirebaseAuth.instance),
);

/// The signed-in user, or null. Updates live.
final authUserProvider = StreamProvider<User?>(
  (ref) => ref.watch(authServiceProvider).changes,
);
