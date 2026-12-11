import 'dart:async';

import 'package:logger/logger.dart';

import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/domain/repositories/track_repository.dart';
import '../../domain/queue/play_queue_snapshot.dart';
import '../../domain/queue/queue_persistence.dart';
import '../mappers/queue_snapshot_mapper.dart';
import 'queue_repository.dart';

/// Data-layer [QueuePersistence]: debounced save, atomic write, persisted
/// clear, and session-fenced load behind restore.
///
/// It holds no Ref and no audio. The controller supplies the live queue
/// snapshot and player position, read when a save fires exactly where the
/// controller used to read them.
class QueuePersistenceImpl implements QueuePersistence {
  QueuePersistenceImpl({
    required QueueRepository Function() queueRepository,
    required TrackRepository trackRepository,
    required PlayQueueSnapshot Function() queueSnapshot,
    required int Function() currentPositionMs,
    Logger? logger,
  })  : _queueRepository = queueRepository,
        _trackRepository = trackRepository,
        _queueSnapshot = queueSnapshot,
        _currentPositionMs = currentPositionMs,
        _log = logger ?? Logger();

  final QueueRepository Function() _queueRepository;
  final TrackRepository _trackRepository;
  final PlayQueueSnapshot Function() _queueSnapshot;
  final int Function() _currentPositionMs;
  final Logger _log;

  Timer? _saveDebounce;

  @override
  void scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), () {
      saveNow(
        snapshot: _queueSnapshot(),
        currentPositionMs: _currentPositionMs(),
      );
    });
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
  }

  @override
  Future<void> saveNow({
    required PlayQueueSnapshot snapshot,
    required int currentPositionMs,
  }) async {
    if (snapshot.entries.isEmpty) return;
    final queueRepo = _queueRepository();
    final items = QueueSnapshotMapper.toItemModels(snapshot);
    final qState = QueueSnapshotMapper.toStateModel(
      snapshot,
      currentPositionMs: currentPositionMs,
    );
    final result = await queueRepo.replaceQueue(items: items, state: qState);
    result.fold(
      (failure) => _log.w('Persisted queue save failed: ${failure.message}'),
      (_) {},
    );
  }

  @override
  Future<void> clearPersisted() async {
    (await _queueRepository().clear()).orThrow();
  }

  @override
  Future<LoadedQueue?> load({required bool Function() isCurrent}) async {
    final queueRepo = _queueRepository();
    final qState = (await queueRepo.getState()).orThrow();
    if (!isCurrent()) return null;
    if (qState == null) return null;

    final items = (await queueRepo.getItems()).orThrow();
    if (!isCurrent()) return null;
    if (items.isEmpty) return null;

    // Single OR query for every persisted track id — no N+1 lookups.
    final trackIds = items.map((i) => i.trackId).toSet().toList();
    final tracks =
        (await _trackRepository.getTracksBySourceIds(trackIds)).orThrow();
    if (!isCurrent()) return null;
    if (tracks.isEmpty) return null;

    final snapshot = QueueSnapshotMapper.toSnapshot(
      items: items,
      state: qState,
      tracksById: {for (final track in tracks) track.sourceId: track},
    );
    if (snapshot.entries.isEmpty) return null;

    return LoadedQueue(
      snapshot: snapshot,
      currentPositionMs: qState.currentPositionMs,
    );
  }
}
