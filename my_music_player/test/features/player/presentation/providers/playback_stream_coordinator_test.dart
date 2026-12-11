import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/domain/queue/play_queue.dart';
import 'package:my_music_player/features/player/presentation/providers/playback_stream_coordinator.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import 'fakes.dart';

Track _track(String id) => Track(
      sourceId: id,
      title: 'Track $id',
      durationMs: 1000,
      source: TrackSource.youtube,
    );

PlayQueue _queue(List<Track> tracks, {required int current}) {
  final queue = PlayQueue()..start(tracks[current], queue: tracks);
  queue.select(current);
  return queue;
}

SequenceState _sequenceWithTag(Object? tag) => SequenceState(
      [
        AudioSource.uri(Uri.parse('https://example.com/a.mp3'), tag: tag),
      ],
      0,
      const [0],
      false,
      LoopMode.off,
    );

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

/// Direct seam harness: PlaybackStreamCoordinator behind its public
/// interface, backed by the in-memory fake audio service (the playback
/// engine port). Callbacks only record; [queue] and [repeatMode] are
/// plain fields the coordinator reads per event through its getters,
/// exactly like the controller supplies the live queue/repeat state.
class _Harness {
  final FakeAudioPlayerService audio = FakeAudioPlayerService();
  PlayQueue queue =
      _queue([_track('t0'), _track('t1'), _track('t2')], current: 0);
  RepeatMode repeatMode = RepeatMode.off;
  final List<bool> playing = [];
  final List<RepeatMode> repeatModes = [];
  final List<Object> errors = [];
  final List<Track> changed = [];

  late final PlaybackStreamCoordinator coordinator = PlaybackStreamCoordinator(
    audio: audio,
    onPlaying: playing.add,
    onRepeatMode: repeatModes.add,
    currentRepeatMode: () => repeatMode,
    onPlaybackError: errors.add,
    currentQueue: () => queue,
    onTrackChanged: (track) async => changed.add(track),
  );

  Future<void> dispose() async {
    coordinator.dispose();
    await audio.disposeFake();
  }
}

void main() {
  late _Harness harness;

  setUp(() {
    harness = _Harness();
    // Touch the coordinator so its subscriptions are live.
    harness.coordinator;
  });

  tearDown(() => harness.dispose());

  group('PlaybackStreamCoordinator', () {
    test('forwards playing events to the callback', () async {
      harness.audio.player.setPlaying(true);
      await _flush();
      harness.audio.player.setPlaying(false);
      await _flush();

      expect(harness.playing, [true, false]);
    });

    test('maps loop mode events to repeat modes', () async {
      harness.audio.player.setLoopModeValue(LoopMode.one);
      harness.audio.player.setLoopModeValue(LoopMode.all);
      harness.audio.player.setLoopModeValue(LoopMode.off);
      await _flush();

      expect(
        harness.repeatModes,
        [RepeatMode.one, RepeatMode.all, RepeatMode.off],
      );
    });

    test('repeat-one restart fires once per completed event at zero', () async {
      harness.repeatMode = RepeatMode.one;

      harness.audio.player.setProcessingState(ProcessingState.completed);
      await _flush();
      expect(harness.audio.player.seekCalls, 1);
      expect(harness.audio.playCalls, 1);

      harness.audio.player.setProcessingState(ProcessingState.completed);
      await _flush();
      expect(harness.audio.player.seekCalls, 2);
      expect(harness.audio.playCalls, 2);
    });

    test('no repeat-one restart when not completed', () async {
      harness.repeatMode = RepeatMode.one;

      harness.audio.player.setProcessingState(ProcessingState.ready);
      await _flush();

      expect(harness.audio.player.seekCalls, 0);
      expect(harness.audio.playCalls, 0);
    });

    test('no repeat-one restart when repeat is not one', () async {
      for (final mode in [RepeatMode.off, RepeatMode.all]) {
        harness.repeatMode = mode;
        harness.audio.player.setProcessingState(ProcessingState.completed);
        await _flush();
        expect(harness.audio.player.seekCalls, 0, reason: '$mode');
        expect(harness.audio.playCalls, 0, reason: '$mode');
      }
    });

    test('no repeat-one restart when position is not zero', () async {
      harness.repeatMode = RepeatMode.one;
      await harness.audio.player.seek(const Duration(seconds: 5));
      harness.audio.player.seekCalls = 0;
      harness.audio.playCalls = 0;

      harness.audio.player.setProcessingState(ProcessingState.completed);
      await _flush();

      expect(harness.audio.player.seekCalls, 0);
      expect(harness.audio.playCalls, 0);
    });

    test('forwards playback errors to the callback', () async {
      final sent = Exception('stream boom');

      harness.audio.player.emitPlaybackError(sent);
      await _flush();

      expect(harness.errors, hasLength(1));
      expect(identical(harness.errors.single, sent), isTrue);
    });

    test('ignores null, sourceless and non-MediaItem sequence states',
        () async {
      harness.audio.player.emitSequenceState(null);
      harness.audio.player.emitSequenceState(
        SequenceState(const [], 0, const [], false, LoopMode.off),
      );
      harness.audio.player.emitSequenceState(_sequenceWithTag('plain-tag'));
      harness.audio.player.emitSequenceState(_sequenceWithTag(null));
      await _flush();

      expect(harness.changed, isEmpty);
      expect(harness.queue.currentIndex, 0);
    });

    test('ignores sequence states for current or unknown tracks', () async {
      harness.audio.player.emitSequenceState(
          _sequenceWithTag(const MediaItem(id: 't0', title: 't0')));
      harness.audio.player.emitSequenceState(
        _sequenceWithTag(const MediaItem(id: 'missing', title: 'missing')),
      );
      await _flush();

      expect(harness.changed, isEmpty);
      expect(harness.queue.currentIndex, 0);
    });

    test('changed sequence index selects in the current queue', () async {
      // Restore/play replaces the queue instance; the coordinator must
      // read the replacement through its per-event getter.
      harness.queue =
          _queue([_track('r0'), _track('r1'), _track('r2')], current: 0);

      harness.audio.player.emitSequenceState(
          _sequenceWithTag(const MediaItem(id: 'r2', title: 'r2')));
      await _flush();

      expect(harness.queue.currentIndex, 2);
      expect(harness.queue.currentTrack?.sourceId, 'r2');
      expect(harness.changed.map((t) => t.sourceId), ['r2']);
    });

    test('dispose stops all events', () async {
      harness.audio.player.setPlaying(true);
      await _flush();
      expect(harness.playing, [true]);

      harness.coordinator.dispose();
      harness.repeatMode = RepeatMode.one;
      harness.audio.player.setPlaying(false);
      harness.audio.player.setLoopModeValue(LoopMode.one);
      harness.audio.player.setProcessingState(ProcessingState.completed);
      harness.audio.player.emitPlaybackError(Exception('late'));
      harness.audio.player.emitSequenceState(
          _sequenceWithTag(const MediaItem(id: 't2', title: 't2')));
      await _flush();

      expect(harness.playing, [true]);
      expect(harness.repeatModes, isEmpty);
      expect(harness.errors, isEmpty);
      expect(harness.changed, isEmpty);
      expect(harness.queue.currentIndex, 0);
      expect(harness.audio.player.seekCalls, 0);
      expect(harness.audio.playCalls, 0);
    });
  });
}
