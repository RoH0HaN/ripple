// The token API (getToken / onTokenRefresh / deleteToken) is deprecated in
// firebase_messaging 17 in favour of Firebase Installation IDs. Moving needs
// the Worker to send by installation ID too, so it's its own change; until
// then the token API keeps working.
// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../../features/premium/premium_api.dart';
import '../../firebase_options.dart';
import '../notifications/invite_notifications.dart';

/// Push notifications (Firebase Cloud Messaging), so Listen Together
/// invites arrive even when Ripple is fully closed.
///
/// - This phone's push address ("token") is given to our Worker after
///   sign-in, and taken back at sign-out.
/// - Starting a session asks the Worker to push an invite to the partner.
///   The Worker checks the session is real before sending anything.
/// - The push is a small data message; Ripple wakes up in the background
///   and shows the usual "Join / Not now" notification.
class Push {
  Push._();

  static String? _registeredFor; // uid whose token the Worker has
  static StreamSubscription<String>? _refresh;

  /// Call once at start-up, right after Firebase.initializeApp.
  static void init() {
    FirebaseMessaging.onBackgroundMessage(rippleBackgroundMessage);
    // Ripple is open: its Firestore listener already shows invites (same
    // notification id), so a push only needs to handle "cancelled".
    FirebaseMessaging.onMessage.listen((m) {
      if (m.data['type'] == 'invite_cancel') InviteNotifications.clear();
    });
  }

  /// After sign-in (and at every start while signed in).
  static Future<void> register(String uid) async {
    if (_registeredFor == uid) return;
    try {
      // Android 13+: asks to allow notifications (once).
      await FirebaseMessaging.instance.requestPermission();
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return;
      await workerCall('/push/register', {'token': token});
      _registeredFor = uid;
      _refresh ??= FirebaseMessaging.instance.onTokenRefresh.listen(
        (t) => workerCall('/push/register', {
          'token': t,
        }).catchError((_) => <String, dynamic>{}),
      );
    } catch (e) {
      debugPrint('Push: register failed → $e');
    }
  }

  /// Before signing out: this phone stops getting that account's invites.
  static Future<void> unregister() async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await workerCall('/push/unregister', {'token': token});
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Push: unregister failed → $e');
    }
    _registeredFor = null;
  }

  /// You just started a session: wake your partner's phone.
  static void sendInvite() {
    workerCall('/push/invite').catchError((Object e) {
      debugPrint('Push: invite failed → $e');
      return <String, dynamic>{};
    });
  }

  /// You left before they joined: take the invite back.
  static void cancelInvite() {
    workerCall('/push/cancel').catchError((Object e) => <String, dynamic>{});
  }

  /// Shows (or removes) the invite for a push message.
  static Future<void> handle(RemoteMessage m) async {
    switch (m.data['type']) {
      case 'invite':
        // "sender", not "from": Firebase reserves "from" in data messages.
        await InviteNotifications.showInvite(
          m.data['sender'] ?? 'Your partner',
        );
      case 'invite_cancel':
        await InviteNotifications.clear();
    }
  }
}

/// Runs when a push arrives while Ripple is in the background or closed,
/// in a separate, short-lived copy of the app.
@pragma('vm:entry-point')
Future<void> rippleBackgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await InviteNotifications.init();
  await Push.handle(message);
}
