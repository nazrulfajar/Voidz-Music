import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/features/player/di/player_providers.dart'
    show queueRepositoryProvider, audioPlayerServiceProvider;
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';

import 'fakes.dart';

Track _track(String id) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    durationMs: 1000,
    source: TrackSource.youtube,
    streamUrl: 'https://stream.example/$id?c=VISIONOS',
    streamUrlExpiresAt: DateTime.now().add(const Duration(hours: 1)),
  );
}

class _StubApiService extends FakeApiService {
  @override
  Future<ResolvedStream> resolveStream(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    return ResolvedStream(
      streamUrl: 'https://stream.example/$sourceId?c=VISIONOS',
      format: 'opus',
      fileSizeBytes: 300000,
    );
  }
}

/// Recording adapter for the shared cache-targets port.
class _RecordingCacheTargets implements PlaybackCacheTargets {
  _RecordingCacheTargets({Set<String> downloading = const {}})
      : _downloading = downloading;

  final Set<String> _downloading;
  final List<String> isDownloadingQueries = [];
  final List<List<String>> setTargetCalls = [];

  @override
  bool isDownloading(String trackId) {
    isDownloadingQueries.add(trackId);
    return _downloading.contains(trackId);
  }

  @override
  void setTargetTracks(List<Track> targets) {
    setTargetCalls.add([for (final t in targets) t.sourceId]);
  }
}

void main() {
  late FakeAudioPlayerService audio;
  late ProviderContainer container;

  setUp(() {
    audio = FakeAudioPlayerService();
  });

  tearDown(() async {
    container.dispose();
    await audio.disposeFake();
  });

  Future<PlayerController> buildController({
    required List<Override> cacheOverrides,
  }) async {
    container = ProviderContainer(
      overrides: [
        ...cacheOverrides,
        audioPlayerServiceProvider.overrideWithValue(audio),
        apiServiceProvider.overrideWithValue(_StubApiService()),
        trackRepositoryProvider.overrideWithValue(FakeTrackRepository()),
        queueRepositoryProvider.overrideWithValue(FakeQueueRepository()),
        playlistRepositoryProvider.overrideWithValue(FakePlaylistRepository()),
        connectivityProvider.overrideWith((ref) => Stream<bool>.value(true)),
        appSettingsProvider.overrideWith(
          (ref) => Stream.value(const AppSettings(
              autoCacheEnabled: true, wifiOnlyDownload: false)),
        ),
      ],
    );
    final controller = container.read(playerControllerProvider.notifier);
    container.listen(connectivityProvider, (_, __) {});
    await container.read(connectivityProvider.future);
    container.listen(appSettingsProvider, (_, __) {});
    await container.read(appSettingsProvider.future);
    return controller;
  }

  Future<void> waitFor(bool Function() condition) async {
    for (var i = 0; i < 200; i++) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('timed out waiting for cache targets');
  }

  // Set by each test before playMiddle.
  List<Override> cacheOverrides = [];
  bool Function() targetsReached = () => false;

  Future<void> playMiddle() async {
    final controller = await buildController(
      cacheOverrides: cacheOverrides,
    );
    final prev = _track('a');
    final current = _track('b');
    final next = _track('c');
    await controller.playTrack(current, queue: [prev, current, next]);
    await waitFor(() => targetsReached());
  }

  test('controller delegates targets and status to the shared port', () async {
    final port = _RecordingCacheTargets(downloading: {'a'});
    cacheOverrides = [
      playbackCacheTargetsProvider.overrideWithValue(port),
    ];
    targetsReached = () => port.setTargetCalls.isNotEmpty;

    await playMiddle();

    expect(port.isDownloadingQueries, contains('a'));
    expect(port.setTargetCalls.last, ['a', 'b', 'c']);
  });

  test('previous track is dropped when the port reports not downloading',
      () async {
    final port = _RecordingCacheTargets();
    cacheOverrides = [
      playbackCacheTargetsProvider.overrideWithValue(port),
    ];
    targetsReached = () => port.setTargetCalls.isNotEmpty;

    await playMiddle();

    expect(port.isDownloadingQueries, contains('a'));
    expect(port.setTargetCalls.last, ['b', 'c']);
  });

  test('composition binding returns the single cache service instance',
      () async {
    final fakeCache = FakeCacheDownloadService();
    cacheOverrides = [
      ...playbackSeamOverrides,
      cacheDownloadServiceProvider.overrideWithValue(fakeCache),
    ];
    targetsReached = () => fakeCache.lastTargets != null;

    await playMiddle();

    expect(
      identical(
        container.read(playbackCacheTargetsProvider),
        fakeCache,
      ),
      isTrue,
    );
    expect(fakeCache.setTargetCalls, greaterThan(0));
    expect(
      fakeCache.lastTargets?.map((t) => t.sourceId),
      ['b', 'c'],
    );
  });
}
