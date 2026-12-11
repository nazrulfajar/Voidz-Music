import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart'
    show PlayerController, playerControllerProvider;
import 'package:my_music_player/shared/playback/player_state.dart';
import 'package:my_music_player/features/player/presentation/widgets/mini_player.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/widgets/glass_surface.dart';

import '../../helpers/pump_app.dart';
import 'presentation/providers/fakes.dart';

const _track = Track(
  sourceId: 'v0',
  title: 'Track',
  artist: 'Artist',
  durationMs: 200000,
  source: TrackSource.youtube,
);

class _StubPlayerController extends PlayerController {
  _StubPlayerController(Ref ref)
      : super(
          FakeAudioPlayerService(),
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        ) {
    state = PlayerState(
      currentTrack: _track,
      currentQueue: [_track],
      currentIndex: 0,
      position: const Duration(seconds: 10),
      duration: const Duration(seconds: 200),
    );
  }
}

Widget _app() => ProviderScope(
      overrides: [
        playerControllerProvider.overrideWith(
          (ref) => _StubPlayerController(ref),
        ),
      ],
      child: const MiniPlayer(),
    );

void main() {
  testWidgets('keeps the 360dp portrait width unchanged', (tester) async {
    await pumpApp(tester, _app());
    final width = tester.getSize(find.byType(GlassSurface)).width;
    expect(width, 360 - 32);
  });

  testWidgets('follows the shell width in landscape instead of 420',
      (tester) async {
    await pumpApp(
      tester,
      _app(),
      surfaceSize: const Size(915, 412),
    );
    final width = tester.getSize(find.byType(GlassSurface)).width;
    expect(width, 915 - 32);
    expect(width, greaterThan(420));
  });
}
