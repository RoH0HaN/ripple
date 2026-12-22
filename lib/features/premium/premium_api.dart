import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_providers.dart';
import '../together/pairing_providers.dart';

/// Ripple's Cloudflare Worker. Its address is public on purpose (the app
/// has to call it); it only answers signed-in users and checks everything
/// itself, so knowing it doesn't let anyone do more than the app can.
const kWorkerBase = 'https://ripple-worker.rohan-debnath.workers.dev';

/// Who gives this account the long-distance relay.
enum PremiumVia { you, partner, allowlist }

@immutable
class PremiumStatus {
  const PremiumStatus({required this.active, this.via, this.until});
  const PremiumStatus.none() : active = false, via = null, until = null;

  final bool active;
  final PremiumVia? via;
  final DateTime? until; // null = no end date (allowlist)

  factory PremiumStatus.fromJson(Map<String, dynamic> j) {
    final via = switch (j['via']) {
      'you' => PremiumVia.you,
      'partner' => PremiumVia.partner,
      'allowlist' => PremiumVia.allowlist,
      _ => null,
    };
    final until = j['until'] is String ? DateTime.tryParse(j['until']) : null;
    return PremiumStatus(
      active: j['active'] == true,
      via: via,
      until: until?.toLocal(),
    );
  }
}

/// A message from the Worker we can show the user ("This code has expired").
class PremiumException implements Exception {
  PremiumException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Calls the Worker as the signed-in user (also used by push).
Future<Map<String, dynamic>> workerCall(
  String path, [
  Map<String, dynamic>? body,
]) => _call(path, body);

Future<Map<String, dynamic>> _call(
  String path, [
  Map<String, dynamic>? body,
]) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) throw PremiumException('Sign in first.');
  final token = await user.getIdToken();
  final res = await http
      .post(
        Uri.parse('$kWorkerBase$path'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(body ?? const {}),
      )
      .timeout(const Duration(seconds: 12));
  final json =
      (res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body))
          as Map<String, dynamic>;
  if (res.statusCode != 200) {
    throw PremiumException(
      json['message'] as String? ?? 'Something went wrong (${res.statusCode}).',
    );
  }
  return json;
}

/// This account's Premium (or the partner's, which covers both).
/// Checks again when you sign in/out, when you link or unlink (a partner's
/// Premium covers you), and whenever Settings is opened.
final premiumStatusProvider = FutureProvider<PremiumStatus>((ref) async {
  final user = ref.watch(authUserProvider).value;
  ref.watch(pairingProvider.select((p) => p.value?.id));
  if (user == null) return const PremiumStatus.none();
  return PremiumStatus.fromJson(await _call('/status'));
});

/// Redeems a promo code. Returns the new status, or throws a
/// [PremiumException] with a message to show.
Future<PremiumStatus> redeemPromoCode(String code) async =>
    PremiumStatus.fromJson(await _call('/redeem', {'code': code}));
