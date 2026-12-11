import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/domain/audio/playback_engine.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import 'fakes.dart';

void main() {
  test('PlaybackEngine exposes the used player surface without .player',
      () async {
    final fake = FakeAudioPlayerService();
    addTearDown(fake.disposeFake);
    final PlaybackEngine engine = fake;

    fake.player.setSequenceLength(3, initialIndex: 1);

    expect(engine.sequenceLength, 3);
    expect(engine.sequenceIndex, 1);
    expect(engine.currentIndex, 1);
    expect(engine.hasNext, isTrue);
    expect(engine.hasPrevious, isTrue);
    expect(engine.position, Duration.zero);

    await engine.seekToNext();
    expect(engine.currentIndex, 2);
    expect(engine.hasNext, isFalse);

    await engine.seekToPrevious();
    expect(engine.currentIndex, 1);
    expect(fake.player.seekToPreviousCalls, 1);

    await engine.seek(const Duration(seconds: 12));
    expect(engine.position, const Duration(seconds: 12));

    final handle = engine.createAudioSourceForTrack(
      const Track(
        sourceId: 'x',
        title: 'X',
        durationMs: 1000,
        source: TrackSource.youtube,
        streamUrl: 'https://s/x',
      ),
    );
    await engine.setAudioSource(handle);
    expect(fake.player.setAudioSourceCalls, 1);

    final playing = expectLater(engine.playingStream, emits(true));
    fake.player.setPlaying(true);
    await playing;

    final duration = expectLater(
      engine.durationStream,
      emits(const Duration(seconds: 230)),
    );
    fake.player.emitDuration(const Duration(seconds: 230));
    await duration;

    await engine.pauseForSleepTimer();
    expect(fake.player.pauseCalls, 1);
  });
}
