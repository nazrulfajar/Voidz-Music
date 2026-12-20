import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/features/player/presentation/providers/player_progress_provider.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';
import 'package:my_music_player/shared/playback/player_state.dart';

import '../../features/player/presentation/providers/fakes.dart';

class _RecordingPlaylistRepository extends FakePlaylistRepository {
  final recordedSourceIds = <String>[];

  @override
  Future<Either<Failure, void>> addToPlayHistory(String trackSourceId) async {
    recordedSourceIds.add(trackSourceId);
    return const Right(null);
  }
}

Track _track(String id) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    artist: 'Artist',
    album: 'Album',
    durationMs: 230000,
    source: TrackSource.youtube,
  );
}

/// Records through the real controller surface without touching
/// just_audio, in the stub shape existing harnesses already use to
/// override `playerControllerProvider`.
class _RecordingPlayerController extends PlayerController {
  _RecordingPlayerController(Ref ref, this.audio)
      : super(
          audio,
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        ) {
    state = PlayerState(
      currentTrack: _track('initial'),
      position: const Duration(seconds: 3),
      duration: const Duration(seconds: 180),
    );
  }

  final FakeAudioPlayerService audio;

  Track? playedTrack;
  List<Track>? playedQueue;
  Track? queuedTrack;
  bool? queuedPlayNext;
  int togglePlayPauseCalls = 0;
  Duration? seekPosition;
  String? headersSourceId;

  @override
  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    playedTrack = track;
    playedQueue = queue;
    state = state.copyWith(
      currentTrack: track,
      currentQueue: queue ?? [track],
      currentIndex: 0,
      isPlaying: true,
    );
  }

  @override
  Future<void> addToQueue(Track track, {bool playNext = false}) async {
    queuedTrack = track;
    queuedPlayNext = playNext;
  }

  @override
  Future<void> togglePlayPause() async {
    togglePlayPauseCalls++;
    state = state.copyWith(isPlaying: !state.isPlaying);
  }

  @override
  Future<void> seek(Duration position) async {
    seekPosition = position;
  }

  @override
  Map<String, String>? getHeaders(String sourceId) {
    headersSourceId = sourceId;
    return {'x-test-headers': sourceId};
  }
}

