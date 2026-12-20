import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/cache/data/datasources/local_cache_file_probe.dart';
import 'package:my_music_player/features/cache/domain/usecases/cache_manager.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/domain/repositories/cache_maintenance.dart';

import '../player/presentation/providers/fakes.dart';

class _FailingUpdateRepository extends FakeTrackRepository {
  @override
  Future<Either<Failure, void>> updateTrack(Track track) async {
    updateTrackCalls++;
    return const Left(CacheFailure('database unavailable'));
  }
}

class _FailingUpdateForTrackRepository extends FakeTrackRepository {
  _FailingUpdateForTrackRepository(this.failingId, this.failure);

  final String failingId;
  final Failure failure;

  @override
  Future<Either<Failure, void>> updateTrack(Track track) async {
    updateTrackCalls++;
    if (track.sourceId == failingId) return Left(failure);
    tracks[track.sourceId] = track;
    return const Right(null);
  }
}

class _FailingCachedTracksRepository extends FakeTrackRepository {
  _FailingCachedTracksRepository(this.failure);

  final Failure failure;

  @override
  Future<Either<Failure, List<Track>>> getAllCachedTracks() async {
    return Left(failure);
  }
}

class _CancellingUpdateRepository extends FakeTrackRepository {
  _CancellingUpdateRepository(this.error);

  final Object error;

  @override
  Future<Either<Failure, void>> updateTrack(Track track) async {
    throw error;
  }
}

class _CancellingCachedTracksRepository extends FakeTrackRepository {
  _CancellingCachedTracksRepository(this.error);

  final Object error;

  @override
  Future<Either<Failure, List<Track>>> getAllCachedTracks() async {
    throw error;
  }
}

Track _cachedTrack(
  String id,
  String path, {
  DateTime? lastPlayedAt,
  bool isPinned = false,
  TrackSource source = TrackSource.youtube,
}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    durationMs: 1000,
    source: source,
    isCached: true,
    isPinned: isPinned,
    localAudioPath: path,
    cachedQuality: 'medium',
    lastPlayedAt: lastPlayedAt,
  );
}

Future<File> _writeFile(Directory dir, String name, int length) async {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(List<int>.filled(length, 0));
  return file;
}

