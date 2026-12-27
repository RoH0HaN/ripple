import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'fine_sync.dart';
import 'ice_servers.dart';
import 'peer_link.dart' show LinkStatus;

export 'peer_link.dart' show LinkStatus;

/// Jam's own phone-to-phone connection (WebRTC data channels), one per
/// guest. Kept apart from Listen Together's PeerLink on purpose: changes
/// made for Jam must never affect Listen Together.
///
/// Firestore is only the "introducer": the host writes an offer to
/// sessions/{pairId}, the partner writes an answer, and both write their
/// network addresses ("ICE candidates") to two small sub-collections.
/// Once connected, all data goes straight between the phones.
///
/// Two lanes:
/// - "ripple": small messages (ping, play / pause, sync, queue…), so they
///   never wait behind a song.
/// - "ripple-files": songs, with the messages that describe them (a file's
///   pieces must follow its description in order).
/// An older Ripple has only the first lane; then everything goes there.
///
/// Phones on mobile data lose touch for a moment quite often. That is
/// "Reconnecting…" ([reconnecting]), not a failure: WebRTC usually recovers
/// by itself, and if it doesn't, the host repairs the connection in place
/// (an ICE restart: new addresses, same connection, nothing restarts).
///
/// Jam uses the same connection, one per guest, with [doc] pointing at
/// jams/{code}/peers/{guestUid} and the relay off ([useRelay] false).
class JamLink {
  JamLink({
    required this.db,
    this.pairId = '',
    required this.myUid,
    this.useRelay = true,
    DocumentReference<Map<String, dynamic>>? doc,
  }) : _docOverride = doc;

  final FirebaseFirestore db;
  final String pairId;
  final String myUid;

  /// "Long-distance mode" in Settings: may use the TURN relay.
  final bool useRelay;

  final DocumentReference<Map<String, dynamic>>? _docOverride;

  /// UI listens to these.
  final status = ValueNotifier<LinkStatus>(LinkStatus.idle);
  final rttMs = ValueNotifier<int?>(null); // round trip, phone → phone → back

  /// Connected, but the phones lost touch for a moment and are finding each
  /// other again. Music keeps playing; messages wait until it's back.
  final reconnecting = ValueNotifier<bool>(false);

  /// Listen Together host: the partner started a session at the same
  /// moment and theirs won. The controller then joins theirs.
  VoidCallback? onTakenOver;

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
  RTCDataChannel? _ctl; // small messages
  RTCDataChannel? _files; // songs (null with an older Ripple)
  final _subs = <StreamSubscription<dynamic>>[];
  final _pending = <RTCIceCandidate>[]; // candidates that arrived too early
  bool _remoteSet = false;
  bool _closed = false;
  Timer? _ping;
  Timer? _connectTimeout;
  Timer? _graceTimer;

  // Repairs (ICE restarts). [_rev] counts offers: 0 is the first one.
  int _rev = 0;
  int _answeredRev = -1; // host: the last answer applied
  int _repairs = 0;
  static const _maxRepairs = 3;

  DocumentReference<Map<String, dynamic>> get _doc =>
      _docOverride ?? db.collection('sessions').doc(pairId);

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

  // ------------------------------------------------------------ host

