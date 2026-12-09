import 'package:just_audio/just_audio.dart';

import '../../../../shared/domain/entities/track.dart';

class PlayerState {
  final Track? currentTrack;
  final List<Track> currentQueue;
  final int currentIndex;
  final bool isPlaying;

  /// Snapshot of the engine position at the last state change.
  ///
  /// Live progress comes from `playerPositionProvider` / `playerProgressProvider`;
  /// this value only seeds progress widgets before the engine streams its
  /// first tick (for example a restored queue that is still paused). It is
  /// never updated by the 200 ms position stream.
  final Duration position;

  /// Snapshot of the media duration, see [position].
  final Duration duration;
  final LoopMode loopMode;
  final bool isShuffleEnabled;
  final String? errorMessage;

  PlayerState({
    this.currentTrack,
    this.currentQueue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.loopMode = LoopMode.off,
    this.isShuffleEnabled = false,
    this.errorMessage,
  });

  PlayerState copyWith({
    Track? currentTrack,
    List<Track>? currentQueue,
    int? currentIndex,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    LoopMode? loopMode,
    bool? isShuffleEnabled,
    String? errorMessage,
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
      errorMessage: errorMessage ?? this.errorMessage,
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
      errorMessage: null,
    );
  }
}
