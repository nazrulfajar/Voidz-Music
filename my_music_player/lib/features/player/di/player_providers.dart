import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/isar_provider.dart';
import '../../../shared/domain/repositories/track_repository.dart';
import '../data/datasources/audio_player_service.dart';
import '../data/repositories/queue_persistence_impl.dart';
import '../data/repositories/queue_repository.dart';
import '../domain/audio/playback_engine.dart';
import '../domain/queue/play_queue_snapshot.dart';
import '../domain/queue/queue_persistence.dart';

// Temporary forwarding: the single provider identity is owned by
// shared/providers. Remaining consumers migrate in the next wave; this
// re-export keeps their provider identity unchanged until then.
export '../../../shared/providers/track_repository_provider.dart'
    show trackRepositoryProvider;

/// Dependency-injection surface for the player feature.
///
/// Presentation imports this module, never the implementation files.

final audioPlayerServiceProvider = Provider<PlaybackEngine>((ref) {
  final service = AudioPlayerService();
  ref.onDispose(() => service.dispose());
  return service;
});

final queueRepositoryProvider = Provider<QueueRepository>((ref) {
  final isar = ref.watch(isarProvider);
  return QueueRepository(isar);
});

/// Builds the [QueuePersistence] seam for the player controller.
///
/// The snapshot/position getters stay live controller reads, exactly as
/// before the seam moved behind the domain interface: they are invoked
/// when a debounced save fires, not when this factory runs.
QueuePersistence createQueuePersistence({
  required QueueRepository Function() queueRepository,
  required TrackRepository trackRepository,
  required PlayQueueSnapshot Function() queueSnapshot,
  required int Function() currentPositionMs,
}) {
  return QueuePersistenceImpl(
    queueRepository: queueRepository,
    trackRepository: trackRepository,
    queueSnapshot: queueSnapshot,
    currentPositionMs: currentPositionMs,
  );
}
