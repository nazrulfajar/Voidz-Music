import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show PlayerException;
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/local_proxy_server.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
import 'package:my_music_player/core/network/up_next_track.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/models/queue_item_model.dart';
import 'package:my_music_player/features/player/data/models/queue_state_model.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/features/settings/data/models/app_settings_model.dart';
import 'package:my_music_player/features/settings/presentation/providers/settings_provider.dart';

import 'fakes.dart';

Track _remoteTrack(String id) {
  return Track(
    sourceId: id,
    title: 'Remote $id',
    durationMs: 1000,
    source: TrackSource.youtube,
  );
}

Track _localTrack(String id) {
  return Track(
    sourceId: id,
    title: 'Local $id',
    durationMs: 1000,
    source: TrackSource.local,
    localAudioPath: 'C:/music/$id.mp3',
    isCached: true,
  );
}

class PendingResolve {
  PendingResolve(this.sourceId, this.completer);

  final String sourceId;
  final Completer<Map<String, dynamic>> completer;
}

class PendingTypedResolve {
  PendingTypedResolve(this.sourceId, this.completer);

  final String sourceId;
  final Completer<ResolvedStream> completer;
}

/// Resolves only when the test completes the matching pending future, so
/// completion order is controlled instead of hoped for.
class ControllableApiService extends FakeApiService {
  final List<PendingResolve> pending = [];
  final List<PendingTypedResolve> typedPending = [];

  /// When true, only [resolveStream] answers; the legacy [resolve] fails
  /// loudly so a caller still on the map entry cannot pass by accident.
  bool typedOnly = false;
  int legacyCalls = 0;

  @override
  Future<ResolvedStream> resolveStream(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) {
    if (!typedOnly) {
      return super.resolveStream(
        sourceId,
        source: source,
        quality: quality,
      );
    }
    final completer = Completer<ResolvedStream>();
    typedPending.add(PendingTypedResolve(sourceId, completer));
    return completer.future;
  }

  @override
  Future<Map<String, dynamic>> resolve(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) {
    legacyCalls++;
    if (typedOnly) {
      return Future.error(
        StateError('legacy resolve must not be used in typed mode'),
      );
    }
    final completer = Completer<Map<String, dynamic>>();
    pending.add(PendingResolve(sourceId, completer));
    return completer.future;
  }

  int typedPendingCount(String sourceId) {
    return typedPending
        .where((p) => p.sourceId == sourceId && !p.completer.isCompleted)
        .length;
  }

  void completeTyped(String sourceId, ResolvedStream stream) {
    final p = typedPending.lastWhere(
      (p) => p.sourceId == sourceId && !p.completer.isCompleted,
    );
    p.completer.complete(stream);
  }

  void failTyped(String sourceId, [Object? error]) {
    final p = typedPending.lastWhere(
      (p) => p.sourceId == sourceId && !p.completer.isCompleted,
    );
    p.completer.completeError(error ?? Exception('resolve failed'));
  }

  int pendingCount(String sourceId) {
    return pending
        .where((p) => p.sourceId == sourceId && !p.completer.isCompleted)
        .length;
  }

  void complete(String sourceId, {String? streamUrl}) {
    final p = pending.lastWhere(
      (p) => p.sourceId == sourceId && !p.completer.isCompleted,
    );
    p.completer.complete({
      'stream_url': streamUrl ?? 'https://stream.example/$sourceId',
    });
  }

  void fail(String sourceId) {
    final p = pending.lastWhere(
      (p) => p.sourceId == sourceId && !p.completer.isCompleted,
    );
    p.completer.completeError(Exception('resolve failed'));
  }
}

/// Adds a controllable up-next fetch on top of the resolve control.
class ControllableUpNextApi extends ControllableApiService {
  final List<Completer<List<UpNextTrack>>> upNext = [];

  @override
  Future<List<UpNextTrack>> getUpNext(String videoId) {
    final completer = Completer<List<UpNextTrack>>();
    upNext.add(completer);
    return completer.future;
  }

