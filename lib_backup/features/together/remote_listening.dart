import 'data/jam_engine.dart';
import 'jam_providers.dart';

/// You're listening along in someone else's Jam (a guest). Their queue is the
/// one that plays, so yours is replaced by theirs.
///
/// (Listen Together's partner isn't included for now: Listen Together keeps
/// its own, proven engine, without the shared queue.)
typedef RemoteListening = ({
  JamEngine? sync,
  String host, // their first name
  bool jam,
  bool connected,
});

RemoteListening? remoteListeningOf(JamSession? jam) {
  if (jam == null || jam.isHost) return null;
  final live =
      jam.status == JamStatus.waiting ||
      jam.status == JamStatus.connecting ||
      jam.status == JamStatus.connected;
  if (!live) return null;
  return (
    sync: jam.sync,
    host: jam.hostName.split(' ').first,
    jam: true,
    connected: jam.status == JamStatus.connected,
  );
}
