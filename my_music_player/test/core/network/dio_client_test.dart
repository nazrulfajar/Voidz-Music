import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/network/dio_client.dart';

class _CountingAdapter implements HttpClientAdapter {
  _CountingAdapter({required this.failures});

  final int failures;
  int calls = 0;
  bool closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    final status = calls <= failures ? 503 : 200;
    return ResponseBody.fromString(
      status == 200 ? 'ok' : 'busy',
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.textPlainContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {
    closed = true;
  }
}

void main() {
  test('retry delays back off exponentially with jitter and a total cap', () {
    final delays = buildRetryDelays(random: Random(1));

    expect(delays, hasLength(kDioMaxRetries));
    // Attempt 1: half of the base delay plus jitter, never above base.
    expect(delays[0].inMilliseconds, inInclusiveRange(500, 1000));
    // Attempt 2: the doubled ceiling, capped.
    expect(delays[1].inMilliseconds, inInclusiveRange(1000, 2000));
    expect(delays[1], greaterThanOrEqualTo(delays[0]));
    final total = delays.fold(Duration.zero, (sum, delay) => sum + delay);
    expect(total, lessThanOrEqualTo(const Duration(seconds: 3)));
  });

  test('retry delays are jittered, not fixed', () {
    final firstDelays = {
      for (var seed = 0; seed < 10; seed++)
        buildRetryDelays(random: Random(seed)).first.inMilliseconds,
    };
    expect(firstDelays.length, greaterThan(1));
  });

  test('retries a retryable failure within the attempt budget', () async {
    final adapter = _CountingAdapter(failures: kDioMaxRetries);
    final dio = createDio(
      random: Random(7),
      retryBaseDelay: const Duration(milliseconds: 1),
      retryMaxDelay: const Duration(milliseconds: 2),
    );
    dio.httpClientAdapter = adapter;

    final response = await dio.get<String>('/retry');

    expect(response.statusCode, 200);
    expect(adapter.calls, kDioMaxRetries + 1);
  });

  test('does not retry past the attempt budget', () async {
    final adapter = _CountingAdapter(failures: kDioMaxRetries + 1);
    final dio = createDio(
      random: Random(7),
      retryBaseDelay: const Duration(milliseconds: 1),
      retryMaxDelay: const Duration(milliseconds: 2),
    );
    dio.httpClientAdapter = adapter;

    await expectLater(dio.get<String>('/retry'), throwsA(isA<DioException>()));
    expect(adapter.calls, kDioMaxRetries + 1);
  });

  test('dioProvider closes the client on dispose', () {
    final container = ProviderContainer();
    final dio = container.read(dioProvider);
    final adapter = _CountingAdapter(failures: 0);
    dio.httpClientAdapter = adapter;

    container.dispose();

    expect(adapter.closed, isTrue);
  });
}
