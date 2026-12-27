import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../premium/premium_api.dart';

/// The Worker hands out relay passwords here (only to Premium accounts).
const kTurnWorkerUrl = '$kWorkerBase/turn';

/// STUN only: lets phones find each other directly. Enough on many Wi-Fi
/// networks, but not between two phones on mobile data (carrier NAT).
const _stunOnly = <Map<String, dynamic>>[
  {'urls': 'stun:stun.cloudflare.com:3478'},
  {'urls': 'stun:stun.l.google.com:19302'},
];

List<Map<String, dynamic>>? _cached;
DateTime _cachedUntil = DateTime(0);

/// The ICE servers for a new connection: STUN plus Cloudflare's TURN
/// relay. When a direct path can't open, both phones send the music
/// through the relay instead.
///
/// The relay password comes from our Worker, which only answers signed-in
/// Ripple users, and expires after a few hours. It's cached until then.
/// If the Worker can't be reached, this falls back to STUN only (works on
/// friendly networks, like before).
Future<Map<String, dynamic>> iceConfiguration({bool useRelay = true}) async {
  // "Long-distance mode" off in Settings: direct connections only.
  final servers = useRelay ? await _turnServers() : null;
  return {
    'iceServers': [..._stunOnly, ...?servers],
  };
}

/// Fetches the relay password before it's needed (the Together tab opened,
/// an invite came in), so connecting doesn't have to wait for it.
void prepareRelay() => unawaited(_turnServers());

Future<List<Map<String, dynamic>>?>? _fetching;

Future<List<Map<String, dynamic>>?> _turnServers() async {
  if (_cached != null && DateTime.now().isBefore(_cachedUntil)) return _cached;
  // Being fetched already: wait for that one.
  try {
    return await (_fetching ??= _fetchTurnServers());
  } finally {
    _fetching = null;
  }
}

Future<List<Map<String, dynamic>>?> _fetchTurnServers() async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final token = await user.getIdToken();
    final res = await http
        .post(
          Uri.parse(kTurnWorkerUrl),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      // 403 = no Premium on this account or its partner's.
      debugPrint('Together: TURN worker answered ${res.statusCode}');
      return null;
    }
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (json['iceServers'] as List)
        .cast<Map<String, dynamic>>()
        // Cloudflare's own STUN entry is already in _stunOnly.
        .where((s) => s['username'] != null)
        .toList();
    final ttl = (json['ttl'] as num?)?.toInt() ?? 3600;
    _cached = list;
    // Refresh well before it expires.
    _cachedUntil = DateTime.now().add(Duration(seconds: ttl ~/ 2));
    debugPrint('Together: TURN relay ready');
    return list;
  } catch (e) {
    debugPrint('Together: TURN credentials failed → $e');
    return null;
  }
}
