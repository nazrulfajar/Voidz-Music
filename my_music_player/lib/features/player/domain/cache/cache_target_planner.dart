import '../../../cache/domain/cache_policy.dart';
import '../../../../shared/domain/entities/track.dart';

/// Picks which queued tracks a background cache download should target.
///
/// Pure logic: the controller supplies the queue window, the download
/// service's in-flight check, the persisted tracks, and the cache policy.
/// It performs no I/O and holds no session state.
class CacheTargetPlanner {
  const CacheTargetPlanner(this._policy);

  final CachePolicy _policy;

  /// Queue-window candidates, deduplicated by source id: the current track,
  /// up to four ahead, and a previous track that is still downloading.
  List<Track> candidates({
    required List<Track> queueTracks,
    required int currentIndex,
    required bool Function(String sourceId) isDownloading,
  }) {
    final candidates = <Track>[];
    if (currentIndex > 0 && currentIndex - 1 < queueTracks.length) {
      final previous = queueTracks[currentIndex - 1];
      if (previous.streamUrl != null &&
          !previous.isCached &&
          isDownloading(previous.sourceId)) {
        candidates.add(previous);
      }
    }
    if (currentIndex >= 0 && currentIndex < queueTracks.length) {
      final current = queueTracks[currentIndex];
      if (current.streamUrl != null && !current.isCached) {
        candidates.add(current);
      }
    }
    for (var i = 1; i <= 4; i++) {
      final index = currentIndex + i;
      if (index >= 0 && index < queueTracks.length) {
        final next = queueTracks[index];
        if (next.streamUrl != null && !next.isCached) {
          candidates.add(next);
        }
      }
    }
    final seen = <String>{};
    return candidates.where((t) => seen.add(t.sourceId)).toList();
  }

  /// Applies cache-quality policy to [candidates] against the persisted
  /// tracks. A cached copy is never overwritten by a worse or unverified
  /// replacement: upgrades only when the in-memory track already carries the
  /// preferred quality stream.
  List<Track> targets({
    required List<Track> candidates,
    required Map<String, Track> existingBySourceId,
    required String preferredQuality,
  }) {
    final targets = <Track>[];
    for (final track in candidates) {
      final db = existingBySourceId[track.sourceId];
      if (db != null && db.isCached) {
        if (_policy.shouldSkipDueToHigherQuality(
          cachedQuality: db.cachedQuality,
          prefQuality: preferredQuality,
        )) {
          continue;
        }
        final canUpgrade = _policy.shouldUpgradeCache(
              cachedQuality: db.cachedQuality,
              prefQuality: preferredQuality,
            ) &&
            track.cachedQuality == preferredQuality &&
            track.streamUrl != null;
        if (!canUpgrade) continue;
        // Keep the DB entry (and the old file) until the replacement is
        // verified; the download service updates it afterwards.
        targets.add(track.copyWith(isCached: false));
        continue;
      }
      targets.add(track);
    }
    return targets;
  }
}
