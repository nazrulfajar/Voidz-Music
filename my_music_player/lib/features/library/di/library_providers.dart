import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/isar_provider.dart';
import '../data/repositories/playlist_repository_impl.dart';
import '../domain/repositories/playlist_repository.dart';

/// Dependency-injection surface for the library feature.
final playlistRepositoryProvider = Provider<PlaylistRepository>((ref) {
  final isar = ref.watch(isarProvider);
  return PlaylistRepositoryImpl(isar);
});
