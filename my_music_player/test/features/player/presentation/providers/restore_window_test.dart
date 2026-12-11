import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/domain/audio/playback_engine.dart';
import 'package:my_music_player/features/player/domain/queue/play_queue.dart';
import 'package:my_music_player/features/player/presentation/providers/restore_window.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import 'fakes.dart';

Track _track(
  String id, {
  String? streamUrl,
  bool isCached = false,
  String? localAudioPath,
}) =>
    Track(
      sourceId: id,
      title: 'Track $id',
      durationMs: 1000,
      source: TrackSource.youtube,
      streamUrl: streamUrl,
      isCached: isCached,
      localAudioPath: localAudioPath,
    );

PlayQueue _queue(List<Track> tracks, {required int current}) {
  final queue = PlayQueue()..start(tracks[current], queue: tracks);
  queue.select(current);
  return queue;
}

class _RecordingAudio extends FakeAudioPlayerService {
  final createdUrls = <String>[];
  final createdIsLocal = <bool>[];

  @override
  PlaybackSourceHandle createAudioSourceForTrack(
    Track track, {
    Map<String, String>? headers,
  }) {
    final isLocal = track.isCached && track.localAudioPath != null;
    createdUrls.add(isLocal ? track.localAudioPath! : (track.streamUrl ?? ''));
    createdIsLocal.add(isLocal);
    return super.createAudioSourceForTrack(track, headers: headers);
  }
}

/// Direct seam harness: RestoreWindow behind its public interface,
/// backed by the in-memory fake audio service and a scripted resolve
/// adapter. Session currency is a plain flag the resolve script can
/// flip mid-await, mirroring PlayerController's session token.
class _Harness {
  _Harness({required Future<Track?> Function(Track) resolveTrack})
      : _resolveTrack = resolveTrack;

  final Future<Track?> Function(Track) _resolveTrack;
  final _RecordingAudio audio = _RecordingAudio();
  final List<String> headerCalls = [];
  bool current = true;

  late final RestoreWindow builder = RestoreWindow(
    audio: audio,
    resolveTrack: _resolveTrack,
    headersFor: (sourceId) {
      headerCalls.add(sourceId);
      return const {'x': 'y'};
    },
  );

  Future<RestoreWindowResult?> build(PlayQueue queue) => builder.build(
        queue: queue,
        isCurrent: () => current,
      );
}

