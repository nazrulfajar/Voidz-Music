import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';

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

  Future<void> add(String query) async {
    if (query.isEmpty) return;

    await _isar.writeTxn(() async {
      // Put replaces the existing row via the unique query index.
      final newHistory = SearchHistoryModel()
        ..query = query
        ..timestamp = DateTime.now();
      await _isar.searchHistoryModels.put(newHistory);

      // Keep only the 10 most recent queries.
      final allCount = await _isar.searchHistoryModels.count();
      if (allCount > 10) {
        final oldest = await _isar.searchHistoryModels
            .where()
            .sortByTimestamp()
            .findAll();
        final toDelete = oldest.take(allCount - 10).map((e) => e.id).toList();
        await _isar.searchHistoryModels.deleteAll(toDelete);
      }
    });
  }

  Future<void> delete(int id) async {
    await _isar.writeTxn(() async {
      await _isar.searchHistoryModels.delete(id);
    });
  }

  Future<void> clear() async {
    await _isar.writeTxn(() async {
      await _isar.searchHistoryModels.clear();
    });
  }
}

final searchHistoryRepositoryProvider =
    Provider<SearchHistoryRepository>((ref) {
  return SearchHistoryRepository(ref.watch(isarProvider));
});
