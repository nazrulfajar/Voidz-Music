import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/isar_provider.dart';
import '../data/datasources/audio_player_service.dart';
import '../data/datasources/local_audio_datasource.dart';
import '../data/repositories/queue_repository.dart';
import '../domain/repositories/track_repository.dart';

/// Dependency-injection surface for the player feature.
///
/// Presentation imports this module, never the implementation files.
/// The composition root overrides [trackRepositoryProvider] with an Isar
/// instance.

final trackRepositoryProvider = Provider<TrackRepository>((ref) {
  throw UnimplementedError(
      'trackRepositoryProvider must be overridden with Isar instance');
});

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
