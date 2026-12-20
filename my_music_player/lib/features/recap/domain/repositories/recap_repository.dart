import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../entities/recap.dart';

/// Domain contract for listening recaps.
abstract class RecapRepository {
  /// Returns the recap for [year], or for [month] when it is provided.
  ///
  /// `month` is `1..12`. The yearly behaviour is unchanged: the range is
  /// `[January 1, next January 1)`.
  Future<Either<Failure, Recap>> getRecap(int year, {int? month});

  /// Available years that have play history, newest first.
  Future<Either<Failure, List<int>>> getAvailableYears();
}
