import 'package:dartz/dartz.dart';

import '../../../core/errors/failures.dart';
import '../entities/track.dart';

/// Cache maintenance operations features outside the cache feature may
/// request: clearing the unpinned cache and removing one cached track.
///
/// Deliberately narrower than the cache feature's manager: quota
/// eviction stays inside the cache feature. The manager implements
/// this interface, so there is no second manager; external callers use
/// this typed contract through `cacheMaintenanceProvider`, bound by
/// the composition root to the one manager. The manager's
/// `Future<bool>` removal remains only for internal eviction.
///
/// A repository failure is returned as the same [Failure]; thrown
/// cancellation propagates untouched.
abstract interface class CacheMaintenance {
  /// Removes every cached track that is not pinned.
  ///
  /// Pinned tracks and user-owned local files are preserved. Every
  /// eligible track is attempted even when an earlier removal fails;
  /// the first failure is returned instead of a false success.
  Future<Either<Failure, void>> clearUnpinnedCache();

  /// Removes [track] from the cache, updating the database before any
  /// file is deleted.
  ///
  /// Right(false) means the track was not removed without an error:
  /// a user-owned local file is never deleted, or a removal of the
  /// same track is already in flight.
  Future<Either<Failure, bool>> removeCachedTrack(Track track);
}
