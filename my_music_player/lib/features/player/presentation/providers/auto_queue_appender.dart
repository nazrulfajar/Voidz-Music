import 'package:logger/logger.dart';

import '../../../../core/network/api_service.dart';
import '../../../../shared/domain/entities/track.dart';

/// Fetches up-next recommendations and appends them to the play queue.
///
/// The controller owns the in-flight flag and the playback session:
/// [isStale] is its guard, checked after the network await before anything is
/// appended, and [existingIds] is read at that point so the dedup sees the
/// queue as it is when the response lands.
class AutoQueueAppender {
  AutoQueueAppender({required ApiService apiService, Logger? logger})
      : _apiService = apiService,
        _log = logger ?? Logger();

  final ApiService _apiService;
  final Logger _log;

  /// Returns whether at least one track was appended.
  Future<bool> appendNext({
    required String seedSourceId,
    required Set<String> Function() existingIds,
    required bool Function() isStale,
    required int Function(List<Track>) appendAuto,
    required void Function() onQueueChanged,
  }) async {
    try {
      final upNextData = await _apiService.getUpNext(seedSourceId);
      // A newer session owns the queue now: never append its results.
      if (isStale()) return false;
      if (upNextData.isEmpty) return false;

      final newTracks = upNextData
          .map((json) => Track.fromJson(json as Map<String, dynamic>))
          .toList();

      // Prevent duplicating tracks already in queue.
      final queuedIds = existingIds();
      final tracksToAdd = newTracks
          .where((t) => !queuedIds.contains(t.sourceId))
          .take(10)
          .toList();
      if (tracksToAdd.isEmpty) return false;

      final added = appendAuto(tracksToAdd);
      if (added > 0) onQueueChanged();
      return added > 0;
    } catch (e) {
      _log.d('Failed to fetch auto queue: $e');
      return false;
    }
  }
}