void main() {
  group('RestoreWindow build', () {
    test('builds prev+current+next+next2 with current as initial index',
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
        [_track('t0'), _track('t1'), _track('t2'), _track('t3'), _track('t4')],
        current: 2,
      );

      final result = await harness.build(queue);

      expect(result, isNotNull);
      expect(result!.usedFallback, isFalse);
      expect(result.initialIndex, 1);
      expect(resolved, ['t1', 't2', 't3', 't4'],
          reason: 'only the window around current is resolved');
      expect(harness.audio.createdUrls, [
        'https://s/t1',
        'https://s/t2',
        'https://s/t3',
        'https://s/t4',
      ]);
      expect(result.sources, hasLength(4));
      expect(harness.headerCalls, ['t1', 't2', 't3', 't4']);
      expect(queue.trackAt(0)?.streamUrl, isNull,
          reason: 'outside the window the queue entry is untouched');
      expect(queue.trackAt(1)?.streamUrl, 'https://s/t1');
      expect(queue.trackAt(2)?.streamUrl, 'https://s/t2');
      expect(queue.trackAt(4)?.streamUrl, 'https://s/t4');
    });

    test('trims the window at both queue edges', () async {
      Future<(List<String>, int, int)> runCase(int current) async {
        final harness = _Harness(
          resolveTrack: (track) async =>
              track.copyWith(streamUrl: 'https://s/${track.sourceId}'),
        );
        addTearDown(harness.audio.disposeFake);
        final queue = _queue(
          [_track('a'), _track('b'), _track('c')],
          current: current,
        );
        final result = await harness.build(queue);
        return (
          harness.audio.createdUrls,
          result!.initialIndex,
          result.sources.length,
        );
      }

      final first = await runCase(0);
      expect(first.$1, ['https://s/a', 'https://s/b', 'https://s/c']);
      expect(first.$2, 0);
      expect(first.$3, 3);
      final last = await runCase(2);
      expect(last.$1, ['https://s/b', 'https://s/c']);
      expect(last.$2, 1);
      expect(last.$3, 2);
    });

    test('non-current cached tracks skip resolve; cached current resolves',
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
        [
          _track('prev', isCached: true, localAudioPath: '/cache/prev.mp3'),
          _track('cur', isCached: true, localAudioPath: '/cache/cur.mp3'),
          _track('next'),
          _track('next2', isCached: true, streamUrl: 'https://preset/next2'),
        ],
        current: 1,
      );

      final result = await harness.build(queue);

      expect(result, isNotNull);
      expect(result!.usedFallback, isFalse);
      expect(result.initialIndex, 1);
      expect(resolved, ['cur', 'next'],
          reason: 'current always resolves; cached neighbours reuse '
              'their local path / preset stream without resolving');
      expect(harness.audio.createdUrls, [
        '/cache/prev.mp3',
        // Current resolves, but a cached track still plays its local
        // file: the resolved stream URL lands in the queue entry
        // while the source URI stays the local path.
        '/cache/cur.mp3',
        'https://s/next',
        'https://preset/next2',
      ]);
      expect(harness.audio.createdIsLocal, [true, true, false, false]);
      expect(queue.trackAt(1)?.streamUrl, 'https://s/cur',
          reason: 'the cached current resolve is still applied');
    });

    test('entries with an empty URI are skipped without a source', () async {
      final resolved = <String>[];
      final harness = _Harness(
        resolveTrack: (track) async {
          resolved.add(track.sourceId);
          if (track.sourceId == 'cur') {
            return track.copyWith(streamUrl: 'https://s/cur');
          }
          return null;
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue(
        [_track('prev'), _track('cur'), _track('next')],
        current: 1,
      );

      final result = await harness.build(queue);

      expect(result, isNotNull);
      expect(result!.usedFallback, isFalse);
      expect(result.initialIndex, 0);
      expect(resolved, ['prev', 'cur', 'next']);
      expect(harness.audio.createdUrls, ['https://s/cur']);
      expect(harness.headerCalls, ['cur']);
    });

    test('skipped current leaves the initial index at 0', () async {
      final harness = _Harness(
        resolveTrack: (track) async {
          if (track.sourceId == 'prev') {
            return track.copyWith(streamUrl: 'https://s/prev');
          }
          return null;
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue(
        [_track('prev'), _track('cur')],
        current: 1,
      );

      final result = await harness.build(queue);

      expect(result?.usedFallback, isFalse);
      expect(result?.initialIndex, 0,
          reason: 'initial index only moves when the current source '
              'is actually added; otherwise it stays at the default');
      expect(harness.audio.createdUrls, ['https://s/prev']);
    });

    test('stale session mid-resolve aborts: no apply, no later sources',
        () async {
      final resolved = <String>[];
      late _Harness harness;
      harness = _Harness(
        resolveTrack: (track) async {
          resolved.add(track.sourceId);
          if (track.sourceId == 'cur') {
            // A user play starts a newer session while this resolve
            // is in flight.
            harness.current = false;
          }
          return track.copyWith(streamUrl: 'https://s/${track.sourceId}');
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue(
        [_track('prev'), _track('cur'), _track('next'), _track('next2')],
        current: 1,
      );

      final result = await harness.build(queue);

      expect(result, isNull);
      expect(resolved, ['prev', 'cur'],
          reason: 'everything after the stale resolve is dropped');
      expect(harness.audio.createdUrls, ['https://s/prev'],
          reason: 'no source is created for the stale track or later ones');
      expect(queue.trackAt(0)?.streamUrl, 'https://s/prev',
          reason: 'the entry resolved while current was applied');
      expect(queue.trackAt(1)?.streamUrl, isNull,
          reason: 'the stale resolve is never applied to the queue');
    });

    test('empty window falls back to resolving current a second time',
        () async {
      final resolved = <String>[];
      var curCalls = 0;
      final harness = _Harness(
        resolveTrack: (track) async {
          resolved.add(track.sourceId);
          if (track.sourceId == 'cur' && ++curCalls == 2) {
            return track.copyWith(streamUrl: 'https://fb/cur');
          }
          return null;
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue(
        [_track('prev'), _track('cur'), _track('next')],
        current: 1,
      );

      final result = await harness.build(queue);

      expect(result, isNotNull);
      expect(result!.usedFallback, isTrue);
      expect(result.initialIndex, 0);
      expect(resolved, ['prev', 'cur', 'next', 'cur']);
      expect(harness.audio.createdUrls, ['https://fb/cur']);
      expect(queue.trackAt(1)?.streamUrl, 'https://fb/cur');
    });

    test('fallback resolving to null yields no window', () async {
      final harness = _Harness(resolveTrack: (track) async => null);
      addTearDown(harness.audio.disposeFake);

      final queue = _queue([_track('cur')], current: 0);

      final result = await harness.build(queue);

      expect(result, isNull);
      expect(harness.audio.createdUrls, isEmpty);
      expect(queue.trackAt(0)?.streamUrl, isNull);
    });

    test('stale fallback resolve creates no source and applies nothing',
        () async {
      var curCalls = 0;
      late _Harness harness;
      harness = _Harness(
        resolveTrack: (track) async {
          if (track.sourceId == 'cur' && ++curCalls == 2) {
            harness.current = false;
            return track.copyWith(streamUrl: 'https://fb/cur');
          }
          return null;
        },
      );
      addTearDown(harness.audio.disposeFake);

      final queue = _queue([_track('cur')], current: 0);

      final result = await harness.build(queue);

      expect(result, isNull);
      expect(harness.audio.createdUrls, isEmpty);
      expect(queue.trackAt(0)?.streamUrl, isNull);
    });
  });
}
