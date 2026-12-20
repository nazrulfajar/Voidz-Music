import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/player/di/player_providers.dart'
    show queueRepositoryProvider, audioPlayerServiceProvider;
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart'
    show mergeTrackForSave;
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';

import 'fakes.dart';

class _StubApiService extends FakeApiService {
  @override
  Future<ResolvedStream> resolveStream(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    return ResolvedStream(
      streamUrl: 'https://stream.example/$sourceId?q=$quality',
      format: 'opus',
      fileSizeBytes: 300000,
      headers: const {'User-Agent': 'stub-agent'},
    );
  }
}

/// Mirrors the production save merge so the controller test sees the same
/// cache metadata preservation as the real repository.
class _MergingTrackRepository extends FakeTrackRepository {
  @override
  Future<Either<Failure, void>> saveTrack(Track track) async {
    saveTrackCalls++;
    tracks[track.sourceId] = mergeTrackForSave(track, tracks[track.sourceId]);
    return const Right(null);
  }
}

void main() {
  late Directory tempDir;
  late FakeAudioPlayerService audio;
  late _MergingTrackRepository trackRepo;
  late FakeQueueRepository queueRepo;
  late FakeApiService api;
  late FakePlaylistRepository playlistRepo;
  late FakeCacheDownloadService cacheService;
  late ProviderContainer container;
  late PlayerController controller;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('voidz_player_cache');
    audio = FakeAudioPlayerService();
    trackRepo = _MergingTrackRepository();
    queueRepo = FakeQueueRepository();
    api = _StubApiService();
    playlistRepo = FakePlaylistRepository();
    cacheService = FakeCacheDownloadService();
  });

  tearDown(() async {
    container.dispose();
    await audio.disposeFake();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> build({
    required AppSettings settings,
    required bool online,
  }) async {
    container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(audio),
        apiServiceProvider.overrideWithValue(api),
        trackRepositoryProvider.overrideWithValue(trackRepo),
        cacheDownloadServiceProvider.overrideWithValue(cacheService),
        playbackCacheTargetsProvider.overrideWithValue(cacheService),
        queueRepositoryProvider.overrideWithValue(queueRepo),
        playlistRepositoryProvider.overrideWithValue(playlistRepo),
        connectivityProvider.overrideWith((ref) => Stream<bool>.value(online)),
        appSettingsProvider.overrideWith((ref) => Stream.value(settings)),
      ],
    );
    controller = container.read(playerControllerProvider.notifier);
    container.listen(connectivityProvider, (_, __) {});
    await container.read(connectivityProvider.future);
    container.listen(appSettingsProvider, (_, __) {});
    await container.read(appSettingsProvider.future);
  }

  AppSettings settingsWithHighQuality() {
    return const AppSettings(
      preferredAudioQuality: AudioQuality.high,
      autoCacheEnabled: true,
      wifiOnlyDownload: false,
    );
  }

  Future<(Track, File)> seedCachedTrack() async {
    final file = File('${tempDir.path}${Platform.pathSeparator}a.opus');
    await file.writeAsBytes(List<int>.filled(200000, 0));
    final track = Track(
      sourceId: 'a',
      title: 'Track A',
      durationMs: 1000,
      source: TrackSource.youtube,
      streamUrl: 'https://stream.example/a?old',
      isCached: true,
      localAudioPath: file.path,
      cachedQuality: 'medium',
      fileSizeBytes: 200000,
    );
    trackRepo.tracks['a'] = track;
    return (track, file);
  }

  test('quality upgrade while offline keeps the cached file playable',
      () async {
    await build(settings: settingsWithHighQuality(), online: false);
    final (track, file) = await seedCachedTrack();

    await controller.playTrack(track);
    await pumpEventQueue();

    expect(await file.exists(), isTrue);
    expect(controller.state.currentTrack?.sourceId, 'a');
    expect(controller.state.errorMessage, isNull);
    expect(audio.playCalls, greaterThan(0));
  });

  test('quality upgrade keeps cache metadata and schedules a replacement',
      () async {
    await build(settings: settingsWithHighQuality(), online: true);
    final (track, file) = await seedCachedTrack();

    await controller.playTrack(track);
    await pumpEventQueue();

    // The old download stays on disk and in the database until the
    // replacement is verified.
    expect(await file.exists(), isTrue);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
    expect(trackRepo.tracks['a']?.localAudioPath, file.path);
    // ...but the upgrade is queued for download.
    expect(
      cacheService.lastTargets?.map((t) => t.sourceId),
      contains('a'),
    );
  });
}
