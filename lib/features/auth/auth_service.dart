import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/push/push.dart';

/// The "client_type": 3 client_id from android/app/google-services.json
const _webClientId =
    '1028006829432-r13j8gbbipf7r5u6obtt118nfmmt9n3h.apps.googleusercontent.com';

/// Google account → Firebase user. Firebase remembers the session,
/// so you stay signed in across app restarts.
class AuthService {
  AuthService(this._auth);
  final FirebaseAuth _auth;

  static Future<void>? _init;
  Future<void> _ready() =>
      _init ??= GoogleSignIn.instance.initialize(serverClientId: _webClientId);

  /// Emits the user on sign-in, null on sign-out.
  Stream<User?> get changes => _auth.authStateChanges();

  /// Shows Android's account picker. Returns null if you close it.
  Future<User?> signInWithGoogle() async {
    await _ready();
    final GoogleSignInAccount account;
    try {
      account = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }

    final idToken = account.authentication.idToken;
    final result = await _auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    return result.user;
  }

  Future<void> signOut() async {
    await _ready();
    await Push.unregister(); // while still signed in, so the Worker knows who
    await GoogleSignIn.instance.signOut();
    await _auth.signOut();
  }
}
