import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:just_audio/just_audio.dart';

import '../../core/database/app_database.dart';
import '../library/data/song.dart';
import '../library/data/artwork_source.dart';

/// Offers something else when a song is tapped (see
/// [RippleAudioHandler.interceptPlay]). true = handled, don't play.
typedef PlayIntercept = bool Function(
  List<Song> songs, {
  required bool whole,
  required bool shuffled,
});

/// The heart of playback. audio_service runs it in a foreground service,
/// so music keeps playing with the screen off, and it powers the
/// notification, lock screen and headphone buttons.
class RippleAudioHandler extends BaseAudioHandler with SeekHandler {
  RippleAudioHandler(this.db) {
    _init();
  }

  final AppDatabase db;
  // No audio effects inside the player: they broke loading. The equalizer
  // attaches to the player's sound from the Android side instead (see
  // equalizer.dart and MainActivity.kt).
  final AudioPlayer player = AudioPlayer();

  /// Files at least this long remember where you stopped.
  static const longFile = Duration(minutes: 20);

  Timer? _saveTimer;
  // The song _onSongChanged last handled. The player repeats events
  // (after seeks, queue edits), so we only react when the song changes.
  String? _handledItemId;

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _watchPhone(session);

    player.playbackEventStream.listen(
      (_) => _broadcastState(),
      onError: (Object e, StackTrace st) => _broadcastState(),
    );
    player.playingStream.listen((playing) {
      _broadcastState();
      if (!playing) _saveProgress(); // save immediately when paused
    });
    player.shuffleModeEnabledStream.listen((_) => _broadcastState());
    player.loopModeStream.listen((_) => _broadcastState());
    player.currentIndexStream.listen(_onSongChanged);

