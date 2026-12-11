import 'package:dartz/dartz.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/domain/repositories/cache_maintenance.dart';
import '../../../../shared/domain/repositories/track_repository.dart';
import '../cache_file_probe.dart';

export '../../di/cache_providers.dart' show cacheManagerProvider;

/// Cache budget used before settings finish loading.
const int defaultMaxCacheSizeBytes = 1024 * 1024 * 1024;

class CacheManager implements CacheMaintenance {
  final TrackRepository _trackRepo;

  /// Read on every eviction, so a quota change applies without a restart.
  final int Function() _maxCacheSizeBytes;

  /// Tracks with an eviction in progress; a second request for the same
  /// track is a no-op instead of deleting the same file twice.
  final Set<String> _evicting = {};

  /// File access injected by the data layer; the domain owns only the policy.
  final CacheFileProbe _fileProbe;

  CacheManager(
    this._trackRepo, {
    required int Function() maxCacheSizeBytes,
    required CacheFileProbe fileProbe,
  })  : _maxCacheSizeBytes = maxCacheSizeBytes,
        _fileProbe = fileProbe;

  /// Current cache budget, read live from settings.
  int get maxCacheSizeBytes => _maxCacheSizeBytes();

  /// Evicts unpinned tracks until the cache fits the current quota.
  ///
  /// Completes only after every eviction finished, so callers can rely on
  /// the files being gone once this future resolves.
  Future<void> checkAndEvictCache() async {
    final limit = _maxCacheSizeBytes();
    final result = await _trackRepo.getAllCachedTracks();
    final tracks = result.fold(
      (failure) {
        appLogger.d('Failed to get cached tracks: ${failure.message}');
        return const <Track>[];
      },
      (tracks) => tracks,
    );
    if (tracks.isEmpty) return;

    var totalSize = 0;
    final unpinned = <Track>[];
    final sizeMap = <String, int>{};
    for (final track in tracks) {
      final size = await _realSize(track);
      sizeMap[track.sourceId] = size;
      totalSize += size;
      if (!track.isPinned) unpinned.add(track);
    }
    if (totalSize <= limit) return;

    appLogger.d(
      'Cache limit exceeded. Total: $totalSize, Max: $limit. Evicting...',
    );

    // Oldest last-played first.
    unpinned.sort((a, b) {
      final aTime = a.lastPlayedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.lastPlayedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return aTime.compareTo(bTime);
    });

    for (final track in unpinned) {
      if (totalSize <= limit) break;
      final removed = await removeTrackFromCache(track);
      if (removed) totalSize -= sizeMap[track.sourceId] ?? 0;
    }
  }

  Future<int> _realSize(Track track) async {
    var size = track.fileSizeBytes ?? 0;
    final path = track.localAudioPath;
    if (path == null || path.isEmpty) return size;
    try {
      if (await _fileProbe.exists(path)) size = await _fileProbe.length(path);
    } catch (e) {
      appLogger.d('Cache size probe failed for ${track.sourceId}: $e');
    }
    return size;
  }

  /// Removes every cached track that is not pinned.
  ///
  /// Pinned tracks are skipped and user-owned local files are preserved
  /// by the removal core. Every eligible track is attempted even when
  /// an earlier removal fails; the first failure is returned unchanged
  /// instead of reporting success. Cancellation thrown by the
  /// repository propagates untouched.
  @override
  Future<Either<Failure, void>> clearUnpinnedCache() async {
    final result = await _trackRepo.getAllCachedTracks();
    final failure = result.fold<Failure?>((f) => f, (_) => null);
    if (failure != null) return Left(failure);
    final tracks = result.fold(
      (_) => const <Track>[],
      (tracks) => tracks,
    );

    Failure? firstFailure;
    for (final track in tracks) {
      if (track.isPinned) continue;
      final removed = await _removeTrackFromCache(track);
      firstFailure ??= removed.fold<Failure?>((f) => f, (_) => null);
    }
    return firstFailure != null ? Left(firstFailure) : const Right(null);
  }

  /// Removes [track] from the cache with a typed result.
  ///
  /// Right(false) means the track was not removed without an error:
  /// a user-owned local file, or a removal of the same track is
  /// already in flight. A database failure is returned as the same
  /// Failure; cancellation propagates untouched.
  @override
  Future<Either<Failure, bool>> removeCachedTrack(Track track) {
    return _removeTrackFromCache(track);
  }

  /// Removes [track] from the cache.
  ///
  /// The database is updated first: when that fails the files are kept, so
  /// the database never points at a deleted file. Concurrent evictions of
  /// the same track collapse into one.
  Future<bool> removeTrackFromCache(Track track) async {
    final result = await _removeTrackFromCache(track);
    return result.fold((_) => false, (removed) => removed);
  }

  Future<Either<Failure, bool>> _removeTrackFromCache(Track track) async {
    // Never delete user-owned local files
    if (track.source == TrackSource.local) return const Right(false);
    if (!_evicting.add(track.sourceId)) return const Right(false);
    try {
      final updatedTrack = track.copyWith(
        isCached: false,
        localAudioPath: null,
        localThumbnailPath: null,
        fileSizeBytes: null,
        cachedAt: null,
      );

      final update = await guardRepositoryCall<void>(
        () async {
          final result = await _trackRepo.updateTrack(updatedTrack);
          final failure = result.fold<Failure?>((f) => f, (_) => null);
          if (failure != null) throw failure;
        },
        onError: (error) => error is Failure
            ? error
            : CacheFailure('Failed to remove track from cache: $error'),
      );
      final failure = update.fold<Failure?>((f) => f, (_) => null);
      if (failure != null) {
        appLogger.d(
          'Cache eviction aborted for ${track.sourceId}: '
          'database update failed',
        );
        return Left(failure);
      }

      await _deleteQuietly(track.localAudioPath);
      await _deleteQuietly(track.localThumbnailPath);
      appLogger.d('Evicted track from cache: ${track.title}');
      return const Right(true);
    } finally {
      _evicting.remove(track.sourceId);
    }
  }

  Future<void> _deleteQuietly(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      if (await _fileProbe.exists(path)) await _fileProbe.delete(path);
    } catch (e) {
      appLogger.d('Cache file cleanup failed for $path: $e');
    }
  }
}
