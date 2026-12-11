import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:logger/logger.dart';

import '../../../../core/constants/enums.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../domain/audio/playback_engine.dart';
import '../../domain/queue/play_queue.dart';

/// Owns the engine-event lifecycle: the five engine subscriptions and
/// disposal, plus the event-translation decisions that are genuinely
/// stream-owned (playing/loop-mode forwarding, the repeat-one restart
/// guard, playback-error forwarding, and sequence-state track
/// selection).
///
/// The controller deliberately holds no Ref here either: it supplies
/// the callbacks and the per-event getters ([currentQueue],
/// [currentRepeatMode]) because restore/play replaces the [PlayQueue]
/// instance and the repeat mode lives in the published player state.
/// The controller remains the sole owner of PlayerState assignment,
/// the queue instance, history recording, queue-state/window sync,
/// save scheduling, resolve-next, session generation, and audio
/// application; [onTrackChanged] is where it runs that sequence.
///
/// Subscribing happens in the constructor, mirroring the controller's
/// construction-time wiring; [dispose] cancels every subscription so
/// no event reaches a callback afterwards.
class PlaybackStreamCoordinator {
  PlaybackStreamCoordinator({
    required PlaybackEngine audio,
    required void Function(bool playing) onPlaying,
    required void Function(RepeatMode mode) onRepeatMode,
    required RepeatMode Function() currentRepeatMode,
    required void Function(Object error) onPlaybackError,
    required PlayQueue Function() currentQueue,
    required Future<void> Function(Track track) onTrackChanged,
    Logger? logger,
  })  : _audio = audio,
        _onPlaying = onPlaying,
        _onRepeatMode = onRepeatMode,
        _currentRepeatMode = currentRepeatMode,
        _onPlaybackError = onPlaybackError,
        _currentQueue = currentQueue,
        _onTrackChanged = onTrackChanged,
        _log = logger ?? Logger() {
    _subscribe();
  }

  final PlaybackEngine _audio;
  final void Function(bool) _onPlaying;
  final void Function(RepeatMode) _onRepeatMode;
  final RepeatMode Function() _currentRepeatMode;
  final void Function(Object) _onPlaybackError;
  final PlayQueue Function() _currentQueue;
  final Future<void> Function(Track) _onTrackChanged;
  final Logger _log;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// Exact name-based mapping between the engine loop mode and the
  /// domain repeat mode; an unknown name falls back to off.
  static RepeatMode _repeatFromLoop(LoopMode mode) {
    return RepeatMode.values.firstWhere(
      (value) => value.name == mode.name,
      orElse: () => RepeatMode.off,
    );
  }

  void _subscribe() {
    _subscriptions.add(_audio.playingStream.listen(_onPlaying));

    _subscriptions.add(_audio.playerStateStream.listen((playerState) {
      // Loop one is normally handled by the engine's own loop mode;
      // only a completed event at position zero restarts manually.
      // Loop off completed stays paused, with no seek0+play.
      if (playerState.processingState == ProcessingState.completed &&
          _currentRepeatMode() == RepeatMode.one &&
          _audio.position == Duration.zero) {
        _audio.seek(Duration.zero);
        _audio.play();
      }
    }));

    _subscriptions.add(_audio.playbackEventStream.listen((event) {},
        onError: (Object e, StackTrace stackTrace) {
      _onPlaybackError(e);
    }));

    _subscriptions.add(_audio.loopModeStream.listen((mode) {
      _onRepeatMode(_repeatFromLoop(mode));
    }));

    // We manage shuffle manually: the queue owns shuffle state.
    _subscriptions.add(_audio.sequenceStateStream.listen((sequenceState) async {
      if (sequenceState == null) return;
      final currentSource = sequenceState.currentSource;
      if (currentSource == null) return;

      final tag = currentSource.tag;
      if (tag is MediaItem) {
        final queue = _currentQueue();
        final sourceId = tag.id;
        final index = queue.indexOfSourceId(sourceId);

        if (index != -1 && index != queue.currentIndex) {
          _log.d(
              'DEBUG: sequenceStateStream - changing index from ${queue.currentIndex} to $index (sourceId: $sourceId)');
          queue.select(index);
          final newTrack = queue.currentTrack;
          if (newTrack != null) {
            await _onTrackChanged(newTrack);
          }
        }
      }
    }));
  }

  /// Cancels every engine subscription. Safe to call more than once.
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
  }
}