    // While playing, save progress every 5 seconds.
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (player.playing) _saveProgress();
    });
  }

  // ---------------- Loading songs ----------------

  /// A song for the player. MP3s only carry a rough map for jumping around
  /// (about 100 steps), so by default a seek lands up to a second away from
  /// where the player says it is: two phones "in sync" were not. This builds
  /// an exact map while reading. Not for long files, where a far jump would
  /// have to read everything before it. (Other formats are exact already.)
  static AudioSource _source(Uri uri, Duration? length) {
    final exact = length != null && length < longFile;
    return ProgressiveAudioSource(
      uri,
      options: exact
          ? const ProgressiveAudioSourceOptions(
              androidExtractorOptions: AndroidExtractorOptions(
                mp3Flags: AndroidExtractorOptions.flagMp3EnableIndexSeeking,
              ),
            )
          : null,
    );
  }

  /// Play [songs] as the queue, starting at [index].
  /// Jam guest: tapping a song (or Play / Shuffle on a list) offers to add
  /// it to the Jam instead of playing it here, which would take this phone
  /// out of sync. [songs] are the songs to add, in order. true = handled.
  PlayIntercept? interceptPlay;

  /// [whole]: the list's Play button (all of it), not a tap on one song.
  Future<void> playSongs(
    List<Song> songs,
    int index, {
    bool whole = false,
  }) async {
    if (songs.isEmpty) return;
    final intercept = interceptPlay;
    if (intercept != null &&
        intercept(
          whole ? songs : [songs[index]],
          whole: whole,
          shuffled: false,
        )) {
      return;
    }
    await _load(songs, index, Duration.zero);
    player.play(); // not awaited: completes only when playback stops
  }

  /// "Shuffle" button: start at a random song with shuffle on.
  Future<void> playShuffled(List<Song> songs) async {
    if (songs.isEmpty) return;
    final intercept = interceptPlay;
    if (intercept != null &&
        intercept([...songs]..shuffle(), whole: true, shuffled: true)) {
      return;
    }
    await playSongs(songs, Random().nextInt(songs.length));
    await setShuffleMode(AudioServiceShuffleMode.all);
  }

  /// Put back the queue from last time (paused), if nothing is loaded yet.
  Future<void> restoreLastSession(List<Song> library) async {
    if (mediaItem.value != null) return;
    final raw = await db.readValue('last.queue');
    if (raw == null) return;

    final byId = {for (final s in library) s.id: s};
    // (Songs a Jam guest sent aren't saved: their files are temporary.)
    final ids = (jsonDecode(raw) as List).whereType<int>();
    final songs = [for (final id in ids) ?byId[id]];
    if (songs.isEmpty) return;

    final index = (int.tryParse(await db.readValue('last.index') ?? '') ?? 0)
        .clamp(0, songs.length - 1);
    final position = Duration(
      milliseconds:
          int.tryParse(await db.readValue('last.position') ?? '') ?? 0,
    );
    await _load(songs, index, position);
  }

  Future<void> _load(List<Song> songs, int index, Duration position) async {
    final items = songs.map(_toMediaItem).toList();

    // A long file starting from zero? Start where we stopped last time.
    var start = position;
    final first = songs[index];
    if (start == Duration.zero && first.duration >= longFile) {
      start = await db.resumePositionFor(first.id) ?? Duration.zero;
    }

    // Mark this song as handled, so _onSongChanged doesn't seek again.
    _handledItemId = items[index].id;

    queue.add(items);
    mediaItem.add(items[index]);
    unawaited(_attachArt(items[index]));
    await db.writeValue(
      'last.queue',
      jsonEncode([for (final s in songs) s.id]),
    );
    await db.writeValue('last.index', '$index');
    await player.setAudioSources(
      [for (final s in songs) _source(Uri.parse(s.uri), s.duration)],
      initialIndex: index,
      initialPosition: start,
      shuffleOrder: _order = _NextShuffleOrder(),
    );
  }

  /// Listen Together, on the partner's phone: play a song that was sent
  /// over. It's a temporary file, so it's not saved as "last session".
  Future<void> loadRemote({
    required String path,
    required String title,
    required String artist,
    required Duration duration,
    Uri? artUri,
  }) async {
    final item = MediaItem(
      id: Uri.file(path).toString(),
      title: title,
      artist: artist,
      duration: duration,
      artUri: artUri,
      extras: const {'remote': true},
    );
    rememberOwnQueue(); // the first shared song replaces your own queue
    _handledItemId = item.id;
    queue.add([item]);
    mediaItem.add(item);
    await player.setAudioSources(
      [_source(Uri.file(path), duration)],
      initialIndex: 0,
      shuffleOrder: _order = _NextShuffleOrder(),
    );
  }

  // ---------------- Your own music, around a session ----------------

  /// Leaves the session or Jam that's running (set by whichever it is).
  Future<void> Function()? endSession;

  /// Ripple was swiped away from the recent apps. Many phones stop it right
  /// after, so say goodbye now: else the others wait for a phone that isn't
  /// there any more.
  @override
  Future<void> onTaskRemoved() async {
    await endSession?.call();
    await super.onTaskRemoved();
  }

  /// Playing on several phones: start the way that keeps them together best.
  /// Started from a pause, the sound can end up a little away from where the
  /// player says it is, differently on each phone. After a seek WHILE it
  /// plays, it's right. So: play without sound for a blink, seek to
  /// [where], sound on. ([where] null = don't jump.)
  Future<void> startClean(Duration? Function() where) async {
    final turn = ++_cleanTurn;
    final full = _fullVolume ??= player.volume;
    try {
      await player.setVolume(0);
      unawaited(player.play()); // completes only when playback stops
      // The play itself reaches Android a moment later.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (turn == _cleanTurn && player.playing) {
        final at = where();
        if (at != null) {
          await player.seek(at).timeout(const Duration(seconds: 1));
        }
      }
    } catch (_) {
      // Then it simply plays on from where it is.
    } finally {
      // (A newer start is under way: that one turns the sound on.)
      if (turn == _cleanTurn) {
        _fullVolume = null;
        await player.setVolume(full);
      }
    }
  }

  int _cleanTurn = 0;
  double? _fullVolume; // while it's silent: the volume to go back to

  /// Host: a new song was held until everyone had it; start it now, from
  /// its very beginning (it was audible for a moment before it was held).
  Future<void> playHeld() {
    final at = player.position;
    final from = at < const Duration(milliseconds: 1500) ? Duration.zero : at;
    return startClean(() => from);
  }

  /// What this phone was playing before it joined someone else's session
  /// (Listen Together as the partner, or a Jam as a guest).
  ({List<int> ids, int index, Duration position})? _own;

  /// Joining someone else's session: remember your own queue, so leaving
  /// brings it back. (Kept from the first join; a rejoin doesn't replace it.)
  void rememberOwnQueue() {
    if (_own != null) return;
    final items = queue.value;
    final current = player.currentIndex ?? 0;
    final ids = <int>[];
    var index = 0;
    for (var i = 0; i < items.length; i++) {
      final id = items[i].extras?['songId'];
      if (id is! int) continue;
      if (i < current) index++;
      ids.add(id);
    }
    final onOwnSong =
        current < items.length && items[current].extras?['songId'] is int;
    _own = (
      ids: ids,
      index: index,
      position: onOwnSong ? player.position : Duration.zero,
    );
  }

  /// Left the session: your own queue comes back (paused, where you were).
  /// Without one, the shared song is cleared, so nothing from the session
  /// stays loaded.
  Future<void> restoreOwnQueue(Map<int, Song> byId) async {
    final own = _own;
    _own = null;
    // A song a session's host sent (not a Jam host's guest songs).
    final extras = mediaItem.value?.extras;
    final onShared = extras?['remote'] == true && extras?['jamPath'] == null;
    if (own == null && !onShared) return;
    await player.pause();
    final songs = [for (final id in own?.ids ?? const <int>[]) ?byId[id]];
    if (songs.isEmpty) {
      await player.stop();
      _handledItemId = null;
      queue.add(const []);
      mediaItem.add(null);
      return;
    }
    await _load(songs, own!.index.clamp(0, songs.length - 1), own.position);
  }

  // ---------------- Remembering ----------------

  Future<void> _onSongChanged(int? index) async {
    final items = queue.value;
    if (index == null || index >= items.length) return;
    final item = items[index];

    // Same song as before (a seek, a reorder…)? Nothing to do.
    if (item.id == _handledItemId) return;
    _handledItemId = item.id;

    mediaItem.add(item);
    unawaited(_attachArt(item));
    await db.writeValue('last.index', '$index');

    // Moved onto a long file by itself (next / previous / auto-advance)?
    final id = item.extras?['songId'] as int?;
    final duration = item.duration;
    if (id == null || duration == null || duration < longFile) return;

    final saved = await db.resumePositionFor(id);
    // Still the same song after the database read?
    final stillHere = mediaItem.value?.id == item.id;
    if (saved != null && saved > const Duration(seconds: 5) && stillHere) {
      await player.seek(saved);
    }
  }

  Future<void> _saveProgress() async {
    final item = mediaItem.value;
    if (item == null) return;
    if (item.extras?['remote'] == true) return; // a song sent by the partner
    final position = player.position;
    await db.writeValue('last.position', '${position.inMilliseconds}');

    final id = item.extras?['songId'] as int?;
    final duration = player.duration ?? item.duration;
    if (id == null || duration == null || duration < longFile) return;

    // Within the last 30 seconds counts as finished.
    if (duration - position < const Duration(seconds: 30)) {
      await db.clearResumePosition(id);
    } else if (position > const Duration(seconds: 5)) {
      await db.saveResumePosition(id, position);
    }
  }

  /// Give the notification / lock screen the song's cover (if it has one).
  Future<void> _attachArt(MediaItem item) async {
    final id = item.extras?['songId'] as int?;
    if (id == null) return;
    final uri = await ArtworkSource.fileFor(id);
    // Still the same song? (You may have skipped while it loaded.)
    if (uri != null && mediaItem.value?.id == item.id) {
      mediaItem.add(item.copyWith(artUri: uri));
    }
  }

  // ---------------- Queue editing ----------------

  /// Songs that play after the current one, in real play order.
  /// `index` is the song's position in [queue].
  List<({int index, MediaItem item})> upNext() {
    final items = queue.value;
    final current = player.currentIndex;
    if (current == null) return const [];

    // Shuffle off: play order is simply our queue order, which we always
    // keep up to date ourselves. Shuffle on: ask the player for its order.
    final order = player.shuffleModeEnabled
        ? player.effectiveIndices
        : [for (var i = 0; i < items.length; i++) i];

    final pos = order.indexOf(current);
    if (pos < 0) return const [];
    return [
      for (final i in order.skip(pos + 1))
        if (i < items.length) (index: i, item: items[i]),
    ];
  }

  Future<void> removeFromQueue(int index) async {
    if (index == player.currentIndex) return; // never remove the playing song
    queue.add([...queue.value]..removeAt(index));
    await player.removeAudioSourceAt(index);
    await _saveQueue();
  }

  /// Host, when a session ends: take the songs others SENT (temporary
  /// files) out of Up Next and delete them. The song playing right now is
  /// left alone, so nothing stops; it goes with the next session's clean-up.
  /// Returns how many were removed.
  Future<int> removeSentSongs() async {
    final current = player.currentIndex;
    final items = queue.value;
    var removed = 0;
    for (var i = items.length - 1; i >= 0; i--) {
      final path = items[i].extras?['jamPath'];
      if (path is! String || i == current) continue;
      queue.add([...queue.value]..removeAt(i));
      await player.removeAudioSourceAt(i);
      removed++;
      // The file and its cover (same name, .jpg).
      for (final f in [
        File(path),
        File(path.replaceAll(RegExp(r'\.[^./]+$'), '.jpg')),
      ]) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
    if (removed > 0) await _saveQueue();
    return removed;
  }

  /// Files of sent songs still in the queue (kept by clean-ups).
  Set<String> sentSongPaths() => {
    for (final item in queue.value)
      if (item.extras?['jamPath'] is String) item.extras!['jamPath'] as String,
  };

  Future<void> moveInQueue(int from, int to) async {
    if (from == to) return;
    final items = [...queue.value];
    final moved = items.removeAt(from);
    items.insert(to, moved);
    queue.add(items);

    // Remove + insert instead of moveAudioSource: these have clear,
    // list-like index rules, so the player always matches our list.
    await player.removeAudioSourceAt(from);
    await player.insertAudioSource(
      to,
      _source(Uri.parse(moved.id), moved.duration),
    );
    await _saveQueue();
  }

  /// "Clear Up Next": keep only the song that's playing.
  Future<void> clearUpNext() async {
    final current = player.currentIndex;
    final items = queue.value;
    if (current == null || items.length <= 1) return;
    queue.add([items[current]]);
    if (current + 1 < items.length) {
      await player.removeAudioSourceRange(current + 1, items.length);
    }
    if (current > 0) await player.removeAudioSourceRange(0, current);
    await _saveQueue();
  }

  /// Library song ids in play order, starting with the one playing.
  List<int> playOrderSongIds() {
    final current = player.currentIndex;
    final items = queue.value;
    if (current == null || current >= items.length) return const [];
    return [
      for (final m in [items[current], for (final e in upNext()) e.item])
        if (m.extras?['songId'] case final int id) id,
    ];
  }

  Future<void> _saveQueue() async {
    await db.writeValue(
      'last.queue',
      jsonEncode([
        for (final m in queue.value)
          if (m.extras?['songId'] case final int id) id,
      ]),
    );
    // Index among the saved (library) songs only.
    final current = player.currentIndex ?? 0;
    var index = 0;
    for (var i = 0; i < current && i < queue.value.length; i++) {
      if (queue.value[i].extras?['songId'] is int) index++;
    }
    await db.writeValue('last.index', '$index');
  }

  /// Insert right after the current song.
  Future<void> playNext(Song song) async {
    final current = player.currentIndex;
    if (queue.value.isEmpty || current == null) return playSongs([song], 0);
    final at = current + 1;
    queue.add([...queue.value]..insert(at, _toMediaItem(song)));
    // Next in the shuffled order too, when shuffle is on.
    _order.after = current;
    await player.insertAudioSource(
      at,
      _source(Uri.parse(song.uri), song.duration),
    );
    await _saveQueue();
  }

  /// Several at once, right after the current song and in this order.
  Future<void> playAllNext(List<Song> songs) async {
    if (songs.isEmpty) return;
    final current = player.currentIndex;
    if (queue.value.isEmpty || current == null) return playSongs(songs, 0);
    final at = current + 1;
    queue.add(
      [...queue.value]..insertAll(at, [for (final s in songs) _toMediaItem(s)]),
    );
    _order.after = current; // also with shuffle on
    await player.insertAudioSources(at, [
      for (final s in songs) _source(Uri.parse(s.uri), s.duration),
    ]);
    await _saveQueue();
  }

  /// Several at once, at the end of the queue.
  Future<void> addAllToQueue(List<Song> songs) async {
    if (songs.isEmpty) return;
    if (queue.value.isEmpty || player.currentIndex == null) {
      return playSongs(songs, 0);
    }
    queue.add([...queue.value, for (final s in songs) _toMediaItem(s)]);
    await player.addAudioSources([
      for (final s in songs) _source(Uri.parse(s.uri), s.duration),
    ]);
    await _saveQueue();
  }

  /// The play order used when shuffle is on (kept so a new song can be
  /// placed right after a given one in it).
  _NextShuffleOrder _order = _NextShuffleOrder();

  /// Where a Jam guest's song goes: right after the current song, behind
  /// any other guests' songs already waiting there (first added, first
  /// played). Goes by the order songs really play in, so it's next with
  /// shuffle on too. [at]: its place in the queue; [after]: the song it
  /// plays after.
  ({int at, int after}) _guestSlot() {
    final items = queue.value;
    final current = player.currentIndex ?? -1;
    if (current < 0 || current >= items.length) {
      return (at: items.length, after: items.length - 1);
    }
    final order = player.shuffleModeEnabled
        ? player.effectiveIndices
        : [for (var i = 0; i < items.length; i++) i];
    var pos = order.indexOf(current);
    if (pos < 0) return (at: current + 1, after: current);
    var after = current;
    while (pos + 1 < order.length) {
      final i = order[pos + 1];
      if (i >= items.length || items[i].extras?['addedByUid'] is! String) {
        break;
      }
      pos++;
      after = i;
    }
    return (at: after + 1, after: after);
  }

  /// Jam host: a song a guest sent (a temporary file). [next]: play it
  /// after the current song (else at the end of the queue). With nothing
  /// playing, it starts right away.
  Future<void> addJamFile({
    required String path,
    required String title,
    required String artist,
    required Duration duration,
    Uri? artUri,
    String? addedBy,
    String? addedByUid,
    bool next = false,
  }) async {
    final item = MediaItem(
      id: Uri.file(path).toString(),
      title: title,
      artist: artist,
      duration: duration,
      artUri: artUri,
      extras: {
        'remote': true,
        'jamPath': path,
        'addedBy': ?addedBy,
        'addedByUid': ?addedByUid,
      },
    );
    if (queue.value.isEmpty || player.currentIndex == null) {
      _handledItemId = item.id;
      queue.add([item]);
      mediaItem.add(item);
      await player.setAudioSources(
        [_source(Uri.file(path), duration)],
        initialIndex: 0,
        shuffleOrder: _order = _NextShuffleOrder(),
      );
      player.play(); // not awaited: completes only when playback stops
      return;
    }
    if (next) {
      final (:at, :after) = _guestSlot();
      queue.add([...queue.value]..insert(at, item));
      _order.after = after;
      await player.insertAudioSource(at, _source(Uri.file(path), duration));
    } else {
      queue.add([...queue.value, item]);
      await player.addAudioSource(_source(Uri.file(path), duration));
    }
    await _saveQueue();
  }

  /// Add to the end of the queue. [addedBy]: a partner / Jam guest who
  /// added it (shown in their shared Up Next).
  Future<void> addToQueue(
    Song song, {
    String? addedBy,
    String? addedByUid,
    bool next = false, // Jam guest's song: after the current one
  }) async {
    final item = _toMediaItem(song, addedBy: addedBy, addedByUid: addedByUid);
    if (queue.value.isEmpty || player.currentIndex == null) {
      // Nothing loaded: start with this song (and keep its "added by").
      await _load([song], 0, Duration.zero);
      queue.add([item]);
      mediaItem.add(item);
      player.play(); // not awaited: completes only when playback stops
      return;
    }
    if (next) {
      final (:at, :after) = _guestSlot();
      queue.add([...queue.value]..insert(at, item));
      _order.after = after;
      await player.insertAudioSource(
        at,
        _source(Uri.parse(song.uri), song.duration),
      );
    } else {
      queue.add([...queue.value, item]);
      await player.addAudioSource(_source(Uri.parse(song.uri), song.duration));
    }
    await _saveQueue();
  }

  // ---------------- Controls ----------------

  /// Listen Together, on the partner's phone: when set, play / pause /
  /// seek / next / previous go to the host phone instead of happening here
  /// (from the app, the notification, headphones…). The host's music then
  /// comes back in sync. Returns false when it couldn't send: act locally.
  bool Function(String action, Duration? position)? get remote => _remote;
  bool Function(String action, Duration? position)? _remote;
  set remote(bool Function(String action, Duration? position)? to) {
    _remote = to;
    if (to == null) _stoppedHere(false); // left: nothing to follow any more
  }

  /// Listening along with someone else's phone (Listen Together's partner,
  /// a Jam guest), but the music was stopped on THIS phone: headphones
  /// unplugged, a call, another app playing, or pause pressed when the host
  /// keeps the controls. It stays quiet here, instead of the host's next
  /// "I'm playing" starting it again (out loud, a moment after you pulled
  /// out your headphones). Play brings it back in, where the host is by
  /// then; after a call that happens by itself.
  final stoppedHere = ValueNotifier<bool>(false);
  bool _byCall = false;

  bool get _following {
    final extras = mediaItem.value?.extras;
    return _remote != null &&
        extras?['remote'] == true &&
        extras?['jamPath'] == null;
  }

  void _stoppedHere(bool stopped, {bool byCall = false}) {
    if (stopped == stoppedHere.value) return;
    if (stopped && !_following) return;
    _byCall = byCall;
    stoppedHere.value = stopped;
  }

  void _watchPhone(AudioSession session) {
    session.becomingNoisyEventStream.listen((_) => _stoppedHere(true));
    session.interruptionEventStream.listen((e) {
      if (e.type == AudioInterruptionType.duck) return; // only quieter
      if (e.begin) {
        _stoppedHere(true, byCall: e.type == AudioInterruptionType.pause);
      } else if (_byCall && e.type == AudioInterruptionType.pause) {
        _stoppedHere(false); // the call is over
      }
    });
  }

  bool _forward(String action, [Duration? position]) =>
      remote?.call(action, position) ?? false;

  /// Listen Together host: told when play or pause is pressed (in the app,
  /// the notification, headphones, or by the partner's buttons).
  void Function(bool play)? onPlayPause;

  @override
  Future<void> play() async {
    _stoppedHere(false); // (back in, if it was stopped on this phone)
    if (_forward('play')) return;
    final hosting = onPlayPause != null;
    onPlayPause?.call(true);
    if (hosting &&
        !player.playing &&
        player.processingState == ProcessingState.ready) {
      final from = player.position;
      await startClean(() => from);
      return;
    }
    await player.play();
  }

  @override
  Future<void> pause() async {
    if (_forward('pause')) return;
    _stoppedHere(true); // listening along: only this phone, until play
    onPlayPause?.call(false);
    await player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_forward('seek', position)) return;
    await player.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    if (_forward('next')) return;
    await player.seekToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    if (_forward('previous')) return;
    if (player.position > const Duration(seconds: 3)) {
      await player.seek(Duration.zero);
    } else {
      await player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) =>
      player.seek(Duration.zero, index: index);

  /// Listen Together partner: the host's shuffle and repeat, shown on the
  /// buttons instead of this phone's own (null = show your own).
  ({bool shuffle, AudioServiceRepeatMode repeat})? _hostModes;
  void setHostModes(({bool shuffle, AudioServiceRepeatMode repeat})? modes) {
    if (modes == _hostModes) return;
    _hostModes = modes;
    _broadcastState();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != AudioServiceShuffleMode.none;
    if (_forward(on ? 'shuffleOn' : 'shuffleOff')) return;
    // No player.shuffle() here: on Android it changes the order Next/Prev
    // use but not the one the player follows when a song ends, so the two
    // drifted apart. Each queue already gets its own random order when it's
    // loaded, and Android keeps that one in step with ours.
    await player.setShuffleModeEnabled(on);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    if (_forward('repeat_${repeatMode.name}')) return;
    await player.setLoopMode(switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => LoopMode.all,
    });
  }

  @override
  Future<void> stop() async {
    await _saveProgress();
    _saveTimer?.cancel();
    await player.stop();
    await super.stop();
  }

  // ---------------- Notification state ----------------

  void _broadcastState() {
    final playing = player.playing;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: player.currentIndex,
        shuffleMode: (_hostModes?.shuffle ?? player.shuffleModeEnabled)
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode:
            _hostModes?.repeat ??
            switch (player.loopMode) {
              LoopMode.off => AudioServiceRepeatMode.none,
              LoopMode.one => AudioServiceRepeatMode.one,
              LoopMode.all => AudioServiceRepeatMode.all,
            },
      ),
    );
  }

  MediaItem _toMediaItem(Song s, {String? addedBy, String? addedByUid}) =>
      MediaItem(
        id: s.uri,
        title: s.title,
        artist: s.artist,
        album: s.album,
        duration: s.duration,
        extras: {
          'songId': s.id,
          'addedBy': ?addedBy,
          'addedByUid': ?addedByUid,
        },
      );
}

/// just_audio's shuffle order, except that a song added with [after] set
/// goes right after that song in the shuffled order (instead of at a random
/// spot), so "play next" means next with shuffle on as well.
class _NextShuffleOrder extends DefaultShuffleOrder {
  /// Queue index of the song the next insert should follow. Used once.
  int? after;

  @override
  void insert(int index, int count) {
    final a = after;
    after = null;
    if (a == null || a < 0 || indices.isEmpty) {
      super.insert(index, count);
      return;
    }
    // The song to follow moves up if it sits at or after the insert point.
    final anchor = a >= index ? a + count : a;
    for (var i = 0; i < indices.length; i++) {
      if (indices[i] >= index) indices[i] += count;
    }
    final pos = indices.indexOf(anchor);
    indices.insertAll(
      pos < 0 ? indices.length : pos + 1,
      List.generate(count, (i) => index + i),
    );
  }
}