  void completeUpNext(List<String> ids) {
    upNext.lastWhere((c) => !c.isCompleted).complete([
      for (final id in ids)
        UpNextTrack(sourceId: id, title: 'Auto $id', durationMs: 1000),
    ]);
  }
}

void main() {
  late FakeAudioPlayerService audio;
  late FakeTrackRepository trackRepo;
  late FakeQueueRepository queueRepo;
  late ControllableUpNextApi api;
  late FakePlaylistRepository playlistRepo;
  late FakeCacheDownloadService cacheService;
  late ProviderContainer container;
  late PlayerController controller;

  setUp(() {
    audio = FakeAudioPlayerService();
    trackRepo = FakeTrackRepository();
    queueRepo = FakeQueueRepository();
    api = ControllableUpNextApi();
    playlistRepo = FakePlaylistRepository();
    cacheService = FakeCacheDownloadService();

    container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(audio),
        apiServiceProvider.overrideWithValue(api),
        trackRepositoryProvider.overrideWithValue(trackRepo),
        cacheDownloadServiceProvider.overrideWithValue(cacheService),
        queueRepositoryProvider.overrideWithValue(queueRepo),
        playlistRepositoryProvider.overrideWithValue(playlistRepo),
        connectivityProvider.overrideWith((ref) => Stream<bool>.value(true)),
        appSettingsProvider.overrideWith(
          (ref) => const Stream<AppSettingsModel>.empty(),
        ),
      ],
    );
    controller = container.read(playerControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await audio.disposeFake();
  });

  void seedPersistedQueue({
    required List<Track> tracks,
    required String currentId,
    int positionMs = 0,
  }) {
    for (final track in tracks) {
      trackRepo.tracks[track.sourceId] = track;
    }
    queueRepo.items = [
      for (var position = 0; position < tracks.length; position++)
        QueueItemModel()
          ..queueStateId = 1
          ..trackId = tracks[position].sourceId
          ..originalIndex = position,
    ];
    queueRepo.state = QueueStateModel()
      ..id = 1
      ..currentTrackId = currentId
      ..currentPositionMs = positionMs
      ..shuffleEnabled = false
      ..repeatMode = RepeatMode.off
      ..updatedAt = DateTime(2026, 1, 1);
  }

  /// Plays [id] through the typed-only fake: the initial resolve answers
  /// [ResolvedStream] with fixed metadata and stored headers.
  Future<void> playTypedRemote(String id) async {
    api.typedOnly = true;
    final play = controller.playTrack(_remoteTrack(id));
    await pumpEventQueue();
    api.completeTyped(
      id,
      ResolvedStream(
        streamUrl: 'https://stream.example/$id-initial',
        expiresAt: DateTime.utc(2030, 1, 2, 3, 4, 5),
        format: 'opus',
        bitrateKbps: 96,
        fileSizeBytes: 111,
        headers: const {'User-Agent': 'initial-agent'},
      ),
    );
    await play;
    await pumpEventQueue();
    expect(api.legacyCalls, 0,
        reason: 'typed mode must never fall back to legacy resolve');
  }

  Track expiringTrack(String id) => _remoteTrack(id).copyWith(
        streamUrl: 'https://stream.example/$id?c=VISIONOS',
        streamUrlExpiresAt: DateTime.now().add(const Duration(minutes: 10)),
        audioFormat: 'opus',
        bitrateKbps: 96,
        fileSizeBytes: 111,
      );

  group('playTrack session gate', () {
    test('late resolve of an earlier playTrack does not override the last one',
        () async {
      final first = _remoteTrack('first');
      final second = _remoteTrack('second');

      final firstPlay = controller.playTrack(first);
      await pumpEventQueue();
      final secondPlay = controller.playTrack(second);
      await pumpEventQueue();

      expect(api.pendingCount('first'), 1);
      expect(api.pendingCount('second'), 1);

      // The second selection resolves first, the first one finishes last.
      api.complete('second');
      await secondPlay;

      api.complete('first');
      await firstPlay;

      expect(controller.state.currentTrack?.sourceId, 'second');
      expect(controller.state.currentTrack?.streamUrl,
          'https://stream.example/second');
    });

    test('failed resolve stops the previous audio and drops the failed track',
        () async {
      await controller.playTrack(_localTrack('old'));
      await pumpEventQueue();
      expect(controller.state.currentTrack?.sourceId, 'old');
      expect(controller.state.isPlaying, isTrue);

      final failedPlay = controller.playTrack(_remoteTrack('bad'));
      await pumpEventQueue();
      api.fail('bad');
      await failedPlay;
      await pumpEventQueue();

      expect(audio.stopCalls, greaterThanOrEqualTo(1));
      expect(controller.state.currentTrack?.sourceId, isNot('bad'));
      expect(controller.state.isPlaying, isFalse);
    });
  });

  group('restoreQueueState session gate', () {
    test('a playTrack during restore wins; restore is silent afterwards',
        () async {
      seedPersistedQueue(
        tracks: [_remoteTrack('a'), _remoteTrack('b')],
        currentId: 'a',
        positionMs: 5000,
      );

      final restore = controller.restoreQueueState();
      await pumpEventQueue();
      expect(api.pendingCount('a'), 1);

      await controller.playTrack(_localTrack('user'));
      await pumpEventQueue();
      final startPlaylistBefore = audio.startPlaylistCalls;
      expect(controller.state.currentTrack?.sourceId, 'user');

      // Let the abandoned restore finish resolving its window.
      while (api.pending.any((p) => !p.completer.isCompleted)) {
        final next = api.pending.firstWhere((p) => !p.completer.isCompleted);
        api.complete(next.sourceId);
        await pumpEventQueue();
      }
      await restore;
      await pumpEventQueue();

      expect(controller.state.currentTrack?.sourceId, 'user');
      expect(audio.startPlaylistCalls, startPlaylistBefore);
      expect(audio.player.seekCalls, 0);
    });
  });

  group('skipToQueueItem session gate', () {
    test('late resolve of an earlier skip does not override the last skip',
        () async {
      seedPersistedQueue(
        tracks: [_remoteTrack('a'), _remoteTrack('b'), _remoteTrack('c')],
        currentId: 'a',
      );
      final restore = controller.restoreQueueState();
      await pumpEventQueue();
      while (api.pending.any((p) => !p.completer.isCompleted)) {
        final next = api.pending.firstWhere((p) => !p.completer.isCompleted);
        api.complete(next.sourceId);
        await pumpEventQueue();
      }
      await restore;
      await pumpEventQueue();

      final firstSkip = controller.skipToQueueItem(1);
      await pumpEventQueue();
      final secondSkip = controller.skipToQueueItem(2);
      await pumpEventQueue();

      api.complete('c');
      await secondSkip;
      api.complete('b');
      await firstSkip;
      await pumpEventQueue();

      expect(controller.state.currentTrack?.sourceId, 'c');
    });
  });

  group('dispose gate', () {
    test('a resolve-next that finishes after dispose is dropped', () async {
      final current = _localTrack('current');
      final next = _remoteTrack('next');

      await controller.playTrack(current, queue: [current, next]);
      await pumpEventQueue();

      // resolve-next is now waiting on the API for the next track.
      expect(api.pendingCount('next'), 1);
      final appendCallsBeforeDispose = audio.appendToPlaylistCalls;
      final cacheCallsBeforeDispose = cacheService.setTargetCalls;

      container.dispose();

      api.complete('next');
      await pumpEventQueue();

      expect(audio.appendToPlaylistCalls, appendCallsBeforeDispose,
          reason: 'a disposed controller must not append to the playlist');
      expect(cacheService.setTargetCalls, cacheCallsBeforeDispose,
          reason: 'a disposed controller must not update cache targets');
    });
  });

  group('403 recovery session gate', () {
    test('a slow 403 recovery is discarded after the player is dismissed',
        () async {
      final play = controller.playTrack(_remoteTrack('r'));
      await pumpEventQueue();
      api.complete('r');
      await play;
      await pumpEventQueue();
      expect(controller.state.currentTrack?.sourceId, 'r');

      audio.player.emitPlaybackError(Exception('403 response from stream'));
      await pumpEventQueue();
      expect(api.pendingCount('r'), 1);

      await controller.dismissPlayer();
      api.complete('r');
      await pumpEventQueue();

      expect(audio.player.setAudioSourceCalls, 0);
      expect(audio.player.playCalls, 0);
    });
  });

  group('typed playback errors', () {
    test('a PlayerException with code 403 recovers, other codes do not',
        () async {
      final play = controller.playTrack(_remoteTrack('r'));
      await pumpEventQueue();
      api.complete('r');
      await play;
      await pumpEventQueue();

      audio.player.emitPlaybackError(PlayerException(500, 'server error'));
      await pumpEventQueue();
      expect(api.pendingCount('r'), 0,
          reason: 'a non-403 code must not trigger stream recovery');
      expect(controller.state.error, isA<NetworkFailure>());

      audio.player.emitPlaybackError(PlayerException(403, 'expired'));
      await pumpEventQueue();
      expect(api.pendingCount('r'), 1,
          reason: 'a 403 code triggers exactly one recovery resolve');

      api.complete('r');
      await pumpEventQueue();
    });
  });

  group('proxy re-resolve owner', () {
    test('a re-resolve that outlives its slot does not overwrite the track',
        () async {
      final play = controller.playTrack(_remoteTrack('r'));
      await pumpEventQueue();
      api.complete('r');
      await play;
      await pumpEventQueue();

      final reResolve =
          LocalProxyServer.instance.onResolveExpired!('r', 'http://127.0.0.1');
      await pumpEventQueue();
      expect(api.pendingCount('r'), 1);

      await controller.dismissPlayer();
      api.complete('r');
      expect(await reResolve, isNull,
          reason: 'a dismissed session must not be rewritten by the proxy');
    });
  });

  group('proxy typed re-resolve', () {
    test('uses resolveStream typed fields, stores headers, keeps metadata',
        () async {
      await playTypedRemote('r');
      expect(controller.getHeaders('r'), {'User-Agent': 'initial-agent'});

      final reResolve =
          LocalProxyServer.instance.onResolveExpired!('r', 'http://127.0.0.1');
      await pumpEventQueue();
      expect(api.typedPendingCount('r'), 1);

      api.completeTyped(
        'r',
        ResolvedStream(
          streamUrl: 'https://fresh.example/r',
          expiresAt: DateTime.utc(2031, 2, 3, 4, 5, 6),
          format: 'should-not-apply',
          bitrateKbps: 999,
          fileSizeBytes: 999,
          headers: const {'User-Agent': 'fresh-agent'},
        ),
      );
      final result = await reResolve;
      await pumpEventQueue();

      expect(result?.url, 'https://fresh.example/r');
      expect(result?.headers, {'User-Agent': 'fresh-agent'});
      expect(
          controller.state.currentTrack?.streamUrl, 'https://fresh.example/r');
      expect(controller.state.currentTrack?.streamUrlExpiresAt,
          DateTime.utc(2031, 2, 3, 4, 5, 6));
      // This site only rewrites url+expiry: format/bitrate/size stay.
      expect(controller.state.currentTrack?.audioFormat, 'opus');
      expect(controller.state.currentTrack?.bitrateKbps, 96);
      expect(controller.state.currentTrack?.fileSizeBytes, 111);
      expect(controller.getHeaders('r'), {'User-Agent': 'fresh-agent'});
      expect(api.legacyCalls, 0);
    });

    test('absent headers and expiry stay null and keep stored headers',
        () async {
      await playTypedRemote('r');

      final reResolve =
          LocalProxyServer.instance.onResolveExpired!('r', 'http://127.0.0.1');
      await pumpEventQueue();
      api.completeTyped(
        'r',
        const ResolvedStream(streamUrl: 'https://fresh.example/r2'),
      );
      final result = await reResolve;
      await pumpEventQueue();

      expect(result?.url, 'https://fresh.example/r2');
      expect(result?.headers, isNull);
      expect(
          controller.state.currentTrack?.streamUrl, 'https://fresh.example/r2');
      expect(controller.state.currentTrack?.streamUrlExpiresAt, isNull);
      expect(controller.state.currentTrack?.audioFormat, 'opus');
      expect(controller.state.currentTrack?.bitrateKbps, 96);
      expect(controller.state.currentTrack?.fileSizeBytes, 111);
      expect(controller.getHeaders('r'), {'User-Agent': 'initial-agent'});
      expect(api.legacyCalls, 0);
    });

    test('empty typed stream url returns null and rewrites nothing', () async {
      await playTypedRemote('r');

      final reResolve =
          LocalProxyServer.instance.onResolveExpired!('r', 'http://127.0.0.1');
      await pumpEventQueue();
      api.completeTyped(
        'r',
        const ResolvedStream(
          streamUrl: '',
          headers: {'User-Agent': 'fresh-agent'},
        ),
      );

      expect(await reResolve, isNull);
      await pumpEventQueue();
      expect(controller.state.currentTrack?.streamUrl,
          'https://stream.example/r-initial');
      expect(controller.getHeaders('r'), {'User-Agent': 'initial-agent'});
      expect(api.legacyCalls, 0);
    });

    test('a stale session drops the typed re-resolve', () async {
      await playTypedRemote('r');

      final reResolve =
          LocalProxyServer.instance.onResolveExpired!('r', 'http://127.0.0.1');
      await pumpEventQueue();
      expect(api.typedPendingCount('r'), 1);

      // stop() begins a new session without clearing the queue, so only
      // the session fence can drop the late result.
      await controller.stop();
      api.completeTyped(
        'r',
        const ResolvedStream(
          streamUrl: 'https://fresh.example/r',
          headers: {'User-Agent': 'fresh-agent'},
        ),
      );

      expect(await reResolve, isNull);
      await pumpEventQueue();
      expect(controller.state.currentTrack?.streamUrl,
          'https://stream.example/r-initial');
      expect(controller.getHeaders('r'), {'User-Agent': 'initial-agent'});
      expect(api.legacyCalls, 0);
    });

    test('a cancelled typed re-resolve returns null and rewrites nothing',
        () async {
      await playTypedRemote('r');

      final reResolve =
          LocalProxyServer.instance.onResolveExpired!('r', 'http://127.0.0.1');
      await pumpEventQueue();
      api.failTyped(
        'r',
        DioException(
          requestOptions: RequestOptions(path: '/resolve'),
          type: DioExceptionType.cancel,
        ),
      );

      expect(await reResolve, isNull);
      await pumpEventQueue();
      expect(controller.state.currentTrack?.streamUrl,
          'https://stream.example/r-initial');
      expect(controller.getHeaders('r'), {'User-Agent': 'initial-agent'});
      expect(api.legacyCalls, 0);
    });
  });

  group('pre-refresh typed resolve', () {
    test('uses resolveStream typed fields and ignores headers/metadata',
        () async {
      api.typedOnly = true;
      await controller.playTrack(expiringTrack('p'));
      await pumpEventQueue();

      expect(api.typedPendingCount('p'), 1,
          reason: 'expiring-soon URLs pre-refresh in the background');
      expect(controller.state.currentTrack?.streamUrl, contains('VISIONOS'));

      final freshExpiry = DateTime.utc(2031, 2, 3, 4, 5, 6);
      api.completeTyped(
        'p',
        ResolvedStream(
          streamUrl: 'https://fresh.example/p',
          expiresAt: freshExpiry,
          format: 'should-not-apply',
          bitrateKbps: 999,
          fileSizeBytes: 999,
          headers: const {'User-Agent': 'must-not-store'},
        ),
      );
      await pumpEventQueue();

      expect(controller.state.currentTrack?.sourceId, 'p');
      expect(
          controller.state.currentTrack?.streamUrl, 'https://fresh.example/p');
      expect(controller.state.currentTrack?.streamUrlExpiresAt, freshExpiry);
      // This site only rewrites url+expiry: metadata stays, and its typed
      // headers were never stored (legacy site ignored them too).
      expect(controller.state.currentTrack?.audioFormat, 'opus');
      expect(controller.state.currentTrack?.bitrateKbps, 96);
      expect(controller.state.currentTrack?.fileSizeBytes, 111);
      expect(controller.getHeaders('p'), isNull);
      expect(api.legacyCalls, 0);
    });

    test('a stale session drops the pre-refresh', () async {
      api.typedOnly = true;
      await controller.playTrack(expiringTrack('p'));
      await pumpEventQueue();
      expect(api.typedPendingCount('p'), 1);

      // stop() begins a new session without clearing the queue, so only
      // the session fence can drop the late result.
      await controller.stop();
      api.completeTyped(
        'p',
        ResolvedStream(
          streamUrl: 'https://fresh.example/p',
          expiresAt: DateTime.utc(2031, 2, 3, 4, 5, 6),
        ),
      );
      await pumpEventQueue();

      expect(controller.state.currentTrack?.streamUrl, contains('VISIONOS'));
      expect(api.legacyCalls, 0);
    });

    test('a failed pre-refresh is swallowed and keeps the current url',
        () async {
      api.typedOnly = true;
      await controller.playTrack(expiringTrack('p'));
      await pumpEventQueue();
      expect(api.typedPendingCount('p'), 1);

      api.failTyped('p');
      await pumpEventQueue();

      expect(controller.state.currentTrack?.streamUrl, contains('VISIONOS'));
      expect(api.legacyCalls, 0);
    });
  });

  group('shuffle session', () {
    test('toggling shuffle drops a resolve started for the old order',
        () async {
      final a = _remoteTrack('a');
      final b = _remoteTrack('b');
      final c = _remoteTrack('c');

      final play = controller.playTrack(a, queue: [a, b, c]);
      await pumpEventQueue();
      api.complete('a');
      await play;
      await pumpEventQueue();

      final oldResolve =
          api.pending.firstWhere((p) => !p.completer.isCompleted);

      await controller.toggleShuffle();
      final appendCalls = audio.appendToPlaylistCalls;

      oldResolve.completer
          .complete({'stream_url': 'https://stream.example/old'});
      await pumpEventQueue();

      expect(audio.appendToPlaylistCalls, appendCalls,
          reason: 'the resolve from the pre-shuffle session is dropped');
    });
  });

  group('like toggle', () {
    test('a failed like write rolls the track back', () async {
      trackRepo.failUpdateTrack = true;
      final track = _localTrack('t');
      await controller.playTrack(track);
      await pumpEventQueue();
      expect(controller.state.currentTrack?.isLiked, isFalse);

      await controller.toggleLike();

      expect(controller.state.currentTrack?.isLiked, isFalse,
          reason: 'the optimistic flag is rolled back on a database failure');
      expect(controller.state.currentTrack?.sourceId, 't');
    });
  });

  group('auto-queue retrigger', () {
    test('a fetch that lands after the loop gave up still resolves next',
        () async {
      final a = _remoteTrack('a');
      final b = _remoteTrack('b');

      final play = controller.playTrack(a, queue: [a, b]);
      await pumpEventQueue();
      api.complete('a');
      await play;
      await pumpEventQueue();
      expect(api.pendingCount('b'), 1);

      // The auto fetch was started fire-and-forget while b resolved.
      api.complete('b');
      await pumpEventQueue();

      api.completeUpNext(['c']);
      await pumpEventQueue();

      expect(api.pendingCount('c'), 1,
          reason: 'a fetch that adds tracks must trigger resolve-next again');
    });
  });
}
