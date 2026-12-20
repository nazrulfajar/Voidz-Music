import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../entities/search_history_entry.dart';

/// Domain contract for recent search queries.
///
/// Reads surface failures as [Left]; cancellation is rethrown untouched,
/// never wrapped in a [Failure].
abstract class SearchHistoryRepository {
  Stream<Either<Failure, List<SearchHistoryEntry>>> watch();
  Future<Either<Failure, void>> add(String query);
  Future<Either<Failure, void>> delete(int id);
  Future<Either<Failure, void>> clear();
}
