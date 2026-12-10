import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/providers/cache_revision_provider.dart';
import '../../../../shared/providers/track_repository_provider.dart';

final downloadedTracksProvider = FutureProvider<List<Track>>((ref) async {
  // Recompute after each committed cache write. Manual invalidation by
  // callers (settings clear, library retry) still forces a refresh.
  ref.watch(cacheRevisionProvider);
  final repo = ref.read(trackRepositoryProvider);
  final result = await repo.getAllCachedTracks();

  return result.fold(
    // The AsyncValue error keeps the typed Failure so the UI can map it.
    (failure) => throw failure,
    (tracks) {
      // Sort by recently cached descending
      tracks.sort((a, b) {
        final aTime = a.cachedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.cachedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });
      return tracks;
    },
  );
});
