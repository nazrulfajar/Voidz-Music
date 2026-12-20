import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/domain/queue/play_queue.dart';
import 'package:my_music_player/features/player/presentation/providers/auto_queue_appender.dart';
import 'package:my_music_player/features/player/presentation/providers/upcoming_window.dart';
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

/// Direct seam harness: UpcomingWindow behind its public interface, backed
/// by the in-memory fake audio service (the window-audio port) and a
/// scripted resolve adapter. The controller session token is mirrored
/// with a plain counter: [beginSession] resets the window exactly like
/// PlayerController._beginSession does.
class _Harness {
  _Harness({required Future<Track?> Function(Track) resolveTrack})
      : _resolveTrack = resolveTrack;

  final Future<Track?> Function(Track) _resolveTrack;
  final FakeAudioPlayerService audio = FakeAudioPlayerService();
  final List<String> headerCalls = [];
  final List<String> failureMessages = [];
  final List<Duration> delays = [];
  int session = 0;
  int queueChangedCalls = 0;
  int cacheCalls = 0;

  late final UpcomingWindow window = UpcomingWindow(
    audio: audio,
    autoQueueAppender: AutoQueueAppender(apiService: FakeApiService()),
    resolveTrack: _resolveTrack,
    headersFor: (sourceId) {
      headerCalls.add(sourceId);
      return const {'x': 'y'};
    },
    onQueueChanged: () => queueChangedCalls++,
    onCacheTargets: () => cacheCalls++,
    onResolveFailure: (failure) => failureMessages.add(failure.message),
    delay: (duration) async => delays.add(duration),
  );

  Future<void> run(PlayQueue queue) => window.resolveAndAppendNext(
        queue: queue,
        sessionIdOf: () => session,
        isStale: (sessionId) => sessionId != session,
        isDisposed: () => false,
      );

  void beginSession() {
    session++;
    window.resetSession();
  }
}

