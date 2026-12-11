import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/providers/library_revision_provider.dart';
import '../../di/library_providers.dart';
import '../../domain/entities/playlist.dart';

final playlistTracksProvider = FutureProvider.autoDispose
    .family<List<Track>, Playlist>((ref, playlist) async {
  ref.watch(libraryRevisionProvider);
  final repo = ref.watch(playlistRepositoryProvider);

  if (playlist.isSystem) {
    if (playlist.name == 'Liked Songs') {
      return (await repo.getLikedTracks()).orThrow();
    } else if (playlist.name == 'Recently Played') {
      return (await repo.getPlayHistory()).orThrow();
    } else if (playlist.name == 'Downloaded') {
      return (await repo.getCachedTracks()).orThrow();
    }
    return [];
  }

  return (await repo.getPlaylistTracks(playlist.id!)).orThrow();
});
