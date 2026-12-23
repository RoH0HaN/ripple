import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'ice_servers.dart';

/// Where a Listen Together connection is.
enum LinkStatus { idle, waiting, connecting, connected, failed }

/// A direct phone-to-phone connection (WebRTC data channel).
///
/// Firestore is only the "introducer": the host writes an offer to
/// sessions/{pairId}, the partner writes an answer, and both write their
/// network addresses ("ICE candidates") to two small sub-collections.
/// Once connected, all data goes straight between the phones.
class PeerLink {
  PeerLink({
    required this.db,
    required this.pairId,
    required this.myUid,
    this.useRelay = true,
  });

  final FirebaseFirestore db;
  final String pairId;
  final String myUid;

  /// "Long-distance mode" in Settings: may use the TURN relay.
  final bool useRelay;

  /// UI listens to these.
  final status = ValueNotifier<LinkStatus>(LinkStatus.idle);
  final rttMs = ValueNotifier<int?>(null); // round trip, phone → phone → back

  /// true on the phone that started the session.
  bool get isHost => _isHost;
  bool _isHost = false;

  /// The partner's clock minus ours, in ms (from the pings). Lets both
  /// phones agree on "now" to within a few milliseconds.
  int get clockOffsetMs => _clockOffset;
  int _clockOffset = 0;
  final _recent = <(int rtt, int offset)>[]; // the last 5 minutes

  /// Messages for the sync engine (everything except ping / pong).
  void Function(Map<String, dynamic> message)? onJson;
  void Function(Uint8List bytes)? onBinary;

  RTCPeerConnection? _pc;
  RTCDataChannel? _dc;
  final _subs = <StreamSubscription<dynamic>>[];
  final _pending = <RTCIceCandidate>[]; // candidates that arrived too early
  bool _remoteSet = false;
  Timer? _ping;
  Timer? _connectTimeout;

  /// If the phones can't reach each other in time (no relay, strict
  /// network), give up and show "Try again" instead of spinning forever.
  void _startConnectTimeout() {
    _connectTimeout?.cancel();
    _connectTimeout = Timer(const Duration(seconds: 30), () {
      if (_closed || status.value != LinkStatus.connecting) return;
      _log('no connection after 30 s, giving up');
      status.value = LinkStatus.failed;
    });
  }

  bool _closed = false;

  DocumentReference<Map<String, dynamic>> get _doc =>
      db.collection('sessions').doc(pairId);

  // ------------------------------------------------------------ host

  /// Starts a session and waits for the partner to join.
  Future<void> host() async {
    _isHost = true;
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
          _startConnectTimeout();
          await pc.setRemoteDescription(
            RTCSessionDescription(
              answer['sdp'] as String?,
              answer['type'] as String?,
            ),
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
    _startConnectTimeout();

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
    // STUN + the TURN relay (for networks that block direct connections).
    final pc = await createPeerConnection(
      await iceConfiguration(useRelay: useRelay),
    );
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
      _log('connection $s');
      if (_closed) return;
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          status.value = LinkStatus.failed;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          if (status.value == LinkStatus.connected) {
            status.value = LinkStatus.failed;
          }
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
      _log('channel $s');
      if (_closed) return;
      if (s == RTCDataChannelState.RTCDataChannelOpen) {
        _channelOpened();
      } else if (s == RTCDataChannelState.RTCDataChannelClosed) {
        _ping?.cancel();
        if (status.value == LinkStatus.connected) {
          status.value = LinkStatus.failed;
        }
      }
    };
    // The partner's phone receives the channel already open, and
    // flutter_webrtc can send the "open" notice before anyone listens. Don't
    // depend on that notice alone.
    if (dc.state == RTCDataChannelState.RTCDataChannelOpen) _channelOpened();
    dc.onMessage = (RTCDataChannelMessage m) {
      if (m.isBinary) {
        onBinary?.call(m.binary);
      } else {
        _onText(m.text);
      }
    };
  }

  bool _opened = false;

