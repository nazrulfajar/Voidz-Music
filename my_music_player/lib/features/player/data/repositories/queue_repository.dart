import 'package:dartz/dartz.dart';
import 'package:isar/isar.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../models/queue_item_model.dart';
import '../models/queue_state_model.dart';

// Compatibility re-export for importers that wave A may not touch
// (blocked by files owned by another session); remove in wave B.
export '../../di/player_providers.dart' show queueRepositoryProvider;

/// Persists the play queue. Every operation reports failures as a typed
/// [Failure] instead of throwing Isar errors.
class QueueRepository {
  final Isar? _isar;
  QueueRepository(this._isar);

  /// Atomic replace — clear + putAll dalam satu writeTxn (crash-safe)
  Future<Either<Failure, void>> replaceQueue({
    required List<QueueItemModel> items,
    required QueueStateModel state,
  }) {
    final isar = _isar;
    if (isar == null) return Future.value(const Right(null));
    return guardRepositoryCall(
      () async {
        await isar.writeTxn(() async {
          await isar.queueItemModels.clear();
          if (items.isNotEmpty) await isar.queueItemModels.putAll(items);
          await isar.queueStateModels.put(state);
        });
      },
      onError: (error) => CacheFailure('Failed to save queue: $error'),
    );
  }

  Future<Either<Failure, QueueStateModel?>> getState() {
    final isar = _isar;
    if (isar == null) return Future.value(const Right(null));
    return guardRepositoryCall(
      () => isar.queueStateModels.get(1),
      onError: (error) => CacheFailure('Failed to read queue state: $error'),
    );
  }

  Future<Either<Failure, List<QueueItemModel>>> getItems() {
    final isar = _isar;
    if (isar == null) return Future.value(const Right([]));
    return guardRepositoryCall(
      () => isar.queueItemModels.where().findAll(),
      onError: (error) => CacheFailure('Failed to read queue items: $error'),
    );
  }

  Future<Either<Failure, void>> clear() {
    final isar = _isar;
    if (isar == null) return Future.value(const Right(null));
    return guardRepositoryCall(
      () async {
        await isar.writeTxn(() async {
          await isar.queueItemModels.clear();
          await isar.queueStateModels.delete(1);
        });
      },
      onError: (error) => CacheFailure('Failed to clear queue: $error'),
    );
  }
}
