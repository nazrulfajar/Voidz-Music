import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/isar_provider.dart';
import '../data/datasources/audio_player_service.dart';
import '../../../shared/data/datasources/local_audio_datasource.dart';
import '../data/repositories/queue_repository.dart';

// Temporary forwarding: the single provider identity is owned by
// shared/providers. Remaining consumers migrate in the next wave; this
// re-export keeps their provider identity unchanged until then.
export '../../../shared/providers/track_repository_provider.dart'
    show trackRepositoryProvider;

/// Dependency-injection surface for the player feature.
///
/// Presentation imports this module, never the implementation files.

final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final service = AudioPlayerService();
  ref.onDispose(() => service.dispose());
  return service;
});

final localAudioDataSourceProvider = Provider<LocalAudioDataSource>((ref) {
  return LocalAudioDataSource();
});

final queueRepositoryProvider = Provider<QueueRepository>((ref) {
  final isar = ref.watch(isarProvider);
  return QueueRepository(isar);
});