  /// Starts a session and waits for the partner to join.
  Future<void> host() async {
    _isHost = true;
    status.value = LinkStatus.waiting;
    final took = Stopwatch()..start();
    // Done meanwhile; must be over before this phone writes its own.
    Object? clearError;
    final cleared = _clearOldCandidates().catchError((Object e) {
      clearError = e;
    });

    final pc = await _createPc(isHost: true);
    // The host creates the lanes; the partner receives them (onDataChannel).
    // id -1 = let WebRTC pick: flutter_webrtc's default id is 0 for every
    // channel, and two channels asking for id 0 collide and close at once.
    _attach(await pc.createDataChannel('ripple', _lane()));
    _attach(await pc.createDataChannel('ripple-files', _lane()));

    final offer = await pc.createOffer();
    await cleared;
    if (clearError != null) throw clearError!;
    _stopIfClosed();
    await pc.setLocalDescription(offer);
    // merge: a Jam guest's name and photo are already in this document.
    await _doc.set({
      'host': myUid,
      'offer': {'sdp': offer.sdp, 'type': offer.type},
      'rev': 0,
      'answer': null,
      'answerRev': null,
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    _log('ready to be joined after ${took.elapsedMilliseconds} ms');

    // Wait for answers (the first one, and one after each repair)…
    _subs.add(
      _doc.snapshots().listen((snap) async {
        final data = snap.data();
        if (data == null || _closed) return;
        // Both phones pressed "Start" at once and theirs was saved last:
        // join theirs instead (Listen Together only).
        final host = data['host'];
        if (host is String && host != myUid && data['offer'] != null) {
          if (status.value == LinkStatus.waiting) onTakenOver?.call();
          return;
        }
        final answer = data['answer'];
        // An older Ripple doesn't send answerRev: that's the first answer.
        final rev = (data['answerRev'] as num?)?.toInt() ?? 0;
        if (answer is! Map || rev != _rev || rev == _answeredRev) {
          return;
        }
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

  static RTCDataChannelInit _lane() => RTCDataChannelInit()
    ..ordered = true
    ..id = -1;

  /// Host: repair the connection in place (new addresses, same channels).
  Future<void> _repair() async {
    final pc = _pc;
    if (!_isHost || pc == null || _closed) return;
    if (_repairs >= _maxRepairs) {
      _log('repairs used up, giving up');
      _fail();
      return;
    }
    _repairs++;
    _rev++;
    _log('repairing the connection (try $_repairs)');
    try {
      await pc.restartIce();
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await _doc.update({
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'rev': _rev,
      });
    } catch (e) {
      _log('repair failed: $e');
    }
    // Not back in 15 s: try again (or give up after the last try).
    _graceTimer?.cancel();
    _graceTimer = Timer(const Duration(seconds: 15), () {
      if (!_closed && reconnecting.value) _repair();
    });
  }

  // ------------------------------------------------------------ partner

  /// Joins the session the partner started.
  Future<void> join() async {
    final snap = await _doc.get();
    final data = snap.data();
    final offer = data?['offer'];
    if (offer is! Map) throw StateError('No session to join');
    status.value = LinkStatus.connecting;
    _startConnectTimeout();

    final pc = await _createPc(isHost: false);
    pc.onDataChannel = _attach;
    _rev = (data?['rev'] as num?)?.toInt() ?? 0;
    await _answer(pc, offer);
    _listenCandidates('hostCandidates');

    // A new offer after this one = the host is repairing the connection.
    _subs.add(
      _doc.snapshots().listen((s) async {
        final d = s.data();
        if (d == null || _closed) return;
        final rev = (d['rev'] as num?)?.toInt() ?? 0;
        final newOffer = d['offer'];
        if (rev <= _rev || newOffer is! Map) return;
        _rev = rev;
        _log('the host is repairing the connection');
        // It's still there: give it time again.
        if (reconnecting.value) _lostTouch(Duration.zero);
        try {
          await _answer(pc, newOffer);
        } catch (e) {
          _log('repair answer failed: $e');
        }
      }, onError: _watchFailed),
    );
  }

  Future<void> _answer(
    RTCPeerConnection pc,
    Map<dynamic, dynamic> offer,
  ) async {
    await pc.setRemoteDescription(
      RTCSessionDescription(offer['sdp'] as String?, offer['type'] as String?),
    );
    await _remoteReady();
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    await _doc.update({
      'answer': {'sdp': answer.sdp, 'type': answer.type},
      'answerRev': _rev,
      'guest': myUid,
    });
  }

  // ------------------------------------------------------------ shared

  /// Firestore stopped showing the connection details (signed out, or the
  /// Jam is gone). The phones' own connection carries on without it.
  void _watchFailed(Object e) => _log('watching the Jam failed: $e');

  /// Hung up while this was still getting going: go no further.
  void _stopIfClosed() {
    if (_closed) throw StateError('Left meanwhile');
  }

  Future<RTCPeerConnection> _createPc({required bool isHost}) async {
    // With the relay: STUN + TURN. Without (Jam, or long-distance off):
    // STUN only, so phones connect directly, on the same Wi-Fi or over the
    // internet when their networks allow it.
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

  /// Out of touch: wait [grace], then the host repairs. The partner waits
  /// for the host's repairs. Hearing of none for 30 s, it gives up: their
  /// Ripple was probably closed.
  void _lostTouch(Duration grace) {
    if (!reconnecting.value) {
      reconnecting.value = true;
      _log('lost touch, reconnecting…');
    }
    _graceTimer?.cancel();
    if (_isHost) {
      _graceTimer = Timer(grace, () {
        if (!_closed && reconnecting.value) _repair();
      });
    } else {
      _graceTimer = Timer(const Duration(seconds: 30), () {
        if (!_closed && reconnecting.value) _fail();
      });
    }
  }

  void _fail() {
    _graceTimer?.cancel();
    reconnecting.value = false;
    status.value = LinkStatus.failed;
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
    final isFiles = dc.label == 'ripple-files';
    if (isFiles) {
      _files = dc;
    } else {
      _ctl = dc;
    }
    dc.onDataChannelState = (RTCDataChannelState s) {
      _log('${dc.label} $s');
      if (_closed || isFiles) return; // the small-message lane decides
      if (s == RTCDataChannelState.RTCDataChannelOpen) {
        _laneOpened();
      } else if (s == RTCDataChannelState.RTCDataChannelClosed) {
        _ping?.cancel();
        if (status.value == LinkStatus.connected) {
          _log('the message lane closed while connected');
          _fail();
        }
      }
    };
    // A lane the other phone made arrives already open, and flutter_webrtc
    // sends its "open" notice before anyone listens: it would be missed
    // (connected, songs arriving, yet stuck on "Connecting…").
    if (!isFiles && dc.state == RTCDataChannelState.RTCDataChannelOpen) {
      _laneOpened();
    }
    // Both lanes deliver to the same place.
    dc.onMessage = (RTCDataChannelMessage m) {
      if (m.isBinary) {
        onBinary?.call(m.binary);
      } else {
        _onText(m.text);
      }
    };
  }

  bool _opened = false;

  /// The small-message lane is open: connected. (Once: it can be reported
  /// both ways, by the notice and by the state at arrival.)
  void _laneOpened() {
    if (_opened || _closed) return;
    _opened = true;
    _connectTimeout?.cancel();
    status.value = LinkStatus.connected;
    _startPing();
  }

  /// Small JSON messages: {"t": "ping"} etc.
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
        if (theirs != null) {
          _updateOffset(rtt, theirs - (at + rtt ~/ 2));
        }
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

  static bool _open(RTCDataChannel? dc) =>
      dc?.state == RTCDataChannelState.RTCDataChannelOpen;

  bool get isOpen => _open(_ctl);

  /// The lane for songs: its own, or (older Ripple) the shared one.
  RTCDataChannel? get _fileLane => _open(_files) ? _files : _ctl;

  /// WebRTC closes a lane for good if one message is too big (256 KB),
  /// so never send anything near that: log it and drop it instead.
  static const _maxMessageBytes = 200 * 1024;

  /// Log line with the time, so the phones' logs can be lined up.
  static void _log(String text) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    debugPrint('Jam $t: $text');
  }

  void _send(Map<String, Object?> message, {bool files = false}) {
    final dc = files ? _fileLane : _ctl;
    if (!_open(dc)) return;
    final text = jsonEncode(message);
    if (text.length > 60000 && utf8.encode(text).length > _maxMessageBytes) {
      _log(
        'not sending a too-big "${message['t']}" message (${text.length} chars)',
      );
      return;
    }
    dc!.send(RTCDataChannelMessage(text));
  }

  /// For the sync engine. [files]: a message that describes a file (its
  /// pieces follow on the same lane, in order).
  void sendJson(Map<String, Object?> message, {bool files = false}) =>
      _send(message, files: files);

  /// Sends a piece of a file. Waits while too much is still queued, so the
  /// connection never floods (and the phones don't lose touch over it).
  /// The amount queued is asked from the phone itself: the copy that
  /// arrives by events can be behind.
  Future<bool> sendBinary(Uint8List bytes, {int maxQueued = 256 * 1024}) async {
    final dc = _fileLane;
    if (dc == null || !_open(dc)) return false;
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
        Duration(milliseconds: reconnecting.value ? 250 : 20),
      );
      if (!_open(dc) || _closed) return false;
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

  /// Hangs up. [endSession] also removes the session for both phones.
  Future<void> close({bool endSession = false}) async {
    _log('hanging up${endSession ? ' and ending the session' : ''}');
    _closed = true;
    _connectTimeout?.cancel();
    _graceTimer?.cancel();
    _ping?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    try {
      await _files?.close();
      await _ctl?.close();
      await _pc?.close();
    } catch (_) {}
    _files = null;
    _ctl = null;
    _pc = null;
    reconnecting.value = false;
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
