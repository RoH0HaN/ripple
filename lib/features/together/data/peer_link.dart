import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Where a Listen Together connection is.
enum LinkStatus { idle, waiting, connecting, connected, failed }

/// Free STUN servers: each phone asks them "what's my public address?",
/// then the two phones try to talk to each other directly.
/// (A TURN relay for strict mobile networks comes in a later step.)
const Map<String, dynamic> _iceServers = {
  'iceServers': [
    {'urls': 'stun:stun.cloudflare.com:3478'},
    {'urls': 'stun:stun.l.google.com:19302'},
  ],
};

/// A direct phone-to-phone connection (WebRTC data channel).
///
/// Firestore is only the "introducer": the host writes an offer to
/// sessions/{pairId}, the partner writes an answer, and both write their
/// network addresses ("ICE candidates") to two small sub-collections.
/// Once connected, all data goes straight between the phones.
class PeerLink {
  PeerLink({required this.db, required this.pairId, required this.myUid});

  final FirebaseFirestore db;
  final String pairId;
  final String myUid;

  /// UI listens to these.
  final status = ValueNotifier<LinkStatus>(LinkStatus.idle);
  final rttMs = ValueNotifier<int?>(null); // round trip, phone → phone → back

  RTCPeerConnection? _pc;
  RTCDataChannel? _dc;
  final _subs = <StreamSubscription<dynamic>>[];
  final _pending = <RTCIceCandidate>[]; // candidates that arrived too early
  bool _remoteSet = false;
  Timer? _ping;
  bool _closed = false;

  DocumentReference<Map<String, dynamic>> get _doc =>
      db.collection('sessions').doc(pairId);

  // ------------------------------------------------------------ host

  /// Starts a session and waits for the partner to join.
  Future<void> host() async {
    status.value = LinkStatus.waiting;
    await _clearOldCandidates();

    final pc = await _createPc(isHost: true);
    // The host creates the channel; the partner receives it (onDataChannel).
    final init = RTCDataChannelInit()..ordered = true;
    _attach(await pc.createDataChannel('ripple', init));

    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await _doc.set({
      'host': myUid,
      'offer': {'sdp': offer.sdp, 'type': offer.type},
      'answer': null,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Wait for the answer…
    _subs.add(
      _doc.snapshots().listen((snap) async {
        final answer = snap.data()?['answer'];
        if (answer is Map && !_remoteSet && !_closed) {
          status.value = LinkStatus.connecting;
          await pc.setRemoteDescription(
            RTCSessionDescription(answer['sdp'] as String?, answer['type'] as String?),
          );
          await _remoteReady();
        }
      }),
    );
    // …and for the partner's addresses.
    _listenCandidates('guestCandidates');
  }

  // ------------------------------------------------------------ partner

  /// Joins the session the partner started.
  Future<void> join() async {
    final snap = await _doc.get();
    final offer = snap.data()?['offer'];
    if (offer is! Map) throw StateError('No session to join');
    status.value = LinkStatus.connecting;

    final pc = await _createPc(isHost: false);
    pc.onDataChannel = _attach;
    await pc.setRemoteDescription(
      RTCSessionDescription(offer['sdp'] as String?, offer['type'] as String?),
    );
    await _remoteReady();

    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    await _doc.update({
      'answer': {'sdp': answer.sdp, 'type': answer.type},
      'guest': myUid,
    });
    _listenCandidates('hostCandidates');
  }

  // ------------------------------------------------------------ shared

  Future<RTCPeerConnection> _createPc({required bool isHost}) async {
    final pc = await createPeerConnection(_iceServers);
    _pc = pc;
    final mine = _doc.collection(isHost ? 'hostCandidates' : 'guestCandidates');

    // Every address this phone can be reached at → Firestore.
    pc.onIceCandidate = (RTCIceCandidate c) {
      if (c.candidate == null || _closed) return;
      mine.add({
        'candidate': c.candidate,
        'sdpMid': c.sdpMid,
        'sdpMLineIndex': c.sdpMLineIndex,
      });
    };

    pc.onConnectionState = (RTCPeerConnectionState s) {
      debugPrint('Together: connection $s');
      if (_closed) return;
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          status.value = LinkStatus.failed;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          if (status.value == LinkStatus.connected) status.value = LinkStatus.failed;
        default:
          break;
      }
    };
    return pc;
  }

  void _listenCandidates(String collection) {
    _subs.add(
      _doc.collection(collection).snapshots().listen((snap) {
        for (final change in snap.docChanges) {
          if (change.type != DocumentChangeType.added) continue;
          final d = change.doc.data();
          if (d == null) continue;
          final c = RTCIceCandidate(
            d['candidate'] as String?,
            d['sdpMid'] as String?,
            (d['sdpMLineIndex'] as num?)?.toInt(),
          );
          // A candidate can only be added after the remote description.
          if (_remoteSet) {
            _pc?.addCandidate(c);
          } else {
            _pending.add(c);
          }
        }
      }),
    );
  }

  Future<void> _remoteReady() async {
    _remoteSet = true;
    for (final c in _pending) {
      await _pc?.addCandidate(c);
    }
    _pending.clear();
  }

  void _attach(RTCDataChannel dc) {
    _dc = dc;
    dc.onDataChannelState = (RTCDataChannelState s) {
      debugPrint('Together: channel $s');
      if (_closed) return;
      if (s == RTCDataChannelState.RTCDataChannelOpen) {
        status.value = LinkStatus.connected;
        _startPing();
      } else if (s == RTCDataChannelState.RTCDataChannelClosed) {
        _ping?.cancel();
        if (status.value == LinkStatus.connected) status.value = LinkStatus.failed;
      }
    };
    dc.onMessage = (RTCDataChannelMessage m) {
      if (!m.isBinary) _onText(m.text);
    };
  }

  /// Small JSON messages: {"t": "ping"} etc. (songs will be binary, later).
  void _onText(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    switch (decoded['t']) {
      case 'ping':
        _send({'t': 'pong', 'at': decoded['at']});
      case 'pong':
        final at = (decoded['at'] as num?)?.toInt();
        if (at != null) rttMs.value = DateTime.now().millisecondsSinceEpoch - at;
    }
  }

  void _send(Map<String, Object?> message) {
    final dc = _dc;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) return;
    dc.send(RTCDataChannelMessage(jsonEncode(message)));
  }

  /// Measures the delay once a second (shown as "Connected · 42 ms").
  void _startPing() {
    _ping?.cancel();
    _ping = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _send({'t': 'ping', 'at': DateTime.now().millisecondsSinceEpoch}),
    );
  }

  /// The host clears addresses left over from an earlier session.
  Future<void> _clearOldCandidates() async {
    for (final name in const ['hostCandidates', 'guestCandidates']) {
      final old = await _doc.collection(name).get();
      if (old.docs.isEmpty) continue;
      final batch = db.batch();
      for (final d in old.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
  }

  /// Hangs up. [endSession] also removes the session for both phones.
  Future<void> close({bool endSession = false}) async {
    _closed = true;
    _ping?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    try {
      await _dc?.close();
      await _pc?.close();
    } catch (_) {}
    _dc = null;
    _pc = null;
    status.value = LinkStatus.idle;
    rttMs.value = null;
    if (endSession) {
      try {
        await _doc.delete();
      } catch (_) {}
    }
  }
}
