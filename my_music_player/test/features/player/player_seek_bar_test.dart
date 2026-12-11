import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/theme/app_colors.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart'
    show PlayerController, playerControllerProvider;
import 'package:my_music_player/shared/playback/player_state.dart';
import 'package:my_music_player/features/player/presentation/widgets/player_seek_bar.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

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

/// Controller whose seek calls are observable, mirroring
/// `player_progress_split_test`.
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

PlayerState _state() {
  final queue = [_track('v0'), _track('v1')];
  return PlayerState(
    currentTrack: queue.first,
    currentQueue: queue,
    currentIndex: 0,
    isPlaying: true,
    position: const Duration(seconds: 102),
    duration: const Duration(seconds: 230),
  );
}

Future<_ProbePlayerController> _pumpSeekBar(
  WidgetTester tester,
  FakeAudioPlayerService audio,
) async {
  late _ProbePlayerController controller;
  await pumpApp(
    tester,
    ProviderScope(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(audio),
        apiServiceProvider.overrideWithValue(FakeApiService()),
        trackRepositoryProvider.overrideWithValue(FakeTrackRepository()),
        cacheDownloadServiceProvider
            .overrideWithValue(FakeCacheDownloadService()),
        playerControllerProvider.overrideWith((ref) {
          controller = _ProbePlayerController(ref, audio, _state());
          return controller;
        }),
      ],
      child: const Scaffold(
        body: PlayerSeekBar(tokens: AppColors.dark),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  testWidgets('renders position, duration and seek semantics', (tester) async {
    final audio = FakeAudioPlayerService();
    await _pumpSeekBar(tester, audio);

    expect(find.text('1:42'), findsOneWidget);
    expect(find.text('3:50'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(
      tester.getSize(find.byType(Slider)).height,
      greaterThanOrEqualTo(48),
    );

    final data = tester.getSemantics(find.byType(Slider)).getSemanticsData();
    expect(data.label, 'Song position');
    expect(data.value, '1:42 / 3:50');

    await tester.pumpWidget(const SizedBox.shrink());
    await audio.disposeFake();
  });

  testWidgets('drag preview follows finger, seek commits on release',
      (tester) async {
    final audio = FakeAudioPlayerService();
    final controller = await _pumpSeekBar(tester, audio);

    final center = tester.getCenter(find.byType(Slider));
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();

    expect(
      controller.seekCalls,
      isEmpty,
      reason: 'dragging must not seek the engine on every frame',
    );
    final dragging = tester.widget<Slider>(find.byType(Slider));
    final dragPosition = Duration(milliseconds: dragging.value.toInt());
    final label =
        '${dragPosition.inMinutes}:${(dragPosition.inSeconds % 60).toString().padLeft(2, '0')}';
    expect(find.text(label), findsOneWidget);

    await gesture.up();
    await tester.pump();

    expect(controller.seekCalls, hasLength(1));
    expect(controller.seekCalls.single, dragPosition);

    await tester.pumpWidget(const SizedBox.shrink());
    await audio.disposeFake();
  });
}
