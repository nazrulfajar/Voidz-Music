import 'package:logger/logger.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/errors/failures.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../domain/audio/window_audio_port.dart';
import '../../domain/queue/play_queue.dart';
import 'auto_queue_appender.dart';

/// Owns the upcoming window: the anchor between queue and player
/// sequence, the resolve-and-append-next loop, and the up-next
/// auto-fetch lifecycle.
///
/// The controller keeps session ownership (`sessionIdOf`/`isStale`/
/// `isDisposed` are passed per call because restore replaces the
/// `PlayQueue` instance) and the resolve I/O adapter; this module
/// receives the current queue per call and reports back only through
/// the observer callbacks: queue publish ([onQueueChanged]), cache
/// targets ([onCacheTargets]), and the typed resolve failure
/// ([onResolveFailure]).
///
/// [resetSession] jointly clears the resolving/fetching flags, the
/// retrigger mark, and the consecutive-failure counter, mirroring the
/// controller session reset. The anchor is not part of a session
/// reset: callers re-sync or clear it explicitly, as before.
class UpcomingWindow {
  UpcomingWindow({
    required WindowAudioPort audio,
    required AutoQueueAppender autoQueueAppender,
    required Future<Track?> Function(Track track) resolveTrack,
    required Map<String, String>? Function(String sourceId) headersFor,
    required void Function() onQueueChanged,
    required void Function() onCacheTargets,
    required void Function(Failure failure) onResolveFailure,
    Logger? logger,
    Future<void> Function(Duration duration)? delay,
  })  : _audio = audio,
        _autoQueueAppender = autoQueueAppender,
        _resolveTrack = resolveTrack,
        _headersFor = headersFor,
        _onQueueChanged = onQueueChanged,
        _onCacheTargets = onCacheTargets,
        _onResolveFailure = onResolveFailure,
        _log = logger ?? Logger(),
        _delay = delay ?? Future.delayed;

  final WindowAudioPort _audio;
  final AutoQueueAppender _autoQueueAppender;
  final Future<Track?> Function(Track) _resolveTrack;
  final Map<String, String>? Function(String) _headersFor;
  final void Function() _onQueueChanged;
  final void Function() _onCacheTargets;
  final void Function(Failure) _onResolveFailure;
  final Logger _log;
  final Future<void> Function(Duration) _delay;

  int _windowStartQueueIndex = 0;
  bool _isResolvingNext = false;
  bool _isFetchingUpNext = false;
  bool _needsResolve = false;
  int _consecutiveResolveFailures = 0;

  /// Queue index of player sequence position 0. May go negative when the
  /// player still holds a previous track that is no longer before the
  /// current queue index (e.g. after shuffle ON); callers must not
  /// clamp it.
  int get windowStartQueueIndex => _windowStartQueueIndex;

  /// Clears the anchor (no player window maps into the queue).
  void resetAnchor() => _windowStartQueueIndex = 0;

  /// Anchors sequence position 0 at the queue's current entry, used
  /// after a fresh single-source playlist starts at the current track.
  void anchorAtCurrent(PlayQueue queue) =>
      _windowStartQueueIndex = queue.currentIndex;

  /// Jointly resets the in-flight flags, the retrigger mark, and the
  /// consecutive-failure counter for a new playback session.
  void resetSession() {
    _isResolvingNext = false;
    _isFetchingUpNext = false;
    _needsResolve = false;
    _consecutiveResolveFailures = 0;
  }

  /// Re-anchors the window: sequence position 0 maps to
  /// `queue.currentIndex - playerIndex`.
  void syncAnchor(PlayQueue queue) {
    if (queue.currentIndex < 0) {
      _windowStartQueueIndex = 0;
      return;
    }
    final playerIndex = _audio.sequenceIndex;
    // Anchor can be negative when the player still holds a previous track
    // that is no longer before current in the queue (e.g. after shuffle ON).
    _windowStartQueueIndex = queue.currentIndex - playerIndex;
  }

