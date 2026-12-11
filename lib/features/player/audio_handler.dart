import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../library/data/song.dart';

/// The heart of playback. audio_service runs it in a foreground service,
/// so music keeps playing with the screen off, and it powers the
/// notification, lock screen and headphone buttons.
class RippleAudioHandler extends BaseAudioHandler with SeekHandler {
  RippleAudioHandler() {
    _init();
  }

  final AudioPlayer player = AudioPlayer();

  Future<void> _init() async {
    // We're a music app: pause for calls, lower volume for navigation voices.
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    // Any change in the player → update the notification / lock screen.
    player.playbackEventStream.listen(
      (_) => _broadcastState(),
      onError: (Object e, StackTrace st) => _broadcastState(),
    );
    player.playingStream.listen((_) => _broadcastState());
    player.shuffleModeEnabledStream.listen((_) => _broadcastState());
    player.loopModeStream.listen((_) => _broadcastState());

    // When the player moves to another song, publish that song's details.
    player.currentIndexStream.listen((index) {
      final items = queue.value;
      if (index != null && index < items.length) mediaItem.add(items[index]);
    });
  }

  /// Play [songs] as the queue, starting at [index].
  Future<void> playSongs(List<Song> songs, int index) async {
    final items = songs.map(_toMediaItem).toList();
    queue.add(items);
    mediaItem.add(items[index]);
    await player.setAudioSources([
      for (final s in songs) AudioSource.uri(Uri.parse(s.uri)),
    ], initialIndex: index);
    player
        .play(); // not awaited: this Future only completes when playback stops
  }

  /// "Shuffle" button: start at a random song with shuffle on.
  Future<void> playShuffled(List<Song> songs) async {
    if (songs.isEmpty) return;
    await playSongs(songs, Random().nextInt(songs.length));
    await setShuffleMode(AudioServiceShuffleMode.all);
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() => player.seekToNext();

  @override
  Future<void> skipToPrevious() async {
    // Like every music app: past 3 seconds, "previous" restarts the song.
    if (player.position > const Duration(seconds: 3)) {
      await player.seek(Duration.zero);
    } else {
      await player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) =>
      player.seek(Duration.zero, index: index);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != AudioServiceShuffleMode.none;
    if (on) await player.shuffle();
    await player.setShuffleModeEnabled(on);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      player.setLoopMode(switch (repeatMode) {
        AudioServiceRepeatMode.none => LoopMode.off,
        AudioServiceRepeatMode.one => LoopMode.one,
        AudioServiceRepeatMode.all ||
        AudioServiceRepeatMode.group => LoopMode.all,
      });

  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop();
  }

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
        shuffleMode: player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }

  MediaItem _toMediaItem(Song s) => MediaItem(
    id: s.uri,
    title: s.title,
    artist: s.artist,
    album: s.album,
    duration: s.duration,
    extras: {'songId': s.id},
  );
}