  /// Connected (once: the open state can be seen both ways).
  void _channelOpened() {
    if (_opened || _closed) return;
    _opened = true;
    _connectTimeout?.cancel();
    status.value = LinkStatus.connected;
    _startPing();
  }

  /// Small JSON messages: {"t": "ping"} etc. (songs will be binary, later).
  void _onText(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    switch (decoded['t']) {
      case 'ping':
        // Answer with our own clock too, for the clock offset.
        _send({'t': 'pong', 'at': decoded['at'], 'now': _now()});
      case 'pong':
        final at = (decoded['at'] as num?)?.toInt();
        final theirs = (decoded['now'] as num?)?.toInt();
        if (at == null) return;
        final now = _now();
        final rtt = now - at;
        rttMs.value = rtt;
        if (theirs != null) _updateOffset(rtt, theirs - (at + rtt ~/ 2));
      default:
        onJson?.call(decoded);
    }
  }

  /// The offset from the fastest round trip of the last 5 minutes (one a
  /// second): the faster the trip, the less one direction was held up more
  /// than the other. Songs being sent, or a slow network for a while, can't
  /// pull the clock off; phone clocks drift far too little to matter in
  /// 5 minutes.
  void _updateOffset(int rtt, int offset) {
    _recent.add((rtt, offset));
    if (_recent.length > 300) _recent.removeAt(0);
    var best = _recent.first;
    for (final r in _recent) {
      if (r.$1 < best.$1) best = r;
    }
    _clockOffset = best.$2;
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  /// The partner's clock, right now (ms since 1970).
  int partnerNow() => _now() + _clockOffset;

  bool get isOpen => _dc?.state == RTCDataChannelState.RTCDataChannelOpen;

  void _send(Map<String, Object?> message) {
    final dc = _dc;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
      return;
    }
    final text = jsonEncode(message);
    // WebRTC hangs up the channel if one message is over 256 KB. Log big
    // ones, so a drop can be traced to them.
    if (text.length > 150000) {
      _log('big "${message['t']}" message: ${utf8.encode(text).length} bytes');
    }
    dc.send(RTCDataChannelMessage(text));
  }

  /// For the sync engine.
  void sendJson(Map<String, Object?> message) => _send(message);

  /// Sends a piece of a file. Waits while too much is still queued, so a
  /// big song never floods the phone's memory.
  /// [maxQueued]: wait while more than this is still queued (lower keeps
  /// other messages, like pings, from waiting behind the file).
  ///
  /// Asks the phone how much is really queued: the [bufferedAmount] field
  /// is only updated now and then, so it said "nothing queued" while whole
  /// songs piled up, and pings and play/pause waited seconds behind them
  /// (the drift and the "sent in 0 s" in the logs).
  Future<bool> sendBinary(Uint8List bytes, {int maxQueued = 256 * 1024}) async {
    final dc = _dc;
    if (dc == null || !isOpen) return false;
    while (true) {
      int queued;
      try {
        queued = await dc.getBufferedAmount();
      } catch (_) {
        queued = dc.bufferedAmount ?? 0;
      }
      if (queued <= maxQueued) break;
      await Future<void>.delayed(const Duration(milliseconds: 15));
      if (!isOpen || _closed) return false;
    }
    await dc.send(RTCDataChannelMessage.fromBinary(bytes));
    return true;
  }

  /// Measures the delay once a second (shown as "Connected · 42 ms").
  void _startPing() {
    _ping?.cancel();
    _send({'t': 'ping', 'at': _now()});
    _ping = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _send({'t': 'ping', 'at': _now()}),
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

  /// Log line with the time, so the two phones' logs can be lined up.
  static void _log(String text) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    debugPrint('Together $t: $text');
  }

  /// Hangs up. [endSession] also removes the session for both phones.
  Future<void> close({bool endSession = false}) async {
    _log('hanging up${endSession ? ' and ending the session' : ''}');
    _closed = true;
    _connectTimeout?.cancel();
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
        // Network details (they include IP addresses) go too, not just the
        // session itself: nothing about the call stays in Firestore.
        await _clearOldCandidates();
        await _doc.delete();
      } catch (_) {}
    }
  }
}
