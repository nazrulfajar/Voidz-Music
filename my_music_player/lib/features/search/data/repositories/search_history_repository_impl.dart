import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:isar/isar.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/data/models/track_model.dart';
import '../../domain/entities/search_history_entry.dart';
import '../../domain/repositories/search_history_repository.dart';
import '../models/search_history_model.dart';

/// One bounded lookup per typing session, independent of the current query.
Future<List<({String title, String artist})>> readSuggestionTracks(
    Isar isar) async {
  final tracks =
      await isar.trackModels.where().sortByUpdatedAtDesc().limit(500).findAll();
  return [
    for (final track in tracks) (title: track.title, artist: track.artist)
  ];
}

/// Owns the Isar access for recent search queries.
class SearchHistoryRepositoryImpl implements SearchHistoryRepository {
  SearchHistoryRepositoryImpl(this._isar);

  final Isar _isar;

  @override
  Stream<Either<Failure, List<SearchHistoryEntry>>> watch() async* {
    try {
      yield* _isar.searchHistoryModels
          .where()
          .sortByTimestampDesc()
          .watch(fireImmediately: true)
          .map((models) => Right<Failure, List<SearchHistoryEntry>>(
                models.map(_toEntry).toList(),
              ));
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) rethrow;
      yield Left(CacheFailure('Failed to read search history: $error'));
    }
  }

  static SearchHistoryEntry _toEntry(SearchHistoryModel model) =>
      SearchHistoryEntry(
        id: model.id,
        query: model.query,
        timestamp: model.timestamp,
      );

  @override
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

  @override
  Future<Either<Failure, void>> delete(int id) {
    return guardRepositoryCall(
      () => _isar.writeTxn(() async {
        await _isar.searchHistoryModels.delete(id);
      }),
      onError: (error) =>
          CacheFailure('Failed to delete search history: $error'),
    );
  }

  @override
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
