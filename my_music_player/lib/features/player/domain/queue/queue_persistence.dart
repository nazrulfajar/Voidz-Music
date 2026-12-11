import 'play_queue_snapshot.dart';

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
/// Data-free seam: the implementation lives in the data layer and is
/// assembled by player DI around the controller's live snapshot/position
/// getters. [load] re-checks its session guard after every await, so a
/// session that ends mid-load (a user play, skip, or dismiss) drops the
/// rest of the load instead of resurrecting stale state.
abstract class QueuePersistence {
  /// Schedules a save 500ms out. Bursts coalesce into one write of the
  /// queue and position as they are when the timer fires.
  void scheduleSave();

  /// Cancels any pending debounced save. Call when the owner is disposed.
  void dispose();

  /// Atomically replaces the persisted queue with [snapshot]. An empty
  /// snapshot writes nothing; a database failure is logged, not thrown,
  /// because saves also run fire-and-forget from a timer.
  Future<void> saveNow({
    required PlayQueueSnapshot snapshot,
    required int currentPositionMs,
  });

  /// Clears the persisted queue, rethrowing the typed failure exactly as
  /// the controller call sites did with orThrow.
  Future<void> clearPersisted();

  /// Loads the persisted queue snapshot and position.
  ///
  /// Returns null when nothing was persisted, or when [isCurrent] reports
  /// the loading session ended at any await boundary. Repository failures
  /// rethrow the typed failure, preserving restore's previous behaviour.
  Future<LoadedQueue?> load({required bool Function() isCurrent});
}
