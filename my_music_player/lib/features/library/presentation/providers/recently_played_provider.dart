import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../di/library_providers.dart';

const recentlyPlayedWindowDays = 30;
const recentlyPlayedLimit = 100;

class RecentlyPlayedData {
  const RecentlyPlayedData({
    required this.tracks,
    required this.uniqueTrackCount,
  });

  final List<Track> tracks;
  final int uniqueTrackCount;

  bool get isEmpty => tracks.isEmpty;
}

/// Single clock for the screen and its queries.
///
/// Tests override this to pin the 30-day cutoff.
final recentlyPlayedNowProvider = Provider<DateTime>((ref) {
  return DateTime.now();
});

final recentlyPlayedProvider =
    FutureProvider.autoDispose<RecentlyPlayedData>((ref) async {
  final repository = ref.watch(playlistRepositoryProvider);
  final now = ref.watch(recentlyPlayedNowProvider);

  final tracks = (await repository.getRecentlyPlayedTracks(
    days: recentlyPlayedWindowDays,
    limit: recentlyPlayedLimit,
    now: now,
  ))
      .orThrow();
  final uniqueTrackCount = (await repository.getRecentlyPlayedCount(
    days: recentlyPlayedWindowDays,
    now: now,
  ))
      .orThrow();

  return RecentlyPlayedData(
    tracks: tracks,
    uniqueTrackCount: uniqueTrackCount,
  );
});
