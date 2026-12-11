import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/providers/play_history_revision_provider.dart';
import '../../../../shared/providers/track_repository_provider.dart';

final recentlyPlayedProvider = FutureProvider<List<Track>>((ref) async {
  ref.watch(playHistoryRevisionProvider);
  final repo = ref.watch(trackRepositoryProvider);
  final result = await repo.getRecentlyPlayedTracks(limit: 10);
  return result.fold(
    (failure) => throw Exception(failure.message),
    (tracks) => tracks,
  );
});

final quickPicksProvider = FutureProvider<List<Track>>((ref) async {
  ref.watch(playHistoryRevisionProvider);
  // Quick Picks only use local history/liked data; no mood parameter.
  final repo = ref.watch(trackRepositoryProvider);
  final result = await repo.getQuickPicksTracks(limit: 16);
  return result.fold(
    (failure) => throw Exception(failure.message),
    (tracks) => tracks.toList(),
  );
});
