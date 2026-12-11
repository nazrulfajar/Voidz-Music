import 'package:just_audio/just_audio.dart';

import 'window_audio_port.dart';

/// Playback engine seam between presentation and the just_audio owner.
///
/// Contains only the surface presentation actually uses: transport,
/// playlist-window mutation, source creation for an already-resolved
/// track, and the engine streams/getters the controller observes.
/// Presentation depends on this port instead of the data-layer
/// AudioPlayerService implementation and never reaches through
/// '.player'. One adapter (AudioPlayerService) is production; the
/// in-memory fake in tests is the second. The narrow WindowAudioPort
/// surface (sequence length/index, append resolved track) is inherited
/// unchanged for the upcoming window.
abstract class PlaybackEngine extends WindowAudioPort {
  // State observed by the controller / sleep timer.
  Duration get position;
  int? get currentIndex;
  bool get hasNext;
  bool get hasPrevious;
  Stream<bool> get playingStream;
  Stream<PlayerState> get playerStateStream;
  Stream<PlaybackEvent> get playbackEventStream;
  Stream<LoopMode> get loopModeStream;
  Stream<SequenceState?> get sequenceStateStream;
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<void> get playbackCompletedStream;

  // Transport and session wiring.
  Future<void> init();
  void setAudioFocusCheck(bool Function() check);
  void enableAutoCrossfade(int Function() crossfadeSecondsProvider);
  Future<void> play();
  Future<void> pause();
  Future<void> pauseForSleepTimer();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> seekToNext();
  Future<void> seekToPrevious();
  Future<Duration?> setAudioSource(AudioSource source);

  // Playlist window and source creation.
  AudioSource createAudioSourceFromTrack(
    String url,
    dynamic track, {
    Map<String, String>? headers,
    bool isLocal = false,
  });
  Future<void> startPlaylist(
    List<AudioSource> sources, {
    int initialIndex = 0,
  });
  Future<void> clearUpcoming();
  Future<void> moveInPlaylist(int oldIndex, int newIndex);
  Future<void> removeFromPlaylist(int index);
  Future<void> crossfadeToNext(int seconds);
  Future<void> crossfadeToPrevious(int seconds);
  Future<void> setRepeatMode(LoopMode mode);
}
