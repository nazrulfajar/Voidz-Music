import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/player/data/models/queue_item_model.dart';
import 'package:my_music_player/features/player/data/models/queue_state_model.dart';
import 'package:my_music_player/features/player/domain/queue/play_entry.dart';
import 'package:my_music_player/features/player/domain/queue/play_queue_snapshot.dart';
import 'package:my_music_player/features/player/di/player_providers.dart';
import 'package:my_music_player/features/player/domain/queue/queue_persistence.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import 'fakes.dart';

Track _track(String id) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    durationMs: 1000,
    source: TrackSource.local,
    localAudioPath: 'C:/music/$id.mp3',
    isCached: true,
  );
}

PlayQueueSnapshot _snapshot(List<String> ids, {int currentIndex = 0}) {
  return PlayQueueSnapshot(
    entries: [
      for (var i = 0; i < ids.length; i++)
        PlayEntry(
          track: _track(ids[i]),
          origin: QueueOrigin.user,
          originalIndex: i,
        ),
    ],
    currentIndex: currentIndex,
    shuffleEnabled: false,
    repeatMode: RepeatMode.off,
  );
}

class _CountingQueueRepository extends FakeQueueRepository {
  int replaceCalls = 0;

  @override
  Future<Either<Failure, void>> replaceQueue({
    required List<QueueItemModel> items,
    required QueueStateModel state,
  }) async {
    replaceCalls++;
    return super.replaceQueue(items: items, state: state);
  }
}

void main() {
  late _CountingQueueRepository queueRepo;
  late FakeTrackRepository trackRepo;
  late QueuePersistence persistence;
  late PlayQueueSnapshot currentSnapshot;
  late int currentPositionMs;

  setUp(() {
    queueRepo = _CountingQueueRepository();
    trackRepo = FakeTrackRepository();
    currentSnapshot = _snapshot(['a']);
    currentPositionMs = 0;
    persistence = createQueuePersistence(
      queueRepository: () => queueRepo,
      trackRepository: trackRepo,
      queueSnapshot: () => currentSnapshot,
      currentPositionMs: () => currentPositionMs,
    );
  });

  void seedPersisted({
    required List<String> ids,
    required String currentId,
    int positionMs = 0,
  }) {
    for (final id in ids) {
      trackRepo.tracks[id] = _track(id);
    }
    queueRepo.items = [
      for (var i = 0; i < ids.length; i++)
        QueueItemModel()
          ..queueStateId = 1
          ..trackId = ids[i]
          ..originalIndex = i,
    ];
    queueRepo.state = QueueStateModel()
      ..id = 1
      ..currentTrackId = currentId
      ..currentPositionMs = positionMs
      ..shuffleEnabled = false
      ..repeatMode = RepeatMode.off
      ..updatedAt = DateTime(2026, 1, 1);
  }

  group('saveNow', () {
    test('persists snapshot items, state, and position', () async {
      await persistence.saveNow(
        snapshot: _snapshot(['a', 'b'], currentIndex: 1),
        currentPositionMs: 4242,
      );

      expect(queueRepo.replaceCalls, 1);
      expect(
        queueRepo.lastItems?.map((item) => item.trackId),
        ['a', 'b'],
      );
      expect(queueRepo.lastState?.currentTrackId, 'b');
      expect(queueRepo.lastState?.currentPositionMs, 4242);
    });

    test('an empty snapshot writes nothing', () async {
      await persistence.saveNow(
        snapshot: _snapshot([]),
        currentPositionMs: 0,
      );

      expect(queueRepo.replaceCalls, 0);
      expect(queueRepo.lastItems, isNull);
    });
  });

  group('scheduleSave', () {
    test('coalesces bursts and reads the queue when the timer fires', () async {
      persistence.scheduleSave();
      persistence.scheduleSave();
      // The queue changes inside the debounce window: the persisted write
      // must reflect the queue at fire time, not at schedule time.
      currentSnapshot = _snapshot(['a', 'b'], currentIndex: 1);
      currentPositionMs = 7000;

      await Future<void>.delayed(const Duration(milliseconds: 650));

      expect(queueRepo.replaceCalls, 1);
      expect(
        queueRepo.lastItems?.map((item) => item.trackId),
        ['a', 'b'],
      );
      expect(queueRepo.lastState?.currentPositionMs, 7000);
    });

    test('dispose cancels a pending debounced save', () async {
      persistence.scheduleSave();
      persistence.dispose();

      await Future<void>.delayed(const Duration(milliseconds: 650));

      expect(queueRepo.replaceCalls, 0);
    });
  });

  group('load', () {
    test('returns the persisted snapshot and position', () async {
      seedPersisted(ids: ['a', 'b', 'c'], currentId: 'b', positionMs: 5000);

      final loaded = await persistence.load(isCurrent: () => true);

      expect(loaded, isNotNull);
      expect(
        loaded!.snapshot.entries.map((e) => e.track.sourceId),
        ['a', 'b', 'c'],
      );
      expect(loaded.snapshot.currentIndex, 1);
      expect(loaded.currentPositionMs, 5000);
    });

    test('returns null when nothing was persisted', () async {
      expect(await persistence.load(isCurrent: () => true), isNull);
    });

    test('returns null when the session goes stale mid-load', () async {
      seedPersisted(ids: ['a', 'b'], currentId: 'a');
      var checks = 0;

      final loaded = await persistence.load(isCurrent: () => ++checks < 2);

      expect(loaded, isNull);
    });
  });
}
