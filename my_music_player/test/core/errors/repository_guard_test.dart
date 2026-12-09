import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/errors/repository_guard.dart';

void main() {
  group('guardRepositoryCall', () {
    test('returns Right with the value on success', () async {
      final result = await guardRepositoryCall(
        () async => 42,
        onError: (error) => CacheFailure('$error'),
      );

      expect(result.isRight(), isTrue);
      expect(result.getOrElse(() => -1), 42);
    });

    test('maps a thrown error to the typed failure', () async {
      final result = await guardRepositoryCall<int>(
        () async => throw StateError('db closed'),
        onError: (error) => CacheFailure('read failed: $error'),
      );

      expect(result.isLeft(), isTrue);
      final failure = result.fold((f) => f, (_) => null);
      expect(failure, isA<CacheFailure>());
      expect(failure!.message, contains('db closed'));
    });

    test('rethrows cancellation instead of wrapping it', () async {
      final cancelled = DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.cancel,
      );

      await expectLater(
        guardRepositoryCall<int>(
          () async => throw cancelled,
          onError: (error) => CacheFailure('$error'),
        ),
        throwsA(isA<DioException>()),
      );
    });
  });
}
