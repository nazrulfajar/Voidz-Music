import 'dart:math';

import 'package:dio/dio.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/endpoints.dart';

/// Jumlah maksimum percobaan ulang untuk satu request HTTP.
const int kDioMaxRetries = 2;

/// Delay dasar backoff; percobaan pertama menunggu setengah sampai satu kali
/// nilai ini.
const Duration kDioRetryBaseDelay = Duration(seconds: 1);

/// Plafon delay untuk satu percobaan ulang.
const Duration kDioRetryMaxDelay = Duration(seconds: 8);

/// Exponential backoff dengan jitter ("equal jitter").
///
/// Percobaan ke-n menunggu `min(base * 2^(n-1), maxDelay)`, dibagi menjadi
/// separuh tetap + separuh acak supaya retry antar-client tidak sinkron.
/// Dengan konstanta default total anggaran retry maksimal 3 detik.
List<Duration> buildRetryDelays({
  int retries = kDioMaxRetries,
  Duration baseDelay = kDioRetryBaseDelay,
  Duration maxDelay = kDioRetryMaxDelay,
  Random? random,
}) {
  final rng = random ?? Random.secure();
  final delays = <Duration>[];
  var ceilingMs = baseDelay.inMilliseconds;
  for (var attempt = 1; attempt <= retries; attempt++) {
    final cappedMs = min(ceilingMs, maxDelay.inMilliseconds);
    final halfMs = cappedMs ~/ 2;
    final jitterMs = halfMs == 0 ? 0 : rng.nextInt(halfMs + 1);
    delays.add(Duration(milliseconds: halfMs + jitterMs));
    ceilingMs = cappedMs * 2;
  }
  return delays;
}

/// Membuat HTTP client bersama dengan retry terbatas dan ber-jitter.
///
/// Parameter delay hanya untuk test; produksi memakai konstanta default.
Dio createDio({
  Random? random,
  Duration retryBaseDelay = kDioRetryBaseDelay,
  Duration retryMaxDelay = kDioRetryMaxDelay,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: lrclibBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
      headers: const {'Accept': 'application/json'},
    ),
  );

  dio.interceptors.add(
    RetryInterceptor(
      dio: dio,
      retries: kDioMaxRetries,
      retryDelays: buildRetryDelays(
        baseDelay: retryBaseDelay,
        maxDelay: retryMaxDelay,
        random: random,
      ),
    ),
  );

  return dio;
}

/// HTTP client untuk API publik non-YouTube (saat ini LRCLIB).
///
/// Tidak ada base URL backend yang bisa dikonfigurasi pengguna.
final dioProvider = Provider<Dio>((ref) {
  final dio = createDio();
  ref.onDispose(dio.close);
  return dio;
});
