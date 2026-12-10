import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/lyrics/data/models/lyrics_cache_model.dart';
import 'package:my_music_player/features/lyrics/data/repositories/lyrics_repository_impl.dart';
import 'package:my_music_player/features/lyrics/domain/entities/lyrics.dart'
    as entity;

class _MemoryCache implements LyricsCacheStore {
  final Map<String, LyricsCacheModel> items = {};

  @override
  Future<LyricsCacheModel?> findBySourceId(String sourceId) async =>
      items[sourceId];

  @override
  Future<void> put(LyricsCacheModel model) async {
    items[model.sourceId] = model;
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter();

  int calls = 0;
  Object? error;
  ResponseBody body = ResponseBody.fromString(
    jsonEncode({'syncedLyrics': '[00:01.000] hello', 'plainLyrics': 'hello'}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (error != null) throw error!;
    return body;
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _MemoryCache cache;
  late _Adapter adapter;
  late Dio dio;
  late LyricsRepositoryImpl repo;
  final now = DateTime.utc(2026, 12, 10, 12);

  LyricsRepositoryImpl build({DateTime? clock}) => LyricsRepositoryImpl(
        cache: cache,
        dio: dio,
        now: () => clock ?? now,
      );

  setUp(() {
    cache = _MemoryCache();
    adapter = _Adapter();
    dio = Dio(BaseOptions(baseUrl: 'https://lrclib.test'));
    dio.httpClientAdapter = adapter;
    repo = build();
  });

  test('404 is a legitimate notFound result and is cached', () async {
    adapter.body = ResponseBody.fromString('{}', 404, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });

    final result = await repo.getLyrics('vid1', 'Title', 'Artist');

    expect(result.isRight(), isTrue);
    final lyrics = result.getOrElse(() => throw StateError('expected right'));
    expect(lyrics.type, entity.LyricsType.notFound);
    expect(cache.items['vid1']?.lyricsType, LyricsType.notFound);
    expect(cache.items['vid1']?.fetchedAt, now);
  });

  test('cached notFound within TTL does not hit the network again', () async {
    cache.items['vid1'] = LyricsCacheModel()
      ..sourceId = 'vid1'
      ..lyricsType = LyricsType.notFound
      ..fetchedAt = now.subtract(const Duration(days: 1));

    final result = await repo.getLyrics('vid1', 'Title', 'Artist');

    expect(adapter.calls, 0);
    expect(result.isRight(), isTrue);
    expect(
      result.getOrElse(() => throw StateError('expected right')).type,
      entity.LyricsType.notFound,
    );
  });

  test('cached notFound past TTL is refetched', () async {
    cache.items['vid1'] = LyricsCacheModel()
      ..sourceId = 'vid1'
      ..lyricsType = LyricsType.notFound
      ..fetchedAt =
          now.subtract(kLyricsNotFoundTtl + const Duration(minutes: 1));

    await repo.getLyrics('vid1', 'Title', 'Artist');

    expect(adapter.calls, 1);
  });

  test('timeout is a NetworkFailure, not notFound, and is not cached',
      () async {
    adapter.error = DioException(
      requestOptions: RequestOptions(path: '/api/get'),
      type: DioExceptionType.receiveTimeout,
    );

    final result = await repo.getLyrics('vid1', 'Title', 'Artist');

    expect(result.isLeft(), isTrue);
    final failure = result.fold((f) => f, (_) => throw StateError('right'));
    expect(failure, isA<NetworkFailure>());
    expect(cache.items, isEmpty);
  });

  test('5xx is a NetworkFailure and is not cached', () async {
    adapter.body = ResponseBody.fromString('boom', 503, headers: {
      Headers.contentTypeHeader: [Headers.textPlainContentType],
    });

    final result = await repo.getLyrics('vid1', 'Title', 'Artist');

    expect(result.isLeft(), isTrue);
    expect(
      result.fold((f) => f, (_) => throw StateError('right')),
      isA<NetworkFailure>(),
    );
    expect(cache.items, isEmpty);
  });

  test('successful fetch caches lyrics and later reads come from cache',
      () async {
    final first = await repo.getLyrics('vid1', 'Title', 'Artist');
    final second = await repo.getLyrics('vid1', 'Title', 'Artist');

    expect(first.isRight(), isTrue);
    expect(second.isRight(), isTrue);
    expect(adapter.calls, 1);
    expect(cache.items['vid1']?.lyricsType, LyricsType.synced);
    expect(
      second.getOrElse(() => throw StateError('right')).syncedLyrics,
      '[00:01.000] hello',
    );
  });

  test('cancellation is rethrown, not converted to a Failure', () async {
    adapter.error = DioException(
      requestOptions: RequestOptions(path: '/api/get'),
      type: DioExceptionType.cancel,
    );

    await expectLater(
      repo.getLyrics('vid1', 'Title', 'Artist'),
      throwsA(
        isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.cancel),
      ),
    );
  });

  test('instrumental response is cached as notFound', () async {
    adapter.body = ResponseBody.fromString(
      jsonEncode({'instrumental': true}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

    final result = await repo.getLyrics('vid1', 'Title', 'Artist');

    expect(
      result.getOrElse(() => throw StateError('right')).type,
      entity.LyricsType.notFound,
    );
    expect(cache.items['vid1']?.lyricsType, LyricsType.notFound);
  });
}
