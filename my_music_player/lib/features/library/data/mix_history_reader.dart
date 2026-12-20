import 'package:isar/isar.dart';

import '../../../shared/providers/mix_history_provider.dart';
import '../../../core/utils/app_logger.dart';
import '../../../shared/data/models/play_history_model.dart';

/// How far back mix generation looks for play events.
const mixHistoryWindowDays = 30;

/// Upper bound on the number of events returned for one window.
const mixHistoryLimit = 1000;

/// Recent play events, newest first, for mix generation.
///
/// Read-only: the play history itself is written by the player and this
/// provider never mutates it. Each entry is the track's source id plus when it
/// was played.
///
/// Returns an empty list when the database is unavailable (not opened yet,
/// closed, or not wired), so mix screens can fall back instead of crashing.
Future<List<MixPlay>> readMixHistory(Isar isar) async {
  try {
    final cutoff =
        DateTime.now().subtract(const Duration(days: mixHistoryWindowDays));
    final history = await isar.playHistoryModels
        .filter()
        .playedAtGreaterThan(cutoff, include: true)
        .sortByPlayedAtDesc()
        .limit(mixHistoryLimit)
        .findAll();
    return history
        .map(
          (entry) => (sourceId: entry.trackSourceId, playedAt: entry.playedAt),
        )
        .toList(growable: false);
  } catch (error) {
    appLogger.d('Mix history unavailable: $error');
    return const [];
  }
}
