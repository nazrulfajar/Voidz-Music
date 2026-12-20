import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/errors/repository_guard.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/features/home/presentation/providers/home_provider.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/library/domain/entities/playlist.dart';
import 'package:my_music_player/features/library/domain/repositories/playlist_repository.dart';
import 'package:my_music_player/features/library/presentation/providers/playlist_detail_provider.dart';
import 'package:my_music_player/features/library/presentation/providers/playlist_provider.dart';
import 'package:my_music_player/features/player/di/player_providers.dart'
    show audioPlayerServiceProvider, queueRepositoryProvider;
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/providers/library_revision_provider.dart';
import 'package:my_music_player/shared/providers/play_history_revision_provider.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';

import 'fakes.dart';

Track _localTrack(String id) {
  return Track(
    sourceId: id,
    title: 'Local \$id',
    durationMs: 1000,
    source: TrackSource.local,
    localAudioPath: 'C:/music/\$id.mp3',
    isCached: true,
  );
}

class CountingTrackRepository extends FakeTrackRepository {
  int recentlyCalls = 0;
  int quickPicksCalls = 0;
  List<Track> recent = [];
  List<Track> quick = [];

  @override
  Future<Either<Failure, List<Track>>> getRecentlyPlayedTracks({
    int limit = 10,
  }) async {
    recentlyCalls++;
    return Right(recent.take(limit).toList());
  }

  @override
  Future<Either<Failure, List<Track>>> getQuickPicksTracks({
    int limit = 10,
  }) async {
    quickPicksCalls++;
    return Right(quick.take(limit).toList());
  }
}

class CountingPlaylistRepository extends FakePlaylistRepository {
  bool failAddToHistory = false;
  String? lastHistorySourceId;
  int allPlaylistsCalls = 0;
  int likedCalls = 0;
  List<Track> liked = [];

  @override
  Future<Either<Failure, void>> addToPlayHistory(
    String trackSourceId,
  ) async {
    addToPlayHistoryCalls++;
    lastHistorySourceId = trackSourceId;
    if (failAddToHistory) {
      return const Left(CacheFailure('history write failed'));
    }
    return const Right(null);
  }

  @override
  Future<Either<Failure, Playlist>> getVirtualPlaylist(String virtualId) async {
    final name = switch (virtualId) {
      VirtualPlaylists.likedSongs => 'Liked Songs',
      VirtualPlaylists.recentlyPlayed => 'Recently Played',
      _ => 'Downloaded',
    };
    return Right(Playlist(
      name: name,
      isSystem: true,
      createdAt: DateTime(2024),
      updatedAt: DateTime(2024),
    ));
  }

  @override
  Future<Either<Failure, List<Playlist>>> getAllPlaylists() async {
    allPlaylistsCalls++;
    return const Right([]);
  }

  @override
  Future<Either<Failure, List<Track>>> getLikedTracks() async {
    likedCalls++;
    return Right(List.of(liked));
  }
}

