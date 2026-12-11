import '../../core/constants/enums.dart';
import '../../core/errors/failures.dart';
import '../domain/entities/track.dart';

class PlayerState {
  final Track? currentTrack;
  final List<Track> currentQueue;
  final int currentIndex;
  final bool isPlaying;

  /// Snapshot of the engine position at the last state change.
  ///
  /// Live progress comes from the progress provider (the player feature's
  /// `playerProgressProvider`, exposed across features as
  /// `playbackProgressProvider`); this value only seeds progress
  /// widgets before the engine streams its first tick (for example a
  /// restored queue that is still paused). It is never updated by the
  /// 200 ms position stream.
  final Duration position;

  /// Snapshot of the media duration, see [position].
  final Duration duration;
  final RepeatMode loopMode;
  final bool isShuffleEnabled;

  /// Typed failure behind the error surface; the UI maps it to localized copy.
  final Failure? error;

  /// Raw message kept for diagnostics and legacy readers.
  ///
  /// Widgets must render localized copy from [error], never this string.
  String? get errorMessage => error?.message;

  PlayerState({
    this.currentTrack,
    this.currentQueue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.loopMode = RepeatMode.off,
    this.isShuffleEnabled = false,
    this.error,
  });

  PlayerState copyWith({
    Track? currentTrack,
    List<Track>? currentQueue,
    int? currentIndex,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    RepeatMode? loopMode,
    bool? isShuffleEnabled,
    Failure? error,
  }) {
    return PlayerState(
      currentTrack: currentTrack ?? this.currentTrack,
      currentQueue: currentQueue ?? this.currentQueue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      loopMode: loopMode ?? this.loopMode,
      isShuffleEnabled: isShuffleEnabled ?? this.isShuffleEnabled,
      error: error ?? this.error,
    );
  }

  PlayerState clearError() {
    return PlayerState(
      currentTrack: currentTrack,
      currentQueue: currentQueue,
      currentIndex: currentIndex,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      loopMode: loopMode,
      isShuffleEnabled: isShuffleEnabled,
    );
  }
}

/// Position and duration of the current playback, as rendered by progress
/// widgets. Canonical value for the shared playback seam; the player
/// feature's progress provider file re-exports this same type.
class PlayerProgress {
  const PlayerProgress({required this.position, required this.duration});

  final Duration position;
  final Duration duration;
}