void main() {
  late Directory tempDir;
  late FakeTrackRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('voidz_evict_test');
    repo = FakeTrackRepository();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('eviction finishes before the caller continues', () async {
    final files = <File>[];
    for (var i = 0; i < 4; i++) {
      final file = await _writeFile(tempDir, 'track$i.opus', 400);
      files.add(file);
      repo.tracks['t$i'] = _cachedTrack(
        't$i',
        file.path,
        lastPlayedAt: DateTime(2026, 1, i + 1),
      );
    }

    final manager = CacheManager(
      repo,
      maxCacheSizeBytes: () => 1000,
      fileProbe: const LocalCacheFileProbe(),
    );
    await manager.checkAndEvictCache();

    // 4 x 400 bytes over a 1000 byte quota -> the two oldest are gone by the
    // time the future resolves.
    expect(await files[0].exists(), isFalse);
    expect(await files[1].exists(), isFalse);
    expect(await files[2].exists(), isTrue);
    expect(await files[3].exists(), isTrue);
    expect(repo.tracks['t0']?.isCached, isFalse);
    expect(repo.tracks['t0']?.localAudioPath, isNull);
    expect(repo.tracks['t2']?.isCached, isTrue);
  });

  test('uses the latest quota instead of a snapshot', () async {
    var limit = 10000;
    final file = await _writeFile(tempDir, 'track.opus', 400);
    repo.tracks['t'] = _cachedTrack('t', file.path);
    final manager = CacheManager(
      repo,
      maxCacheSizeBytes: () => limit,
      fileProbe: const LocalCacheFileProbe(),
    );

    await manager.checkAndEvictCache();
    expect(await file.exists(), isTrue);

    limit = 100;
    await manager.checkAndEvictCache();
    expect(await file.exists(), isFalse);
    expect(repo.tracks['t']?.isCached, isFalse);
  });

  test('keeps the file when the database update fails', () async {
    final failing = _FailingUpdateRepository();
    final file = await _writeFile(tempDir, 'track.opus', 400);
    failing.tracks['t'] = _cachedTrack('t', file.path);

    final manager = CacheManager(
      failing,
      maxCacheSizeBytes: () => 100,
      fileProbe: const LocalCacheFileProbe(),
    );
    await manager.checkAndEvictCache();

    expect(await file.exists(), isTrue);
    expect(failing.tracks['t']?.isCached, isTrue);
    expect(failing.tracks['t']?.localAudioPath, file.path);
  });

  test('concurrent evictions of one track run once', () async {
    final file = await _writeFile(tempDir, 'track.opus', 400);
    final track = _cachedTrack('t', file.path);
    repo.tracks['t'] = track;
    final manager = CacheManager(
      repo,
      maxCacheSizeBytes: () => 100,
      fileProbe: const LocalCacheFileProbe(),
    );

    final results = await Future.wait([
      manager.removeTrackFromCache(track),
      manager.removeTrackFromCache(track),
    ]);

    expect(results.where((removed) => removed).length, 1);
    expect(repo.updateTrackCalls, 1);
    expect(await file.exists(), isFalse);
  });

  test('clear unpinned removes unpinned and preserves pinned and local',
      () async {
    final unpinnedFile = await _writeFile(tempDir, 'unpinned.opus', 400);
    final pinnedFile = await _writeFile(tempDir, 'pinned.opus', 400);
    final localFile = await _writeFile(tempDir, 'local.opus', 400);
    repo.tracks['unpinned'] = _cachedTrack('unpinned', unpinnedFile.path);
    repo.tracks['pinned'] =
        _cachedTrack('pinned', pinnedFile.path, isPinned: true);
    repo.tracks['local'] = _cachedTrack(
      'local',
      localFile.path,
      source: TrackSource.local,
    );

    final CacheMaintenance manager = CacheManager(
      repo,
      maxCacheSizeBytes: () => 1000,
      fileProbe: const LocalCacheFileProbe(),
    );
    final result = await manager.clearUnpinnedCache();

    expect(result, isA<Right<Failure, void>>());
    expect(await unpinnedFile.exists(), isFalse);
    expect(repo.tracks['unpinned']?.isCached, isFalse);
    expect(await pinnedFile.exists(), isTrue);
    expect(repo.tracks['pinned']?.isCached, isTrue);
    expect(await localFile.exists(), isTrue);
    expect(repo.tracks['local']?.localAudioPath, localFile.path);
  });

  test('clear unpinned returns the read failure instead of success', () async {
    const failure = CacheFailure('database closed');
    final CacheMaintenance manager = CacheManager(
      _FailingCachedTracksRepository(failure),
      maxCacheSizeBytes: () => 1000,
      fileProbe: const LocalCacheFileProbe(),
    );

    final result = await manager.clearUnpinnedCache();

    expect(result, isA<Left<Failure, void>>());
    expect(result.fold((f) => f, (_) => null), same(failure));
  });

  test('clear unpinned attempts every track and returns the first failure',
      () async {
    const failure = CacheFailure('database unavailable for bad');
    final failing = _FailingUpdateForTrackRepository('bad', failure);
    final badFile = await _writeFile(tempDir, 'bad.opus', 400);
    final goodFile = await _writeFile(tempDir, 'good.opus', 400);
    failing.tracks['bad'] = _cachedTrack('bad', badFile.path);
    failing.tracks['good'] = _cachedTrack('good', goodFile.path);

    final CacheMaintenance manager = CacheManager(
      failing,
      maxCacheSizeBytes: () => 1000,
      fileProbe: const LocalCacheFileProbe(),
    );
    final result = await manager.clearUnpinnedCache();

    expect(result.fold((f) => f, (_) => null), same(failure));
    expect(await badFile.exists(), isTrue);
    expect(failing.tracks['bad']?.isCached, isTrue);
    expect(await goodFile.exists(), isFalse);
    expect(failing.tracks['good']?.isCached, isFalse);
  });

  test('typed removal preserves the database failure and keeps the file',
      () async {
    final file = await _writeFile(tempDir, 'track.opus', 400);
    final track = _cachedTrack('t', file.path);
    final failing = _FailingUpdateRepository();
    failing.tracks['t'] = track;

    final CacheMaintenance manager = CacheManager(
      failing,
      maxCacheSizeBytes: () => 1000,
      fileProbe: const LocalCacheFileProbe(),
    );
    final result = await manager.removeCachedTrack(track);

    expect(result, isA<Left<Failure, bool>>());
    expect(
      result.fold((f) => f.message, (_) => ''),
      contains('database unavailable'),
    );
    expect(await file.exists(), isTrue);
    expect(failing.tracks['t']?.isCached, isTrue);
  });

  test('typed removal propagates cancellation unchanged', () async {
    final cancel = DioException(
      requestOptions: RequestOptions(path: '/cache'),
      type: DioExceptionType.cancel,
    );
    final cancelling = _CancellingUpdateRepository(cancel);
    final file = await _writeFile(tempDir, 'track.opus', 400);
    final track = _cachedTrack('t', file.path);
    cancelling.tracks['t'] = track;

    final CacheMaintenance manager = CacheManager(
      cancelling,
      maxCacheSizeBytes: () => 1000,
      fileProbe: const LocalCacheFileProbe(),
    );

    await expectLater(
      manager.removeCachedTrack(track),
      throwsA(same(cancel)),
    );
    expect(await file.exists(), isTrue);
  });

  test('clear unpinned propagates cancellation unchanged', () async {
    final cancel = DioException(
      requestOptions: RequestOptions(path: '/cache'),
      type: DioExceptionType.cancel,
    );
    final CacheMaintenance manager = CacheManager(
      _CancellingCachedTracksRepository(cancel),
      maxCacheSizeBytes: () => 1000,
      fileProbe: const LocalCacheFileProbe(),
    );

    await expectLater(
      manager.clearUnpinnedCache(),
      throwsA(same(cancel)),
    );
  });
}
