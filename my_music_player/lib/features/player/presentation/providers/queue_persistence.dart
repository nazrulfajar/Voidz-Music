import 'dart:async';

import 'package:logger/logger.dart';

import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/domain/repositories/track_repository.dart';
import '../../data/mappers/queue_snapshot_mapper.dart';
import '../../data/repositories/queue_repository.dart';
import '../../domain/queue/play_queue_snapshot.dart';

/// The persisted half of a restored queue: its snapshot and position.
class LoadedQueue {
  const LoadedQueue({
    required this.snapshot,
    required this.currentPositionMs,
  });

  final PlayQueueSnapshot snapshot;
  final int currentPositionMs;
}

/// Owns queue persistence: the debounced save, the atomic write, the
/// persisted clear, and the session-fenced load behind restore.
///
/// It holds no Ref and no audio. The controller supplies the live queue
/// snapshot and player position, read when a save fires exactly where the
/// controller used to read them. [load] re-checks its session guard after
/// every await, so a session that ends mid-load (a user play, skip, or
/// dismiss) drops the rest of the load instead of resurrecting stale state.
class QueuePersistence {
  QueuePersistence({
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

  /// Schedules a save 500ms out. Bursts coalesce into one write of the
  /// queue and position as they are when the timer fires.
  void scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), () {
      saveNow(
        snapshot: _queueSnapshot(),
        currentPositionMs: _currentPositionMs(),
      );
    });
  }

  /// Cancels any pending debounced save. Call when the owner is disposed.
  void dispose() {
    _saveDebounce?.cancel();
  }

  /// Atomically replaces the persisted queue with [snapshot]. An empty
  /// snapshot writes nothing; a database failure is logged, not thrown,
  /// because saves also run fire-and-forget from a timer.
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

  /// Clears the persisted queue, rethrowing the typed failure exactly as
  /// the controller call sites did with orThrow.
  Future<void> clearPersisted() async {
    (await _queueRepository().clear()).orThrow();
  }

  /// Loads the persisted queue snapshot and position.
  ///
  /// Returns null when nothing was persisted, or when [isCurrent] reports
  /// the loading session ended at any await boundary. Repository failures
  /// rethrow the typed failure, preserving restore's previous behaviour.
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