void main() {
  group('UpcomingWindow resolve loop', () {
    test('repeat-all wraps user tracks only and never appends auto tracks',
        () async {
      final resolved = <String>[];
      final harness = _Harness(
        resolveTrack: (track) async {
          resolved.add(track.sourceId);
          return track.copyWith(streamUrl: 'https://s/${track.sourceId}');
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue(
        [_track('u0'), _track('u1'), _track('u2')],
        current: 2,
      );
      queue.appendAuto([_track('a0'), _track('a1')]);
      queue.cycleRepeat(); // off -> all
      harness.audio.player.setSequenceLength(1);
      harness.window.syncAnchor(queue);

      await harness.run(queue);

      expect(resolved, ['u0', 'u1'],
          reason: 'repeat-all wraps from the last user track to the first');
      expect(
        harness.audio.appendedTracks.map((t) => t.sourceId),
        ['u0', 'u1'],
      );
      expect(harness.headerCalls, ['u0', 'u1']);
      expect(harness.failureMessages, isEmpty);
      expect(harness.cacheCalls, 2);
      expect(queue.length, 5);
      expect(queue.trackAt(0)?.streamUrl, 'https://s/u0');
      expect(queue.trackAt(1)?.streamUrl, 'https://s/u1');
      expect(queue.trackAt(3)?.streamUrl, isNull,
          reason: 'auto tracks are never resolved/appended by the wrap');
      expect(queue.trackAt(4)?.streamUrl, isNull);
    });

    test('a new session after hitting the failure cap can resolve again',
        () async {
      final resolved = <String>[];
      var phase = 0;
      var phaseOneCalls = 0;
      final harness = _Harness(
        resolveTrack: (track) async {
          resolved.add(track.sourceId);
          if (phase == 0) return null;
          phaseOneCalls++;
          if (phaseOneCalls == 1) return null;
          return track.copyWith(streamUrl: 'https://s/${track.sourceId}');
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue(
        [_track('c'), _track('n1'), _track('n2'), _track('n3'), _track('n4')],
        current: 0,
      );
      harness.audio.player.setSequenceLength(1);
      harness.window.syncAnchor(queue);

      // First session: every resolve fails. The loop drops n1/n2 after
      // 2s delays, then hits the cap of 3 on n3 and reports once.
      await harness.run(queue);
      await pumpEventQueue();

      expect(resolved, ['n1', 'n2', 'n3']);
      expect(harness.failureMessages, ['3 tracks failed to resolve']);
      expect(harness.delays,
          [const Duration(seconds: 2), const Duration(seconds: 2)]);
      expect(queue.tracks.map((t) => t.sourceId), ['c', 'n3', 'n4']);

      // New session: the counter resets, so a single failure is tolerated
      // (track dropped, no new typed failure) and the next track appends.
      phase = 1;
      harness.beginSession();
      await harness.run(queue);
      await pumpEventQueue();

      expect(resolved, ['n1', 'n2', 'n3', 'n3', 'n4']);
      expect(harness.failureMessages, ['3 tracks failed to resolve'],
          reason: 'resetting the session clears the consecutive counter');
      expect(
        harness.audio.appendedTracks.map((t) => t.sourceId),
        ['n4'],
      );
      expect(queue.tracks.map((t) => t.sourceId), ['c', 'n4']);
    });

    test(
        'negative anchor after shuffle: a stale resolve appends nothing and '
        'a retrigger while pending starts no duplicate loop', () async {
      final completers = <Completer<Track?>>[];
      var resolveCalls = 0;
      final harness = _Harness(
        resolveTrack: (track) {
          resolveCalls++;
          if (resolveCalls <= 2) {
            final completer = Completer<Track?>();
            completers.add(completer);
            return completer.future;
          }
          return Future.value(
            track.copyWith(streamUrl: 'https://s/${track.sourceId}'),
          );
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue(
        [_track('a'), _track('b'), _track('c'), _track('d')],
        current: 1,
      );
      // Player still sits on its 3rd source while the queue current is the
      // 2nd entry (e.g. just after shuffle ON): the anchor goes negative.
      harness.audio.player.setSequenceLength(3, initialIndex: 2);
      harness.window.syncAnchor(queue);
      expect(harness.window.windowStartQueueIndex, -1);

      // Shrink the player window without re-syncing the anchor, as the
      // controller would after clearing upcoming sources.
      harness.audio.player.setSequenceLength(1);

      final firstLoop = harness.run(queue);
      await pumpEventQueue();
      expect(resolveCalls, 1);
      expect(completers, hasLength(1));

      // New session owns the queue now; its loop resolves the same slot.
      harness.beginSession();
      final secondLoop = harness.run(queue);
      await pumpEventQueue();
      expect(resolveCalls, 2);

      // The stale first resolve lands: fenced after the await, so it must
      // neither replace the queue track nor append to the player window.
      completers[0].complete(
        queue.trackAt(0)!.copyWith(streamUrl: 'https://old/a'),
      );
      await pumpEventQueue();
      expect(harness.audio.appendedTracks, isEmpty);
      expect(queue.trackAt(0)?.streamUrl, isNull);

      // A retrigger while the new loop is pending only marks the pass;
      // it must not start a second concurrent loop for the same session.
      final retrigger = harness.run(queue);
      await pumpEventQueue();
      expect(resolveCalls, 2);

      completers[1].complete(
        queue.trackAt(0)!.copyWith(streamUrl: 'https://new/a'),
      );
      await secondLoop;
      await firstLoop;
      await retrigger;
      await pumpEventQueue();

      expect(
        harness.audio.appendedTracks.map((t) => t.sourceId),
        ['a', 'b'],
        reason: 'each upcoming track is appended exactly once',
      );
      expect(queue.trackAt(0)?.streamUrl, 'https://new/a');
      expect(harness.failureMessages, isEmpty);
    });
  });
}
