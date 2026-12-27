import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'fine_sync.dart';
import 'ice_servers.dart';

/// Where a Listen Together connection is.
enum LinkStatus { idle, waiting, connecting, connected, failed }

/// A direct phone-to-phone connection (WebRTC data channel).
///
/// Firestore is only the "introducer": the host writes an offer to
/// sessions/{pairId}, the partner writes an answer, and both write their
/// network addresses ("ICE candidates") to two small sub-collections.
/// Once connected, all data goes straight between the phones.
///
/// Phones on mobile data lose touch for a moment quite often. That is
/// "Reconnecting…" ([reconnecting]), not a failure: WebRTC usually recovers
/// by itself, and if it doesn't, the host repairs the connection in place
/// (an ICE restart: new addresses, same connection, nothing restarts). With
/// an older Ripple on the other phone only the first part works.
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

  /// Connected, but the phones lost touch for a moment and are finding each
  /// other again. The music keeps playing; messages wait until it's back.
  final reconnecting = ValueNotifier<bool>(false);

  /// The partner left (on purpose), so this session is over.
  VoidCallback? onPartnerLeft;

  /// The partner started a new session while this one is waiting, out of
  /// touch or broken: join that one instead. (Both tapped Start at once, or
  /// their phone started again after the connection was lost.)
  VoidCallback? onNewSession;

  /// Were the two phones ever connected in this session?
  bool get wasConnected => _opened;

  /// Which session this is. Written in it by the host, so what's left of an
  /// old session never touches a newer one.
  String? _id;
  bool _toldNew = false;
  DateTime? _failedAt;

  static String _idOf(Map<String, dynamic> data) {
    final id = data['sid'];
    // (A session made by an older Ripple has none: when it was made, then.)
    return id is String ? id : 'at ${data['createdAt']}';
  }

  /// Out of touch, or broken not long ago: a new session by the partner is
  /// joined without asking.
  bool get rejoins {
    if (reconnecting.value) return true;
    final at = _failedAt;
    return status.value == LinkStatus.failed &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 5);
  }

  /// true on the phone that started the session.
  bool get isHost => _isHost;
  bool _isHost = false;

  /// The partner's clock minus ours, in ms (from the pings). Lets both
  /// phones agree on "now" to within a few milliseconds.
  int get clockOffsetMs => _clock.value;
  final _clock = ClockOffset();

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
  Timer? _graceTimer;

  // Repairs (ICE restarts). [_rev] counts offers: 0 is the first one.
  int _rev = 0;
  int _answeredRev = -1; // host: the last answer applied
  int _repairs = 0;
  static const _maxRepairs = 3;

  /// If the phones can't reach each other in time (no relay, strict
  /// network), give up and show "Try again" instead of spinning forever.
  void _startConnectTimeout() {
    _connectTimeout?.cancel();
    _connectTimeout = Timer(const Duration(seconds: 30), () {
      if (_closed || status.value != LinkStatus.connecting) return;
      _log('no connection after 30 s, giving up');
      _fail();
    });
  }

  bool _closed = false;

  DocumentReference<Map<String, dynamic>> get _doc =>
      db.collection('sessions').doc(pairId);

  // ------------------------------------------------------------ host

  /// Starts a session and waits for the partner to join.
  Future<void> host() async {
    _isHost = true;
    final id = _id =
        '${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
    status.value = LinkStatus.waiting;
    final took = Stopwatch()..start();
    // Done meanwhile; must be over before this phone writes its own.
    Object? clearError;
    final cleared = _clearOldCandidates().catchError((Object e) {
      clearError = e;
    });

    final pc = await _createPc(isHost: true);
    // The host creates the channel; the partner receives it (onDataChannel).
    final init = RTCDataChannelInit()..ordered = true;
    _attach(await pc.createDataChannel('ripple', init));

    final offer = await pc.createOffer();
    await cleared;
    if (clearError != null) throw clearError!;
    _stopIfClosed();
    await pc.setLocalDescription(offer);
    await _doc.set({
      'host': myUid,
      'sid': id,
      'offer': {'sdp': offer.sdp, 'type': offer.type},
      'rev': 0,
      'answer': null,
      'createdAt': FieldValue.serverTimestamp(),
    });

    _stopIfClosed();

    _log('ready to be joined after ${took.elapsedMilliseconds} ms');

    // Wait for answers (the first one, and one after each repair)…
    _subs.add(
      _doc.snapshots().listen((snap) async {
        if (_closed || !_stillOurs(snap)) return;
        final answer = snap.data()?['answer'];
        // An older Ripple doesn't send answerRev: that's the first answer.
        final rev = (snap.data()?['answerRev'] as num?)?.toInt() ?? 0;
        if (answer is! Map || rev != _rev || rev == _answeredRev) return;
        _answeredRev = rev;
        if (rev == 0) {
          status.value = LinkStatus.connecting;
          _startConnectTimeout();
        }
        try {
          await pc.setRemoteDescription(
            RTCSessionDescription(
              answer['sdp'] as String?,
              answer['type'] as String?,
            ),
          );
          await _remoteReady();
        } catch (e) {
          _log('answer failed: $e');
        }
      }, onError: _watchFailed),
    );
    // …and for the partner's addresses.
    _listenCandidates('guestCandidates');
  }

  /// Host: repair the connection in place (new addresses, same channel).
  Future<void> _repair() async {
    final pc = _pc;
    if (!_isHost || pc == null || _closed) return;
    if (_repairs >= _maxRepairs) {
      _log('repairs used up, giving up');
      _fail();
      return;
    }
    _repairs++;
    _log('repairing the connection (try $_repairs)');
    // Not back in 15 s: try again (or give up after the last try).
    _graceTimer?.cancel();
    _graceTimer = Timer(const Duration(seconds: 15), () {
      if (!_closed && reconnecting.value) _repair();
    });
    try {
      final rev = ++_rev;
      await pc.restartIce();
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      if (_closed || _toldNew) return;
      await _doc.update({
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'rev': rev,
      });
    } catch (e) {
      _log('repair failed: $e');
    }
  }

  // ------------------------------------------------------------ partner

  /// Joins the session the partner started.
  Future<void> join() async {
    final snap = await _doc.get();
    final data = snap.data();
    final offer = data?['offer'];
    if (data == null || offer is! Map) throw StateError('No session to join');
    _stopIfClosed();
    _id = _idOf(data);
    _rev = (data['rev'] as num?)?.toInt() ?? 0;
    status.value = LinkStatus.connecting;
    _startConnectTimeout();

    final pc = await _createPc(isHost: false);
    pc.onDataChannel = _attach;
    await _answer(pc, offer, _rev);
    _stopIfClosed();
    _listenCandidates('hostCandidates');

    // A new offer after this one = the host is repairing the connection.
    _subs.add(
      _doc.snapshots().listen((snap) async {
        if (_closed || !_stillOurs(snap)) return;
        final rev = (snap.data()?['rev'] as num?)?.toInt() ?? 0;
        final newOffer = snap.data()?['offer'];
        if (rev <= _rev || newOffer is! Map) return;
        _rev = rev;
        _log('the host is repairing the connection');
        // It's still there: give it time again.
        if (reconnecting.value) _lostTouch(Duration.zero);
        try {
          await _answer(pc, newOffer, rev);
        } catch (e) {
          _log('repair answer failed: $e');
        }
      }, onError: _watchFailed),
    );
  }

  Future<void> _answer(
    RTCPeerConnection pc,
    Map<dynamic, dynamic> offer,
    int rev,
  ) async {
    await pc.setRemoteDescription(
      RTCSessionDescription(offer['sdp'] as String?, offer['type'] as String?),
    );
    await _remoteReady();
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    if (_closed) return;
    await _doc.update({
      'answer': {'sdp': answer.sdp, 'type': answer.type},
      'answerRev': rev,
      'guest': myUid,
    });
  }

  // ------------------------------------------------------------ shared

  /// You left while this was still getting going: go no further (else it
  /// would still invite the partner, to a session nobody is in).
  void _stopIfClosed() {
    if (_closed) throw StateError('Left meanwhile');
  }

  void _watchFailed(Object e) => _log('watching the session failed: $e');

  /// Is what's written in Firestore still this session? If not: the partner
  /// left (it's gone), or started a new one.
  bool _stillOurs(DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.data();
    if (data == null) {
      // Gone, says Firestore itself (not this phone's copy, out of date).
      if (!snap.metadata.isFromCache && status.value != LinkStatus.waiting) {
        _log('the partner ended the session');
        _partnerLeft();
      }
      return false;
    }
    if (_idOf(data) == _id) return true;
    final host = data['host'];
    if (!_toldNew &&
        host is String &&
        host != myUid &&
        data['offer'] != null &&
        data['answer'] == null &&
        (status.value == LinkStatus.waiting || rejoins)) {
      _toldNew = true;
      _log('the partner started a new session: joining that one');
      onNewSession?.call();
    }
    return false;
  }

  bool _toldLeft = false;
  void _partnerLeft() {
    if (_closed || _toldLeft) return;
    _toldLeft = true;
    onPartnerLeft?.call();
  }

  /// Out of touch: wait [grace], then the host repairs. The partner waits
  /// for the host's repairs. Hearing of none for 30 s, it gives up: their
  /// Ripple was probably closed.
  void _lostTouch(Duration grace) {
    if (!reconnecting.value) {
      reconnecting.value = true;
      _log('lost touch, reconnecting…');
    }
    _graceTimer?.cancel();
    _graceTimer = _isHost
        ? Timer(grace, () {
            if (!_closed && reconnecting.value) _repair();
          })
        : Timer(const Duration(seconds: 30), () {
            if (!_closed && reconnecting.value) _fail();
          });
  }

  void _fail() {
    _graceTimer?.cancel();
    _connectTimeout?.cancel();
    _failedAt = DateTime.now();
    status.value = LinkStatus.failed;
    reconnecting.value = false;
  }

  Future<RTCPeerConnection> _createPc({required bool isHost}) async {
    // STUN + the TURN relay (for networks that block direct connections).
    final pc = await createPeerConnection(
      await iceConfiguration(useRelay: useRelay),
    );
    if (_closed) {
      await pc.close();
      _stopIfClosed();
    }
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
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          if (reconnecting.value) _log('back');
          _graceTimer?.cancel();
          reconnecting.value = false;
          _repairs = 0;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          // A moment out of touch (common on mobile data). Usually it comes
          // back by itself; if not within 8 s, the host repairs it.
          if (status.value == LinkStatus.connected) {
            _lostTouch(const Duration(seconds: 8));
          }
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          if (status.value == LinkStatus.connected) {
            _lostTouch(Duration.zero);
          } else if (status.value == LinkStatus.connecting) {
            _log('could not connect');
            _fail();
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
            _pc?.addCandidate(c).catchError((_) {});
          } else {
            _pending.add(c);
          }
        }
      }, onError: _watchFailed),
    );
  }

  Future<void> _remoteReady() async {
    _remoteSet = true;
    for (final c in _pending) {
      try {
        await _pc?.addCandidate(c);
      } catch (_) {}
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
        if (status.value == LinkStatus.connected) _fail();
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
      case 'bye':
        _log('the partner left');
        _partnerLeft();
      default:
        onJson?.call(decoded);
    }
  }

  void _updateOffset(int rtt, int offset) {
    if (_clock.add(rtt, offset)) {
      _log('a phone\'s clock was changed: measuring it again');
    }
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  /// The partner's clock, right now (ms since 1970).
  int partnerNow() => _now() + _clock.value;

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
      // Out of touch: wait longer between checks.
      await Future<void>.delayed(
        Duration(milliseconds: reconnecting.value ? 250 : 15),
      );
      if (!isOpen || _closed) return false;
    }
    await dc.send(RTCDataChannelMessage.fromBinary(bytes));
    return true;
  }

  /// Measures the delay once a second (shown as "Connected · 42 ms"). A few
  /// quick ones first, so the clocks agree before the first song starts.
  void _startPing() {
    _ping?.cancel();
    void ping() => _send({'t': 'ping', 'at': _now()});
    ping();
    var quick = 0;
    _ping = Timer.periodic(const Duration(milliseconds: 200), (_) {
      ping();
      if (++quick < 5) return;
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 1), (_) => ping());
    });
  }

  /// The host clears addresses left over from an earlier session.
  Future<void> _clearOldCandidates() async {
    Future<void> clear(String name) async {
      final old = await _doc.collection(name).get();
      if (old.docs.isEmpty) return;
      final batch = db.batch();
      for (final d in old.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }

    await Future.wait([clear('hostCandidates'), clear('guestCandidates')]);
  }

  /// Log line with the time, so the two phones' logs can be lined up.
  static void _log(String text) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    debugPrint('Together $t: $text');
  }

  /// So their phone says you left, not that the connection broke.
  void sayBye() {
    if (_saidBye || reconnecting.value) return;
    _saidBye = true;
    _send({'t': 'bye'});
  }

  bool _saidBye = false;

  /// Hangs up. [endSession] also removes the session for both phones.
  Future<void> close({bool endSession = false}) async {
    if (_closed) return;
    _log('hanging up${endSession ? ' and ending the session' : ''}');
    _closed = true;
    _connectTimeout?.cancel();
    _graceTimer?.cancel();
    if (endSession && isOpen && !reconnecting.value) {
      sayBye();
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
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
    reconnecting.value = false;
    status.value = LinkStatus.idle;
    rttMs.value = null;
    if (endSession) {
      try {
        // Network details (they include IP addresses) go too, not just the
        // session itself: nothing about the call stays in Firestore.
        // (Unless the partner has started a new one there meanwhile.)
        final id = _id;
        final data = (await _doc.get()).data();
        if (id != null && data != null && _idOf(data) != id) return;
        await _clearOldCandidates();
        await _doc.delete();
      } catch (_) {}
    }
  }
}
