import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/cache/data/datasources/local_cache_file_probe.dart';
import 'package:my_music_player/features/cache/domain/usecases/cache_manager.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import '../player/presentation/providers/fakes.dart';

class _FailingUpdateRepository extends FakeTrackRepository {
  @override
  Future<Either<Failure, void>> updateTrack(Track track) async {
    updateTrackCalls++;
    return const Left(CacheFailure('database unavailable'));
  }
}

Track _cachedTrack(String id, String path, {DateTime? lastPlayedAt}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    durationMs: 1000,
    source: TrackSource.youtube,
    isCached: true,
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
}
