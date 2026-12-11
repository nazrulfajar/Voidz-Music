import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/domain/cache/cache_policy.dart';
import 'package:my_music_player/features/player/domain/cache/cache_target_planner.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

Track _track(
  String id, {
  bool cached = false,
  String? cachedQuality,
  String? streamUrl,
  String? localAudioPath,
}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    durationMs: 1000,
    source: TrackSource.youtube,
    isCached: cached,
    cachedQuality: cachedQuality,
    streamUrl: streamUrl,
    localAudioPath: localAudioPath,
  );
}

void main() {
  final planner = CacheTargetPlanner(CachePolicy());

  group('candidates', () {
    test('keeps the queue window order and deduplicates by source id', () {
      final queue = [
        _track('prev', streamUrl: 'https://s/prev'),
        _track('current', streamUrl: 'https://s/current'),
        _track('next1', streamUrl: 'https://s/next1'),
        _track('current', streamUrl: 'https://s/current'),
        _track('next3'),
        _track('next4', cached: true, streamUrl: 'https://s/next4'),
      ];

      final result = planner.candidates(
        queueTracks: queue,
        currentIndex: 1,
        isDownloading: (id) => id == 'prev',
      );

      expect(result.map((t) => t.sourceId), ['prev', 'current', 'next1']);
    });

    test('drops the previous track when it is not downloading', () {
      final queue = [
        _track('prev', streamUrl: 'https://s/prev'),
        _track('current', streamUrl: 'https://s/current'),
      ];

      final result = planner.candidates(
        queueTracks: queue,
        currentIndex: 1,
        isDownloading: (_) => false,
      );

      expect(result.map((t) => t.sourceId), ['current']);
    });
  });

  group('targets', () {
    test('skips a cached copy in a higher quality', () {
      final candidate = _track('a', cachedQuality: 'medium', streamUrl: 'u');
      final targets = planner.targets(
        candidates: [candidate],
        existingBySourceId: {
          'a': _track('a', cached: true, cachedQuality: 'high'),
        },
        preferredQuality: 'medium',
      );

      expect(targets, isEmpty);
    });

    test('upgrades only when the in-memory track has the preferred stream', () {
      final verified = _track('a', cachedQuality: 'high', streamUrl: 'u');
      final unverified = _track('b', cachedQuality: 'medium', streamUrl: 'u');
      final noStream = _track('c', cachedQuality: 'high');

      final targets = planner.targets(
        candidates: [verified, unverified, noStream],
        existingBySourceId: {
          'a': _track('a', cached: true, cachedQuality: 'medium'),
          'b': _track('b', cached: true, cachedQuality: 'medium'),
          'c': _track('c', cached: true, cachedQuality: 'medium'),
        },
        preferredQuality: 'high',
      );

      expect(targets.map((t) => t.sourceId), ['a']);
      expect(targets.single.isCached, isFalse);
    });

    test('passes through tracks that are not cached in the database', () {
      final candidate = _track('a', streamUrl: 'u');

      final targets = planner.targets(
        candidates: [candidate],
        existingBySourceId: {'a': _track('a', cachedQuality: 'high')},
        preferredQuality: 'medium',
      );

      expect(targets, [candidate]);
    });
  });
}
