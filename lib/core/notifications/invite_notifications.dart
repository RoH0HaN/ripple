import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// "Rohan wants to listen together  [Join] [Not now]".
///
/// A LOCAL notification: Ripple shows it itself while it's running, including
/// in the background while music plays. (When Ripple is fully closed, a
/// server has to wake it up: that's push notifications, a later step.)
class InviteNotifications {
  InviteNotifications._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _id = 4242; // one invite at a time, so one fixed id

  /// Action ids, sent back when a button is tapped.
  static const join = 'join';
  static const decline = 'decline';
  static const open = 'open'; // the notification itself was tapped

  /// Set by the home screen: what to do when a button is tapped.
  static void Function(String action)? onAction;

  static Future<void> init() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        // Same small white Ripple mark as the music notification.
        android: AndroidInitializationSettings('ic_stat_ripple'),
      ),
      onDidReceiveNotificationResponse: (response) {
        onAction?.call(response.actionId ?? open);
      },
    );
  }

  static Future<void> showInvite(String partnerName) async {
    try {
      await _plugin.show(
        id: _id,
        title: '$partnerName wants to listen together',
        body: 'Join to hear the same song at the same time.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'ripple_together',
            'Listen Together invites',
            channelDescription: 'When your partner starts listening together',
            importance: Importance.high, // pops up at the top of the screen
            priority: Priority.high,
            category: AndroidNotificationCategory.message,
            timeoutAfter: 10 * 60 * 1000, // an invite is old after 10 minutes
            actions: [
              // showsUserInterface: opens Ripple, then joins.
              AndroidNotificationAction(join, 'Join', showsUserInterface: true),
              // Just closes the notification.
              AndroidNotificationAction(decline, 'Not now'),
            ],
          ),
        ),
      );
    } catch (e) {
      debugPrint('Invite notification failed: $e');
    }
  }

  /// The invite was answered, cancelled or ended.
  static Future<void> clear() async {
    try {
      await _plugin.cancel(id: _id);
    } catch (_) {}
  }
}
