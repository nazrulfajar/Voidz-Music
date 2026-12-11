import '../../../../core/constants/enums.dart';
import '../../../../shared/domain/entities/track.dart';
import 'window_audio_port.dart';

/// Opaque handle for a playback source created by the adapter.
///
/// Presentation passes handles back to [PlaybackEngine] methods and never
/// inspects [source] (a just_audio AudioSource in production); creating a
/// source from a track (URL choice, proxy headers, media item) stays
/// inside the adapter.
class PlaybackSourceHandle {
  const PlaybackSourceHandle(this.source);

  /// Adapter-owned payload. Callers outside the adapter must not read it.
  final Object source;
}

/// Semantic snapshot of the player's current sequence position.
///
/// [currentSourceId] is the media-item id of the current source, or null
/// when there is no current source or its tag carries no media item.
class PlaybackSequenceSnapshot {
  const PlaybackSequenceSnapshot({
    required this.currentSourceId,
    required this.currentIndex,
    required this.length,
  });

  final String? currentSourceId;
  final int currentIndex;
  final int length;
}

/// Playback engine seam between presentation and the just_audio owner.
///
/// Semantic surface only: domain repeat modes, a sequence snapshot, and
/// opaque source handles. LoopMode and media-item translation happen in
/// the data adapter (AudioPlayerService), never in presentation.
/// One adapter (AudioPlayerService) is production; the in-memory fake in
/// tests is the second. The narrow WindowAudioPort surface (sequence
/// length/index, append resolved track) is inherited unchanged.
abstract class PlaybackEngine extends WindowAudioPort {
  // State observed by the controller / sleep timer.
  Duration get position;
  int? get currentIndex;
  bool get hasNext;
  bool get hasPrevious;
  Stream<bool> get playingStream;

  /// Repeat-mode changes as domain [RepeatMode]s (adapter translates).
  Stream<RepeatMode> get repeatModeStream;

  /// Playback events as void: presentation ignores values and only
  /// receives errors, forwarded unchanged from the engine stream.
  Stream<void> get playbackEventStream;

  /// Sequence position snapshots (adapter translates media-item tags).
  Stream<PlaybackSequenceSnapshot?> get sequenceSnapshotStream;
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

  // Source creation and playlist window. Sources are opaque handles;
  // the adapter derives the URI (local file vs stream), proxy headers,
  // and media item from the already-resolved [Track].
  PlaybackSourceHandle createAudioSourceForTrack(
    Track track, {
    Map<String, String>? headers,
  });
  Future<void> setAudioSource(PlaybackSourceHandle source);
  Future<void> startPlaylist(
    List<PlaybackSourceHandle> sources, {
    int initialIndex = 0,
  });
  Future<void> clearUpcoming();
  Future<void> moveInPlaylist(int oldIndex, int newIndex);
  Future<void> removeFromPlaylist(int index);
  Future<void> crossfadeToNext(int seconds);
  Future<void> crossfadeToPrevious(int seconds);
  Future<void> setRepeatMode(RepeatMode mode);
}