void main() {
  late FakeAudioPlayerService audio;
  late CountingTrackRepository trackRepo;
  late FakeQueueRepository queueRepo;
  late FakeApiService api;
  late CountingPlaylistRepository playlistRepo;
  late FakeCacheDownloadService cacheService;
  late ProviderContainer container;
  late PlayerController controller;
  late Playlist likedPlaylist;
  final subscriptions = <ProviderSubscription<dynamic>>[];

  setUp(() {
    audio = FakeAudioPlayerService();
    trackRepo = CountingTrackRepository();
    queueRepo = FakeQueueRepository();
    api = FakeApiService();
    playlistRepo = CountingPlaylistRepository();
    cacheService = FakeCacheDownloadService();
    likedPlaylist = Playlist(
      name: 'Liked Songs',
      isSystem: true,
      createdAt: DateTime(2024),
      updatedAt: DateTime(2024),
    );

    container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(audio),
        apiServiceProvider.overrideWithValue(api),
        trackRepositoryProvider.overrideWithValue(trackRepo),
        cacheDownloadServiceProvider.overrideWithValue(cacheService),
        playbackCacheTargetsProvider.overrideWithValue(cacheService),
        queueRepositoryProvider.overrideWithValue(queueRepo),
        playlistRepositoryProvider.overrideWithValue(playlistRepo),
        playHistorySinkProvider.overrideWithValue(
          (sourceId) async {
            (await playlistRepo.addToPlayHistory(sourceId)).orThrow();
          },
        ),
        connectivityProvider.overrideWith((ref) => Stream<bool>.value(true)),
        appSettingsProvider.overrideWith(
          (ref) => const Stream<AppSettings>.empty(),
        ),
      ],
    );
    controller = container.read(playerControllerProvider.notifier);
  });

  tearDown(() async {
    for (final sub in subscriptions) {
      sub.close();
    }
    subscriptions.clear();
    container.dispose();
    await audio.disposeFake();
  });

  Future<void> primeConsumers() async {
    subscriptions.add(container.listen(allPlaylistsProvider, (_, __) {}));
    subscriptions.add(
      container.listen(playlistTracksProvider(likedPlaylist), (_, __) {}),
    );
    subscriptions.add(container.listen(recentlyPlayedProvider, (_, __) {}));
    subscriptions.add(container.listen(quickPicksProvider, (_, __) {}));
    await container.read(allPlaylistsProvider.future);
    await container.read(playlistTracksProvider(likedPlaylist).future);
    await container.read(recentlyPlayedProvider.future);
    await container.read(quickPicksProvider.future);
  }

  Future<void> waitFor(bool Function() condition, String description) async {
    for (var i = 0; i < 200; i++) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('timed out waiting for \$description');
  }

  ({int all, int liked, int recent, int quick}) snapshot() => (
        all: playlistRepo.allPlaylistsCalls,
        liked: playlistRepo.likedCalls,
        recent: trackRepo.recentlyCalls,
        quick: trackRepo.quickPicksCalls,
      );

  Future<void> expectAllConsumersRefreshed(
    ({int all, int liked, int recent, int quick}) before,
  ) async {
    await waitFor(
      () =>
          playlistRepo.allPlaylistsCalls > before.all &&
          playlistRepo.likedCalls > before.liked &&
          trackRepo.recentlyCalls > before.recent &&
          trackRepo.quickPicksCalls > before.quick,
      'all four consumers to recompute',
    );
  }

  test('playing a track bumps both revisions and refreshes all consumers',
      () async {
    await primeConsumers();
    final before = snapshot();

    await controller.playTrack(_localTrack('t'));

    expect(container.read(playHistoryRevisionProvider), 1);
    expect(container.read(libraryRevisionProvider), 1);
    await expectAllConsumersRefreshed(before);
  });

  test(
      'a logged play-history failure still bumps both revisions and '
      'refreshes all consumers', () async {
    playlistRepo.failAddToHistory = true;
    await primeConsumers();
    final before = snapshot();

    await controller.playTrack(_localTrack('t'));

    expect(playlistRepo.addToPlayHistoryCalls, 1);
    expect(playlistRepo.lastHistorySourceId, 't');
    expect(container.read(playHistoryRevisionProvider), 1);
    expect(container.read(libraryRevisionProvider), 1);
    await expectAllConsumersRefreshed(before);
  });

  test(
      'a successful like bumps only the library revision and refreshes '
      'playlist consumers', () async {
    await primeConsumers();
    final played = snapshot();
    await controller.playTrack(_localTrack('t'));
    await expectAllConsumersRefreshed(played);
    final before = snapshot();

    await controller.toggleLike();

    expect(controller.state.currentTrack?.isLiked, isTrue);
    expect(container.read(libraryRevisionProvider), 2);
    expect(container.read(playHistoryRevisionProvider), 1);
    await waitFor(
      () =>
          playlistRepo.allPlaylistsCalls > before.all &&
          playlistRepo.likedCalls > before.liked,
      'playlist consumers to recompute after the like',
    );
    expect(trackRepo.recentlyCalls, before.recent,
        reason: 'a like must not refresh history-only consumers');
    expect(trackRepo.quickPicksCalls, before.quick,
        reason: 'a like must not refresh history-only consumers');
  });

  test('a failed like bumps no revision and refreshes no consumer', () async {
    await primeConsumers();
    final played = snapshot();
    await controller.playTrack(_localTrack('t'));
    await expectAllConsumersRefreshed(played);
    final before = snapshot();
    trackRepo.failUpdateTrack = true;

    await controller.toggleLike();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await pumpEventQueue();

    expect(controller.state.currentTrack?.isLiked, isFalse);
    expect(container.read(libraryRevisionProvider), 1);
    expect(container.read(playHistoryRevisionProvider), 1);
    expect(snapshot(), before);
  });
}