  /// Keeps exactly 2 tracks ahead of the playing source resolved and
  /// appended, re-resolving after each append until the window is full,
  /// the queue ends (auto-fetch may grow it), or the failure cap hits.
  ///
  /// A call while a loop is already running only marks [_needsResolve]
  /// so the running loop takes another pass; the session is re-read on
  /// every outer pass and every await is fenced with [isStale].
  Future<void> resolveAndAppendNext({
    required PlayQueue queue,
    required int Function() sessionIdOf,
    required bool Function(int sessionId) isStale,
    required bool Function() isDisposed,
  }) async {
    if (isDisposed()) return;
    if (queue.currentIndex < 0) return;
    _needsResolve = true;
    if (_isResolvingNext) return;
    _isResolvingNext = true;

    int? loopSessionId;
    try {
      while (_needsResolve) {
        _needsResolve = false;
        final int sessionId = sessionIdOf();
        loopSessionId = sessionId;

        while (true) {
          if (isStale(sessionId)) break;

          final int currentPlaylistLen = _audio.sequenceLength;
          final int playerIndex = _audio.sequenceIndex;

          // Keep exactly 2 tracks ahead to ensure the 'Next' button in
          // notifications works reliably
          if (currentPlaylistLen > playerIndex + 2) {
            break;
          }
          if (queue.repeatMode == RepeatMode.all) {
            final userQueueTracks = queue.userTracks;

            if (userQueueTracks.isNotEmpty) {
              final ahead = currentPlaylistLen - playerIndex;
              // Repeat-all wraps within user tracks only, never auto.
              final nextUserIndex = queue.nextUserIndex(ahead: ahead);
              if (nextUserIndex == -1) break;
              final nextUserTrack = userQueueTracks[nextUserIndex];

              final resolvedTrack = await _resolveTrack(nextUserTrack);
              if (isStale(sessionId)) break;

              if (resolvedTrack != null) {
                _consecutiveResolveFailures = 0;
                queue.replaceBySourceId(
                  resolvedTrack.sourceId,
                  resolvedTrack,
                );

                await _audio.appendResolvedTrack(
                  resolvedTrack,
                  headers: _headersFor(resolvedTrack.sourceId),
                );
                if (isStale(sessionId)) break;
                _onCacheTargets();
                continue; // check again
              } else {
                _consecutiveResolveFailures++;
                _log.d(
                    'Resolve failed (repeat-all) $_consecutiveResolveFailures/3');
                if (_consecutiveResolveFailures < 3) {
                  await _delay(const Duration(seconds: 2));
                  if (isStale(sessionId)) break;
                  continue;
                } else {
                  _onResolveFailure(
                    const ResolverFailure('3 tracks failed to resolve'),
                  );
                  break;
                }
              }
            } else {
              break;
            }
          } else {
            // NORMAL / NO-REPEAT MODE
            final int nextIndex = _windowStartQueueIndex + currentPlaylistLen;
            if (nextIndex >= queue.length) {
              await fetchAndAppendAutoQueue(
                queue: queue,
                sessionIdOf: sessionIdOf,
                isStale: isStale,
                isDisposed: isDisposed,
              );
              if (isStale(sessionId)) break;
            } else if (queue.length - nextIndex <= 2) {
              fetchAndAppendAutoQueue(
                queue: queue,
                sessionIdOf: sessionIdOf,
                isStale: isStale,
                isDisposed: isDisposed,
              ); // fire and forget
            }

            if (nextIndex >= queue.length) {
              _onCacheTargets();
              break;
            }

            final nextTrack = queue.trackAt(nextIndex);
            if (nextTrack == null) {
              _onCacheTargets();
              break;
            }
            final resolvedTrack = await _resolveTrack(nextTrack);
            if (isStale(sessionId)) break;

            if (resolvedTrack != null) {
              _consecutiveResolveFailures = 0;
              queue.replaceAt(nextIndex, resolvedTrack);

              await _audio.appendResolvedTrack(
                resolvedTrack,
                headers: _headersFor(resolvedTrack.sourceId),
              );
              if (isStale(sessionId)) break;
              _onCacheTargets();
              continue; // check again
            } else {
              _consecutiveResolveFailures++;
              _log.d(
                  'Resolve failed for next track $nextIndex ($_consecutiveResolveFailures/3)');
              if (_consecutiveResolveFailures < 3) {
                // Skip this unplayable track and try next after 2s
                queue.removeAt(nextIndex);
                _onQueueChanged();
                await _delay(const Duration(seconds: 2));
                if (isStale(sessionId)) break;
                continue;
              } else {
                _onResolveFailure(
                  const ResolverFailure('3 tracks failed to resolve'),
                );
                break;
              }
            }
          }
        }
      }
    } catch (e) {
      _log.d('Exception in _resolveAndAppendNextTrack: $e');
    } finally {
      // Only the owning session may clear the flag: after a session
      // reset a newer loop may already own it (same rule as the fetch
      // lifecycle below), otherwise a stale loop finishing late would
      // allow a duplicate concurrent loop for the new session.
      if (loopSessionId != null && loopSessionId == sessionIdOf()) {
        _isResolvingNext = false;
      }
    }
  }

  /// Fetches up-next recommendations for the queue's last track and
  /// appends them as auto entries, unless a fetch is already running,
  /// the queue is empty, or shuffle is on.
  Future<void> fetchAndAppendAutoQueue({
    required PlayQueue queue,
    required int Function() sessionIdOf,
    required bool Function(int sessionId) isStale,
    required bool Function() isDisposed,
  }) async {
    if (isDisposed()) return;
    if (_isFetchingUpNext) return;
    if (queue.isEmpty) return;
    // Premium tradeoff #5: Shuffle ON -> auto-queue OFF (Spotify)
    if (queue.shuffleEnabled) return;

    final sessionId = sessionIdOf();
    _isFetchingUpNext = true;
    try {
      // Use the very last track in the queue as the seed to generate
      // infinite recommendations.
      final seedTrack = queue.lastTrack;
      if (seedTrack == null) return;

      final added = await _autoQueueAppender.appendNext(
        seedSourceId: seedTrack.sourceId,
        existingIds: () => queue.sourceIds,
        isStale: () => isStale(sessionId),
        appendAuto: queue.appendAuto,
        onQueueChanged: _onQueueChanged,
      );
      // The resolve loop may have given up while this fetch was in flight.
      // Ask for another pass, but only for the same live session and only
      // when the fetch actually grew the queue (an empty fetch would loop).
      if (added && !isStale(sessionId)) {
        resolveAndAppendNext(
          queue: queue,
          sessionIdOf: sessionIdOf,
          isStale: isStale,
          isDisposed: isDisposed,
        );
      }
    } finally {
      // Only the owning session may clear the flag: a newer fetch may
      // already have set it for a different queue.
      if (sessionId == sessionIdOf()) {
        _isFetchingUpNext = false;
      }
    }
  }
}
