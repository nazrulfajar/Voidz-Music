import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart'
    hide PlayerState;
import 'package:my_music_player/main.dart' show playbackSeamOverrides;
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';
import 'package:my_music_player/shared/playback/player_state.dart';

import '../../features/player/presentation/providers/fakes.dart';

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
  _RecordingPlayerController(Ref ref)
      : super(
          FakeAudioPlayerService(),
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        ) {
    state = PlayerState(currentTrack: _track('initial'));
  }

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

    setUp(() {
      container = ProviderContainer(
        overrides: [
          playerControllerProvider.overrideWith(
            (ref) => _RecordingPlayerController(ref),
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

    test('seam providers stay unbound without production overrides', () {
      final bare = ProviderContainer();
      addTearDown(bare.dispose);
      expect(
        () => bare.read(playbackStateProvider),
        throwsA(isA<UnimplementedError>()),
      );
      expect(
        () => bare.read(playbackCommandsProvider),
        throwsA(isA<UnimplementedError>()),
      );
      expect(
        () => bare.read(playbackHeadersProvider),
        throwsA(isA<UnimplementedError>()),
      );
    });
  });
}
