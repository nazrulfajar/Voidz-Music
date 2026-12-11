import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/domain/repositories/track_repository.dart';
import '../cache_file_probe.dart';
import '../../../../shared/domain/entities/cache_stats.dart';

/// Computes [CacheStats] from the track repository and the live quota.
/// A repository failure is returned as the same [Failure]; thrown
/// cancellation propagates untouched.
///
/// The quota is a function so a settings change applies without rebuilding
/// the use case.
class GetCacheStats {
  GetCacheStats(
    this._trackRepository, {
    required int Function() maxCacheSizeBytes,
    required CacheFileProbe fileProbe,
  })  : _maxCacheSizeBytes = maxCacheSizeBytes,
        _fileProbe = fileProbe;

  final TrackRepository _trackRepository;
  final int Function() _maxCacheSizeBytes;
  final CacheFileProbe _fileProbe;

  Future<Either<Failure, CacheStats>> call() async {
    final maxBytes = _maxCacheSizeBytes();
    final result = await _trackRepository.getAllCachedTracks();
    final failure = result.fold<Failure?>((f) => f, (_) => null);
    if (failure != null) return Left(failure);
    final tracks = result.fold(
      (_) => const <Track>[],
      (tracks) => tracks,
    );

    var totalSize = 0;
    DateTime? oldest;
    final pinned = <String>[];
    for (final track in tracks) {
      totalSize += await _realSize(track);
      if (track.isPinned) pinned.add(track.sourceId);
      final cachedAt = track.cachedAt;
      if (cachedAt != null && (oldest == null || cachedAt.isBefore(oldest))) {
        oldest = cachedAt;
      }
    }

    final usage = maxBytes > 0 ? totalSize / maxBytes : 0.0;
    return Right(CacheStats(
      totalCachedTracks: tracks.length,
      totalCacheSizeBytes: totalSize,
      maxCacheSizeBytes: maxBytes,
      usagePercentage: usage.clamp(0.0, 1.0),
      pinnedTrackIds: pinned,
      oldestCacheEntry: oldest,
    ));
  }

  /// Prefers the real file size; falls back to the stored size when the file
  /// is gone.
  Future<int> _realSize(Track track) async {
    var size = track.fileSizeBytes ?? 0;
    final path = track.localAudioPath;
    if (path == null || path.isEmpty) return size;
    try {
      if (await _fileProbe.exists(path)) size = await _fileProbe.length(path);
    } catch (_) {
      // Keep the stored size when the file cannot be probed.
    }
    return size;
  }
}
