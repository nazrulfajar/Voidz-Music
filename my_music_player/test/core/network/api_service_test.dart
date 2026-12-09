import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/youtube_music_service.dart';
import 'package:my_music_player/core/network/youtube_resolver_service.dart';

class _FakeMusic extends YoutubeMusicService {
  Object? searchError;
  Object? albumError;
  List<Map<String, dynamic>> searchResult = const [];

  @override
  Future<List<Map<String, dynamic>>> search(
    String query, {
    String filter = 'top',
    int limit = 20,
  }) async {
    if (searchError != null) throw searchError!;
    return searchResult;
  }

  @override
  Future<Map<String, dynamic>> getAlbum(String browseId) async {
    if (albumError != null) throw albumError!;
    return {'browse_id': browseId};
  }

  @override
  void close() {}
}

class _FakeResolver extends YoutubeResolverService {
  Object? resolveError;
  Map<String, dynamic> result = {'stream_url': 'https://example.test/audio'};

  @override
  Future<Map<String, dynamic>> resolve(
    String sourceId, {
    String quality = 'medium',
  }) async {
    if (resolveError != null) throw resolveError!;
    return result;
  }

  @override
  void close() {}
}

void main() {
  late _FakeMusic music;
  late _FakeResolver resolver;
  late ApiService api;

  setUp(() {
    music = _FakeMusic();
    resolver = _FakeResolver();
    api = ApiService(music, resolver);
  });

  group('network failures', () {
    test('socket error on search becomes NetworkFailure', () async {
      music.searchError = const SocketException('offline');

      await expectLater(api.search('q'), throwsA(isA<NetworkFailure>()));
    });

    test('timeout on album details becomes NetworkFailure', () async {
      music.albumError = TimeoutException('slow');

      await expectLater(
        api.getAlbumDetails('MPRE1'),
        throwsA(isA<NetworkFailure>()),
      );
    });

    test('empty stream_url becomes ResolverFailure', () async {
      resolver.result = {'stream_url': ''};

      await expectLater(
        api.resolve('vid1'),
        throwsA(isA<ResolverFailure>()),
      );
    });
  });

  group('resolver failures', () {
    test('HTTP 403 from music service becomes ResolverFailure', () async {
      music.searchError = const YoutubeMusicException(
        'HTTP 403 pada search',
        statusCode: 403,
      );

      await expectLater(api.search('q'), throwsA(isA<ResolverFailure>()));
    });

    test('resolver exception becomes ResolverFailure', () async {
      resolver.resolveError = Exception('Gagal resolve stream YouTube: 403');

      await expectLater(
        api.resolve('vid1'),
        throwsA(isA<ResolverFailure>()),
      );
    });

    test('unsupported source is a typed ResolverFailure, not unimplemented',
        () async {
      await expectLater(
        api.resolve('vid1', source: 'spotify'),
        throwsA(isA<ResolverFailure>()),
      );
    });
  });

  group('cancellation', () {
    test('Dio cancel token is rethrown, not wrapped in a Failure', () async {
      resolver.resolveError = DioException(
        requestOptions: RequestOptions(path: '/resolve'),
        type: DioExceptionType.cancel,
      );

      await expectLater(
        api.resolve('vid1'),
        throwsA(
          isA<DioException>()
              .having((e) => e.type, 'type', DioExceptionType.cancel),
        ),
      );
    });
  });

  test('successful search still returns tracks', () async {
    music.searchResult = [
      {
        'source_id': 'vid1',
        'title': 'Song',
        'artist': 'Artist',
        'duration_ms': 1000,
        'source': 'youtube',
      },
    ];

    final tracks = await api.search('q');

    expect(tracks, hasLength(1));
    expect(tracks.first.sourceId, 'vid1');
  });
}
