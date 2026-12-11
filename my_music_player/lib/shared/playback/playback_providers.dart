import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/track.dart';
import 'player_state.dart';

/// The playback commands features outside the player may issue.
///
/// This is deliberately narrower than the player feature's controller:
/// only the calls external callers make today. Transport and queue
/// internals (next/previous, shuffle, repeat, reorder, ...) stay on
/// `playerControllerProvider` inside the player feature. The existing
/// controller implements this interface and stays the single owner of
/// playback; the composition root binds [playbackCommandsProvider] to it,
/// so there is no second notifier and no mirrored state.
abstract class PlaybackCommands {
  Future<void> playTrack(Track track, {List<Track>? queue});

  Future<void> addToQueue(Track track, {bool playNext = false});

  Future<void> togglePlayPause();

  Future<void> seek(Duration position);
}

/// Resolves request headers for a streaming source id, for the cache
/// download path. Kept separate so data-layer callers never receive the
/// UI-facing [PlaybackCommands] surface.
typedef PlaybackHeadersResolver = Map<String, String>? Function(
    String sourceId);

/// Cache-download targets the player controller drives while playing.
///
/// Narrow on purpose: only the in-flight status check and the target
/// list the controller already used. The existing cache download
/// service is the single implementation and owner of downloads; the
/// composition root binds [playbackCacheTargetsProvider] to it.
abstract class PlaybackCacheTargets {
  bool isDownloading(String trackId);

  void setTargetTracks(List<Track> targets);
}

/// Records one played track into play history by its source id.
///
/// Narrow on purpose: the player controller's history recorder only
/// needs this one call, not the whole playlist repository. The
/// composition root binds [playHistorySinkProvider] to the existing
/// library playlist repository, so there is still a single history
/// owner and no second repository.
typedef PlayHistorySink = Future<void> Function(String sourceId);

/// Read-only playback state for features outside the player.
///
/// Unbound by default, like `trackRepositoryProvider`: the composition
/// root overrides it to watch the one `playerControllerProvider`, so
/// readers see the identical [PlayerState] instance and notifications.
final playbackStateProvider = Provider<PlayerState>((ref) {
  throw UnimplementedError(
    'playbackStateProvider must be overridden in the composition root',
  );
});

/// Read-only live progress for features outside the player.
///
/// Unbound by default; see [playbackStateProvider]. The composition
/// root binds this to the player feature's existing
/// `playerProgressProvider`, so reading it returns the identical
/// [PlayerProgress] instance and notifications — no second stream
/// subscription, notifier, or mirrored progress state.
final playbackProgressProvider = Provider<PlayerProgress>((ref) {
  throw UnimplementedError(
    'playbackProgressProvider must be overridden in the composition root',
  );
});

/// The [PlaybackCommands] instance owned by the player controller.
///
/// Unbound by default; see [playbackStateProvider].
final playbackCommandsProvider = Provider<PlaybackCommands>((ref) {
  throw UnimplementedError(
    'playbackCommandsProvider must be overridden in the composition root',
  );
});

/// The cache targets bound by the composition root; see
/// [playbackStateProvider].
///
/// Unbound by default. The composition root overrides it bound to the
/// one existing cache download service, so the controller and every
/// other reader share that single instance.
final playbackCacheTargetsProvider = Provider<PlaybackCacheTargets>((ref) {
  throw UnimplementedError(
    'playbackCacheTargetsProvider must be overridden in the '
    'composition root',
  );
});

/// The [PlayHistorySink] bound by the composition root; see
/// [playbackStateProvider].
///
/// Unbound by default. The composition root overrides it bound to the
/// one existing library playlist repository's `addToPlayHistory`, so
/// the player controller never depends on the library feature.
final playHistorySinkProvider = Provider<PlayHistorySink>((ref) {
  throw UnimplementedError(
    'playHistorySinkProvider must be overridden in the '
    'composition root',
  );
});

/// The [PlaybackHeadersResolver] bound to the player controller.
///
/// Unbound by default; see [playbackStateProvider].
final playbackHeadersProvider = Provider<PlaybackHeadersResolver>((ref) {
  throw UnimplementedError(
    'playbackHeadersProvider must be overridden in the composition root',
  );
});
