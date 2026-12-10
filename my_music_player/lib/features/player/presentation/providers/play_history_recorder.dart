import 'package:logger/logger.dart';

import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/domain/repositories/track_repository.dart';

/// Records a played track into play counts, the play history, and the
/// library provider cache.
///
/// The recorder deliberately holds no Ref: the controller supplies the
/// history sink and the invalidation callback, and [isDisposed] is checked
/// after every await so a disposed controller never touches providers again.
class PlayHistoryRecorder {
  PlayHistoryRecorder({
    required TrackRepository trackRepository,
    required Future<void> Function(String sourceId) addToHistory,
    required void Function() invalidateConsumers,
    required bool Function() isDisposed,
    Logger? logger,
  })  : _trackRepository = trackRepository,
        _addToHistory = addToHistory,
        _invalidateConsumers = invalidateConsumers,
        _isDisposed = isDisposed,
        _log = logger ?? Logger();

  final TrackRepository _trackRepository;
  final Future<void> Function(String sourceId) _addToHistory;
  final void Function() _invalidateConsumers;
  final bool Function() _isDisposed;
  final Logger _log;

  Future<void> record(Track track) async {
    final sourceId = track.sourceId;
    final source = track.source.name;
    // 1. Update playCount/lastPlayedAt - create the row first when the track
    // is not in the DB yet (e.g. a fresh search result).
    final updateRes =
        await _trackRepository.updateTrackPlayCount(sourceId, source);
    updateRes.fold(
      (failure) => _log.d(
        'Play count update failed for $sourceId: ${failure.message}',
      ),
      (_) {},
    );
    try {
      final check = await _trackRepository.getTrack(sourceId, source);
      final exists = check.fold((_) => false, (t) => t != null);
      if (!exists) {
        await _trackRepository.saveTrack(
          track.copyWith(playCount: 1, lastPlayedAt: DateTime.now()),
        );
      }
    } catch (e) {
      _log.d('Play history track sync failed: $e');
    }
    if (_isDisposed()) return;
    // 2. PlayHistory row (10000 limit) - feeds yearly Recap.
    try {
      await _addToHistory(sourceId);
    } catch (e) {
      _log.d('Play history save failed: $e');
    }
    if (_isDisposed()) return;
    // 3. Invalidate every history/recently consumer so queue and UI agree.
    _invalidateConsumers();
  }
}
