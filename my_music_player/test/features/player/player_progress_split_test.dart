import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart'
    show PlayerController, playerControllerProvider;
import 'package:my_music_player/shared/playback/player_state.dart';
import 'package:my_music_player/features/player/presentation/providers/player_progress_provider.dart';
import 'package:my_music_player/features/player/presentation/screens/player_screen.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/core/network/api_service.dart';

import '../../helpers/pump_app.dart';
import 'presentation/providers/fakes.dart';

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

/// Controller whose audio player is reachable, so a test can push position
/// ticks through the same stream the real engine uses.
class _ProbePlayerController extends PlayerController {
  _ProbePlayerController(Ref ref, this.audio, PlayerState initial)
      : super(
          audio,
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        ) {
    state = initial;
  }

  final FakeAudioPlayerService audio;

  final List<Duration> seekCalls = [];

  @override
  Future<void> seek(Duration position) {
    seekCalls.add(position);
    return super.seek(position);
  }
}

PlayerState _state({int positionSeconds = 102}) {
  final queue = [_track('v0'), _track('v1')];
  return PlayerState(
    currentTrack: queue.first,
    currentQueue: queue,
    currentIndex: 0,
    isPlaying: true,
    position: Duration(seconds: positionSeconds),
    duration: const Duration(seconds: 230),
  );
}

void main() {
  group('position is separate from PlayerState', () {
    test('a position tick does not notify full player-state listeners',
        () async {
      final audio = FakeAudioPlayerService();
      final container = ProviderContainer(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(audio),
          apiServiceProvider.overrideWithValue(FakeApiService()),
          trackRepositoryProvider.overrideWithValue(FakeTrackRepository()),
          cacheDownloadServiceProvider
              .overrideWithValue(FakeCacheDownloadService()),
          playbackCacheTargetsProvider.overrideWith(
            (ref) => ref.read(cacheDownloadServiceProvider),
          ),
          queueRepositoryProvider.overrideWithValue(FakeQueueRepository()),
          playlistRepositoryProvider
              .overrideWithValue(FakePlaylistRepository()),
          connectivityProvider.overrideWith((ref) => Stream<bool>.value(true)),
          appSettingsProvider.overrideWith(
            (ref) => const Stream<AppSettings>.empty(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final fullStateTicks = <PlayerState>[];
      final progressTicks = <PlayerProgress>[];
      final stateSub = container.listen(
        playerControllerProvider,
        (_, next) => fullStateTicks.add(next),
      );
      addTearDown(stateSub.close);
      final progressSub = container.listen(
        playerProgressProvider,
        (_, next) => progressTicks.add(next),
      );
      addTearDown(progressSub.close);
      await Future<void>.delayed(Duration.zero);
      fullStateTicks.clear();
      progressTicks.clear();

      await audio.player.seek(const Duration(seconds: 12));
      await Future<void>.delayed(Duration.zero);

      expect(
        fullStateTicks,
        isEmpty,
        reason: 'metadata listeners must not rebuild on a position tick',
      );
      expect(progressTicks, isNotEmpty);
      expect(progressTicks.last.position, const Duration(seconds: 12));
    });

    testWidgets('player metadata does not rebuild when position moves',
        (tester) async {
      final audio = FakeAudioPlayerService();
      await pumpApp(
        tester,
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith(
              (ref) => const Stream<AppSettings>.empty(),
            ),
            playerControllerProvider.overrideWith(
              (ref) => _ProbePlayerController(ref, audio, _state()),
            ),
          ],
          child: const PlayerScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final titleBefore = tester.widget<Text>(find.text('Track v0'));
      expect(find.text('1:42'), findsOneWidget);

      await audio.player.seek(const Duration(seconds: 12));
      await tester.pump();

      expect(find.text('0:12'), findsOneWidget);
      final titleAfter = tester.widget<Text>(find.text('Track v0'));
      expect(
        identical(titleBefore, titleAfter),
        isTrue,
        reason: 'the track metadata subtree must not rebuild on a tick',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await audio.disposeFake();
    });

    testWidgets('seek is only sent to the engine when the drag ends',
        (tester) async {
      final audio = FakeAudioPlayerService();
      late _ProbePlayerController controller;
      await pumpApp(
        tester,
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith(
              (ref) => const Stream<AppSettings>.empty(),
            ),
            playerControllerProvider.overrideWith((ref) {
              controller = _ProbePlayerController(ref, audio, _state());
              return controller;
            }),
          ],
          child: const PlayerScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(Slider));
      final gesture = await tester.startGesture(center);
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();

      final dragging = tester.widget<Slider>(find.byType(Slider));
      expect(
        controller.seekCalls,
        isEmpty,
        reason: 'dragging must not seek the engine on every frame',
      );
      final dragLabel = Duration(milliseconds: dragging.value.toInt());
      expect(
        find.text(
            '${dragLabel.inMinutes}:${(dragLabel.inSeconds % 60).toString().padLeft(2, '0')}'),
        findsOneWidget,
        reason: 'the time label follows the finger while dragging',
      );

      await gesture.up();
      await tester.pump();

      expect(controller.seekCalls, hasLength(1));
      expect(controller.seekCalls.single, dragLabel);

      await tester.pumpWidget(const SizedBox.shrink());
      await audio.disposeFake();
    });
  });
}
