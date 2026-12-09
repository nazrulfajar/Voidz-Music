import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../features/player/domain/entities/track.dart';
import '../../../../features/player/domain/repositories/track_repository.dart';
import '../../../../features/player/data/repositories/track_repository_impl.dart';

import '../../../settings/presentation/providers/settings_provider.dart';

/// Cache budget used before settings finish loading.
const int defaultMaxCacheSizeBytes = 1024 * 1024 * 1024;

final cacheManagerProvider = Provider<CacheManager>((ref) {
  final repo = ref.read(trackRepositoryProvider);
  return CacheManager(
    repo,
    maxCacheSizeBytes: () =>
        ref.read(appSettingsProvider).value?.maxCacheSizeBytes ??
        defaultMaxCacheSizeBytes,
  );
});

class CacheManager {
  final TrackRepository _trackRepo;

  /// Read on every eviction, so a quota change applies without a restart.
  final int Function() _maxCacheSizeBytes;

  /// Tracks with an eviction in progress; a second request for the same
  /// track is a no-op instead of deleting the same file twice.
  final Set<String> _evicting = {};

  CacheManager(this._trackRepo, {required int Function() maxCacheSizeBytes})
      : _maxCacheSizeBytes = maxCacheSizeBytes;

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
      final file = File(path);
      if (await file.exists()) size = await file.length();
    } catch (e) {
      appLogger.d('Cache size probe failed for ${track.sourceId}: $e');
    }
    return size;
  }

  /// Removes [track] from the cache.
  ///
  /// The database is updated first: when that fails the files are kept, so
  /// the database never points at a deleted file. Concurrent evictions of
  /// the same track collapse into one.
  Future<bool> removeTrackFromCache(Track track) async {
    // Never delete user-owned local files
    if (track.source == TrackSource.local) return false;
    if (!_evicting.add(track.sourceId)) return false;
    try {
      final updatedTrack = track.copyWith(
        isCached: false,
        localAudioPath: null,
        localThumbnailPath: null,
        fileSizeBytes: null,
        cachedAt: null,
      );


      final update = await _trackRepo.updateTrack(updatedTrack);
      if (update.isLeft()) {
        appLogger.d(
          'Cache eviction aborted for ${track.sourceId}: '
          'database update failed',
        );
        return false;
      }

      await _deleteQuietly(track.localAudioPath);
      await _deleteQuietly(track.localThumbnailPath);
      appLogger.d('Evicted track from cache: ${track.title}');
      return true;
    } catch (e) {
      appLogger.d('Failed to evict track ${track.sourceId}: $e');
      return false;
    } finally {
      _evicting.remove(track.sourceId);
    }
  }

  Future<void> _deleteQuietly(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (e) {
      appLogger.d('Cache file cleanup failed for $path: $e');
    }
  }
}
