import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';

import 'failures.dart';

/// Runs a repository [action] and converts thrown errors into a typed
/// [Failure].
///
/// Cancellation is rethrown untouched: a cancelled operation is not a failure
/// and must never surface as one.
Future<Either<Failure, T>> guardRepositoryCall<T>(
  Future<T> Function() action, {
  required Failure Function(Object error) onError,
}) async {
  try {
    return Right(await action());
  } catch (error) {
    if (error is DioException && CancelToken.isCancel(error)) rethrow;
    return Left(onError(error));
  }
}

/// Unwraps a repository result, rethrowing the typed [Failure] so Riverpod
/// surfaces it as `AsyncError` (or a screen's existing error path).
extension EitherFailureX<T> on Either<Failure, T> {
  T orThrow() => fold((failure) => throw failure, (value) => value);
}
