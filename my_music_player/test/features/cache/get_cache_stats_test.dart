import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/cache/domain/cache_file_probe.dart';
import 'package:my_music_player/features/cache/domain/usecases/get_cache_stats.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import '../player/presentation/providers/fakes.dart';

Track _track(
  String id, {
  int? fileSizeBytes,
  bool isPinned = false,
  DateTime? cachedAt,
}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    durationMs: 1000,
    source: TrackSource.youtube,
    isCached: true,
    fileSizeBytes: fileSizeBytes,
    isPinned: isPinned,
    cachedAt: cachedAt,
  );
}

/// No track in these tests has a local file, so the probe is never hit.
class _NoFileProbe implements CacheFileProbe {
  @override
  Future<bool> exists(String path) async => false;

  @override
  Future<int> length(String path) async => 0;

  @override
  Future<void> delete(String path) async {}
}

class _FailingTrackRepository extends FakeTrackRepository {
  @override
  Future<Either<Failure, List<Track>>> getAllCachedTracks() async =>
      const Left(CacheFailure('db closed'));
}

void main() {
  test('sums cached sizes, pinned ids and the oldest entry', () async {
    final repository = FakeTrackRepository();
    final oldest = DateTime(2026, 1, 1);
    repository.tracks['a'] = _track(
      'a',
      fileSizeBytes: 100,
      isPinned: true,
      cachedAt: DateTime(2026, 2, 1),
    );
    repository.tracks['b'] = _track(
      'b',
      fileSizeBytes: 250,
      cachedAt: oldest,
    );

    final stats = await GetCacheStats(
      repository,
      maxCacheSizeBytes: () => 1000,
      fileProbe: _NoFileProbe(),
    )();

    expect(stats.totalCachedTracks, 2);
    expect(stats.totalCacheSizeBytes, 350);
    expect(stats.maxCacheSizeBytes, 1000);
    expect(stats.usagePercentage, 0.35);
    expect(stats.pinnedTrackIds, ['a']);
    expect(stats.oldestCacheEntry, oldest);
    expect(stats.isNearLimit, isFalse);
    expect(stats.isOverLimit, isFalse);
  });

  test('a repository failure yields empty stats, not a crash', () async {
    final stats = await GetCacheStats(
      _FailingTrackRepository(),
      maxCacheSizeBytes: () => 500,
      fileProbe: _NoFileProbe(),
    )();

    expect(stats.totalCachedTracks, 0);
    expect(stats.totalCacheSizeBytes, 0);
    expect(stats.usagePercentage, 0);
  });

  test('a zero quota never divides by zero', () async {
    final stats = await GetCacheStats(
      FakeTrackRepository(),
      maxCacheSizeBytes: () => 0,
      fileProbe: _NoFileProbe(),
    )();

    expect(stats.usagePercentage, 0);
  });
}
