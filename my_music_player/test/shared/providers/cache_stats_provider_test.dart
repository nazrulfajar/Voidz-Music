import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/features/cache/domain/cache_file_probe.dart';
import 'package:my_music_player/shared/domain/entities/cache_stats.dart'
    as legacy_entity;
import 'package:my_music_player/shared/providers/cache_stats_provider.dart'
    as legacy_provider;
import 'package:my_music_player/main.dart' show cacheStatsOverride;
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/domain/entities/cache_stats.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/domain/repositories/track_repository.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/shared/providers/cache_stats_provider.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';

class _FakeTrackRepository extends Fake implements TrackRepository {
  _FakeTrackRepository(this._load);

  final Future<Either<Failure, List<Track>>> Function() _load;
  int calls = 0;

  @override
  Future<Either<Failure, List<Track>>> getAllCachedTracks() {
    calls++;
    return _load();
  }
}

class _FakeFileProbe implements CacheFileProbe {
  _FakeFileProbe(this._sizes);

  final Map<String, int> _sizes;
  final probed = <String>[];

  @override
  Future<bool> exists(String path) async {
    probed.add(path);
    return _sizes.containsKey(path);
  }

  @override
  Future<int> length(String path) async => _sizes[path] ?? 0;

  @override
  Future<void> delete(String path) async {}
}

Track _track(
  String id, {
  int? fileSizeBytes,
  bool isPinned = false,
  DateTime? cachedAt,
  String? localAudioPath,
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
    localAudioPath: localAudioPath,
  );
}

ProviderContainer _container({
  required _FakeTrackRepository repository,
  _FakeFileProbe? fileProbe,
}) {
  final container = ProviderContainer(
    overrides: [
      trackRepositoryProvider.overrideWithValue(repository),
      appSettingsProvider.overrideWith(
        (ref) => Stream.value(const AppSettings(maxCacheSizeBytes: 1000)),
      ),
      cacheFileProbeProvider.overrideWithValue(
        fileProbe ?? _FakeFileProbe(const {}),
      ),
      cacheStatsOverride,
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('shared CacheStats', () {
    test('legacy domain path forwards the one shared type', () {
      const CacheStats stats = legacy_entity.CacheStats(
        totalCachedTracks: 1,
        totalCacheSizeBytes: 950,
        maxCacheSizeBytes: 1000,
        usagePercentage: 0.95,
        pinnedTrackIds: [],
      );

      expect(stats.isNearLimit, isTrue);
      expect(stats.isOverLimit, isFalse);
    });
  });

  group('shared cacheStatsProvider', () {
    test('legacy cache path forwards the one provider identity', () {
      expect(
        identical(
          legacy_provider.cacheStatsProvider,
          cacheStatsProvider,
        ),
        isTrue,
      );
    });

    test('production override sums live-quota stats through the probe',
        () async {
      final oldest = DateTime(2026, 1, 1);
      final repository = _FakeTrackRepository(
        () async => Right([
          _track(
            'a',
            fileSizeBytes: 100,
            isPinned: true,
            cachedAt: DateTime(2026, 2, 1),
            localAudioPath: '/cache/a.m4a',
          ),
          _track('b', fileSizeBytes: 250, cachedAt: oldest),
        ]),
      );
      final probe = _FakeFileProbe(const {'/cache/a.m4a': 400});
      final container = _container(repository: repository, fileProbe: probe);
      // Settle the settings stream so the live quota is readable, as in
      // production after the first settings emission.
      container.listen(appSettingsProvider, (_, __) {});
      await container.read(appSettingsProvider.future);

      final stats = await container.read(cacheStatsProvider.future);
      expect(
        await container.read(cacheStatsProvider.future),
        same(stats),
      );
      expect(repository.calls, 1);
      expect(probe.probed, ['/cache/a.m4a']);
      expect(stats.totalCachedTracks, 2);
      expect(stats.totalCacheSizeBytes, 650);
      expect(stats.maxCacheSizeBytes, 1000);
      expect(stats.usagePercentage, 0.65);
      expect(stats.pinnedTrackIds, ['a']);
      expect(stats.oldestCacheEntry, oldest);
    });

    test('production override surfaces a Left as AsyncError', () async {
      const failure = CacheFailure('db closed');
      final repository = _FakeTrackRepository(
        () async => const Left<Failure, List<Track>>(failure),
      );
      final container = _container(repository: repository);

      await expectLater(
        container.read(cacheStatsProvider.future),
        throwsA(same(failure)),
      );
      final state = container.read(cacheStatsProvider);
      expect(state, isA<AsyncError<CacheStats>>());
      expect((state as AsyncError<CacheStats>).error, same(failure));
    });

    test('production override propagates Dio cancellation unchanged', () async {
      final cancel = DioException(
        requestOptions: RequestOptions(path: '/cache'),
        type: DioExceptionType.cancel,
      );
      final repository = _FakeTrackRepository(() async => throw cancel);
      final container = _container(repository: repository);

      await expectLater(
        container.read(cacheStatsProvider.future),
        throwsA(same(cancel)),
      );
    });
  });
}
