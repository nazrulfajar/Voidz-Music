import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../../../core/providers/isar_provider.dart';
import '../models/search_history_model.dart';

/// Owns the Isar access for recent search queries.
class SearchHistoryRepository {
  SearchHistoryRepository(this._isar);

  final Isar _isar;

  Stream<List<SearchHistoryModel>> watch() => _isar.searchHistoryModels
      .where()
      .sortByTimestampDesc()
      .watch(fireImmediately: true);

  Future<Either<Failure, void>> add(String query) {
    if (query.isEmpty) return Future.value(const Right(null));
    return guardRepositoryCall(
      () => _write(
        query,
      ),
      onError: (error) => CacheFailure('Failed to save search history: $error'),
    );
  }

  Future<void> _write(String query) async {
    await _isar.writeTxn(() async {
      // Put replaces the existing row via the unique query index.
      final newHistory = SearchHistoryModel()
        ..query = query
        ..timestamp = DateTime.now();
      await _isar.searchHistoryModels.put(newHistory);

      // Keep only the 10 most recent queries.
      final allCount = await _isar.searchHistoryModels.count();
      if (allCount > 10) {
        final oldest =
            await _isar.searchHistoryModels.where().sortByTimestamp().findAll();
        final toDelete = oldest.take(allCount - 10).map((e) => e.id).toList();
        await _isar.searchHistoryModels.deleteAll(toDelete);
      }
    });
  }

  Future<Either<Failure, void>> delete(int id) {
    return guardRepositoryCall(
      () => _isar.writeTxn(() async {
        await _isar.searchHistoryModels.delete(id);
      }),
      onError: (error) =>
          CacheFailure('Failed to delete search history: $error'),
    );
  }

  Future<Either<Failure, void>> clear() {
    return guardRepositoryCall(
      () => _isar.writeTxn(() async {
        await _isar.searchHistoryModels.clear();
      }),
      onError: (error) =>
          CacheFailure('Failed to clear search history: $error'),
    );
  }
}

final searchHistoryRepositoryProvider =
    Provider<SearchHistoryRepository>((ref) {
  return SearchHistoryRepository(ref.watch(isarProvider));
});