void main() {
  group('shared playback seam', () {
    late ProviderContainer container;
    late _RecordingPlayerController stub;
    late FakeAudioPlayerService audio;

    setUp(() {
      audio = FakeAudioPlayerService();
      container = ProviderContainer(
        overrides: [
          playerControllerProvider.overrideWith(
            (ref) => _RecordingPlayerController(ref, audio),
          ),
          ...playbackSeamOverrides,
        ],
      );
      addTearDown(container.dispose);
      stub = container.read(playerControllerProvider.notifier)
          as _RecordingPlayerController;
    });

    test('state seam is the identical instance the controller owns', () {
      expect(
        identical(
          container.read(playbackStateProvider),
          container.read(playerControllerProvider),
        ),
        isTrue,
      );
    });

    test('state seam notifies exactly when the controller notifies', () async {
      final seamTicks = <PlayerState>[];
      final ownerTicks = <PlayerState>[];
      final seamSub = container.listen(
        playbackStateProvider,
        (_, next) => seamTicks.add(next),
      );
      final ownerSub = container.listen(
        playerControllerProvider,
        (_, next) => ownerTicks.add(next),
      );
      addTearDown(seamSub.close);
      addTearDown(ownerSub.close);
      await Future<void>.delayed(Duration.zero);
      seamTicks.clear();
      ownerTicks.clear();

      final track = _track('next');
      await container
          .read(playbackCommandsProvider)
          .playTrack(track, queue: [track]);
      await Future<void>.delayed(Duration.zero);

      expect(ownerTicks, hasLength(1));
      expect(seamTicks, hasLength(ownerTicks.length));
      expect(identical(seamTicks.single, ownerTicks.single), isTrue);
      expect(seamTicks.single.currentTrack?.sourceId, 'next');
      expect(
        identical(
          container.read(playbackStateProvider),
          container.read(playerControllerProvider),
        ),
        isTrue,
      );
    });

    test('commands seam delegates to the same controller instance', () async {
      final PlaybackCommands commands =
          container.read(playbackCommandsProvider);
      expect(
        identical(commands, container.read(playerControllerProvider.notifier)),
        isTrue,
      );

      final track = _track('queued');
      final queue = [_track('a'), track];
      await commands.playTrack(track, queue: queue);
      await commands.addToQueue(track, playNext: true);
      await commands.togglePlayPause();
      await commands.seek(const Duration(seconds: 42));

      expect(stub.playedTrack?.sourceId, 'queued');
      expect(stub.playedQueue?.map((t) => t.sourceId), ['a', 'queued']);
      expect(stub.queuedTrack?.sourceId, 'queued');
      expect(stub.queuedPlayNext, isTrue);
      expect(stub.togglePlayPauseCalls, 1);
      expect(stub.seekPosition, const Duration(seconds: 42));
    });

    test('headers seam delegates to the same controller instance', () {
      final headers = container.read(playbackHeadersProvider);
      expect(headers('abc'), {'x-test-headers': 'abc'});
      expect(stub.headersSourceId, 'abc');
    });

    test(
        'progress seam is the identical instance '
        'playerProgressProvider owns', () {
      final seam = container.read(playbackProgressProvider);
      final internal = container.read(playerProgressProvider);

      expect(identical(seam, internal), isTrue);
      // Restore fallback: before the first engine tick the snapshot kept
      // in PlayerState (3s / 180s above) is what progress renders.
      expect(seam.position, const Duration(seconds: 3));
      expect(seam.duration, const Duration(seconds: 180));
    });

    test(
        'progress seam notifies exactly when '
        'playerProgressProvider notifies', () async {
      final seamTicks = <PlayerProgress>[];
      final internalTicks = <PlayerProgress>[];
      final seamSub = container.listen(
        playbackProgressProvider,
        (_, next) => seamTicks.add(next),
      );
      final internalSub = container.listen(
        playerProgressProvider,
        (_, next) => internalTicks.add(next),
      );
      addTearDown(seamSub.close);
      addTearDown(internalSub.close);
      await Future<void>.delayed(Duration.zero);
      seamTicks.clear();
      internalTicks.clear();

      await audio.player.seek(const Duration(seconds: 12));
      await Future<void>.delayed(Duration.zero);
      audio.player.emitDuration(const Duration(seconds: 230));
      // The filtered duration stream needs a few turns to reach listeners.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(internalTicks, isNotEmpty);
      expect(seamTicks, hasLength(internalTicks.length));
      for (var i = 0; i < internalTicks.length; i++) {
        expect(identical(seamTicks[i], internalTicks[i]), isTrue);
      }
      expect(seamTicks.last.position, const Duration(seconds: 12));
      expect(seamTicks.last.duration, const Duration(seconds: 230));
      expect(
        identical(
          container.read(playbackProgressProvider),
          container.read(playerProgressProvider),
        ),
        isTrue,
      );
    });

    test('history sink seam delegates once with the source id', () async {
      final playlistRepo = _RecordingPlaylistRepository();
      final bare = ProviderContainer(
        overrides: [
          playlistRepositoryProvider.overrideWithValue(playlistRepo),
          ...playbackSeamOverrides,
        ],
      );
      addTearDown(bare.dispose);

      await bare.read(playHistorySinkProvider)('source-1');

      expect(playlistRepo.recordedSourceIds, ['source-1']);
    });

    test('seam providers stay unbound without production overrides', () {
      final bare = ProviderContainer();
      addTearDown(bare.dispose);
      expect(
        () => bare.read(playbackStateProvider),
        throwsA(isA<ProviderException>()
            .having((e) => e.exception, 'cause', isA<UnimplementedError>())),
      );
      expect(
        () => bare.read(playbackCommandsProvider),
        throwsA(isA<ProviderException>()
            .having((e) => e.exception, 'cause', isA<UnimplementedError>())),
      );
      expect(
        () => bare.read(playbackHeadersProvider),
        throwsA(isA<ProviderException>()
            .having((e) => e.exception, 'cause', isA<UnimplementedError>())),
      );
      expect(
        () => bare.read(playbackProgressProvider),
        throwsA(isA<ProviderException>()
            .having((e) => e.exception, 'cause', isA<UnimplementedError>())),
      );
      expect(
        () => bare.read(playHistorySinkProvider),
        throwsA(isA<ProviderException>()
            .having((e) => e.exception, 'cause', isA<UnimplementedError>())),
      );
    });
  });
}
