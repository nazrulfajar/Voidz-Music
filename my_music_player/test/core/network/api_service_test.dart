import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/browse_dtos.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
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

class _LegacyFakeApi extends ApiService {
  _LegacyFakeApi(super._music, super._resolver);

  Map<String, dynamic> result = const {'stream_url': 'https://example.test/x'};

  @override
  Future<Map<String, dynamic>> resolve(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async =>
      result;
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

  group('searchArtistsOrAlbums', () {
    test('parses artists in order into typed results', () async {
      music.searchResult = const [
        {
          'result_type': 'artist',
          'browse_id': 'UC-first',
          'name': 'First Artist',
          'subscribers': '1M subscribers',
        },
        {
          'result_type': 'artist',
          'browse_id': 'UC-second',
          'name': 'Second Artist',
        },
      ];

      final results = await api.searchArtistsOrAlbums('q', 'artists');

      expect(results, hasLength(2));
      expect(results[0], isA<SearchArtistResult>());
      expect(
        (results[0] as SearchArtistResult).summary.browseId,
        'UC-first',
      );
      expect(results[0].browseId, 'UC-first');
      expect(
        (results[1] as SearchArtistResult).summary.name,
        'Second Artist',
      );
    });

    test('top dispatch preserves mixed order and count', () async {
      music.searchResult = const [
        {
          'result_type': 'album',
          'browse_id': 'MPRE-album',
          'title': 'Discovery',
          'artist': 'Daft Punk',
          'year': '2001',
        },
        {
          'result_type': 'song',
          'source_id': 'vid1',
          'title': 'One More Time',
          'artist': 'Daft Punk',
          'duration_ms': 200000,
        },
        {
          'result_type': 'playlist',
          'browse_id': 'VL-list',
          'title': 'Mix',
          'author': 'YouTube Music',
        },
      ];

      final results = await api.searchArtistsOrAlbums('q', 'top');

      expect(results, hasLength(3));
      expect(results[0], isA<SearchAlbumResult>());
      expect(
        (results[0] as SearchAlbumResult).summary.title,
        'Discovery',
      );
      expect(results[1], isA<SearchSongResult>());
      expect(
        (results[1] as SearchSongResult).track.title,
        'One More Time',
      );
      expect(results[2], isA<SearchPlaylistResult>());
      expect((results[2] as SearchPlaylistResult).summary.title, 'Mix');
    });

    test('a malformed entry keeps its slot as an unparseable placeholder',
        () async {
      music.searchResult = const [
        {
          'result_type': 'artist',
          'browse_id': 'UC-ok',
          'name': 'OK Artist',
        },
        {'result_type': 'artist', 'name': 'Missing ID'},
        {
          'result_type': 'artist',
          'browse_id': 'UC-ok-2',
          'name': 'Also OK',
        },
      ];

      final results = await api.searchArtistsOrAlbums('q', 'artists');

      expect(results, hasLength(3));
      expect(results[0], isA<SearchArtistResult>());
      expect(results[1], isA<SearchUnparseableResult>());
      expect(results[1].browseId, isNull);
      expect(results[2], isA<SearchArtistResult>());
    });

    test('socket error becomes NetworkFailure with the filter context',
        () async {
      music.searchError = const SocketException('offline');

      await expectLater(
        api.searchArtistsOrAlbums('q', 'artists'),
        throwsA(
          isA<NetworkFailure>().having(
            (failure) => failure.message,
            'message',
            contains('Gagal mencari artists'),
          ),
        ),
      );
    });

    test('cancellation is rethrown, not wrapped or turned into a placeholder',
        () async {
      music.searchError = DioException(
        requestOptions: RequestOptions(path: '/search'),
        type: DioExceptionType.cancel,
      );

      await expectLater(
        api.searchArtistsOrAlbums('q', 'albums'),
        throwsA(
          isA<DioException>()
              .having((e) => e.type, 'type', DioExceptionType.cancel),
        ),
      );
    });
  });

  group('resolveStream', () {
    test('parses a full legacy payload into a typed ResolvedStream', () async {
      resolver.result = {
        'stream_url': 'https://example.test/audio',
        'expires_at': '2030-01-02T03:04:05.000Z',
        'format': 'Opus',
        'bitrate_kbps': 128,
        'file_size_bytes': 300000,
        'headers': {'User-Agent': 'agent', 'Accept-Encoding': 'identity'},
      };

      final stream = await api.resolveStream('vid1');

      expect(stream, isA<ResolvedStream>());
      expect(stream.streamUrl, 'https://example.test/audio');
      expect(stream.expiresAt, DateTime.utc(2030, 1, 2, 3, 4, 5));
      expect(stream.format, 'Opus');
      expect(stream.bitrateKbps, 128);
      expect(stream.fileSizeBytes, 300000);
      expect(stream.headers,
          {'User-Agent': 'agent', 'Accept-Encoding': 'identity'});
    });

    test('absent optionals stay null', () async {
      resolver.result = {'stream_url': 'https://example.test/audio'};

      final stream = await api.resolveStream('vid1');

      expect(stream.streamUrl, 'https://example.test/audio');
      expect(stream.expiresAt, isNull);
      expect(stream.format, isNull);
      expect(stream.bitrateKbps, isNull);
      expect(stream.fileSizeBytes, isNull);
      expect(stream.headers, isNull);
    });

    test('malformed expiry stays null without failing the stream', () async {
      for (final expiresAt in ['not-a-date', 123]) {
        resolver.result = {
          'stream_url': 'https://example.test/audio',
          'expires_at': expiresAt,
        };

        final stream = await api.resolveStream('vid1');

        expect(stream.streamUrl, 'https://example.test/audio');
        expect(stream.expiresAt, isNull);
      }
    });

    test('headers are coerced with toString and numbers with toInt', () async {
      resolver.result = {
        'stream_url': 'https://example.test/audio',
        'bitrate_kbps': 128.0,
        'headers': {1: true, 'User-Agent': 42},
      };

      final stream = await api.resolveStream('vid1');

      expect(stream.bitrateKbps, 128);
      expect(stream.headers, {'1': 'true', 'User-Agent': '42'});
    });

    test('malformed payloads become ResolverFailure', () async {
      for (final result in [
        {'stream_url': ''},
        {'stream_url': 'https://example.test/audio', 'bitrate_kbps': '128'},
        {'stream_url': 'https://example.test/audio', 'format': 7},
        {'stream_url': 'https://example.test/audio', 'headers': 'nope'},
      ]) {
        resolver.result = result;

        await expectLater(
          api.resolveStream('vid1'),
          throwsA(isA<ResolverFailure>()),
        );
      }
    });

    test('cancellation passes through and unsupported source is typed',
        () async {
      await expectLater(
        api.resolveStream('vid1', source: 'spotify'),
        throwsA(isA<ResolverFailure>()),
      );

      resolver.resolveError = DioException(
        requestOptions: RequestOptions(path: '/resolve'),
        type: DioExceptionType.cancel,
      );
      await expectLater(
        api.resolveStream('vid1'),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
    });

    test('an existing legacy resolve override feeds resolveStream', () async {
      final legacyApi = _LegacyFakeApi(music, resolver)
        ..result = {
          'stream_url': 'https://example.test/from-legacy-fake',
          'format': 'AAC',
          'file_size_bytes': 42,
        };

      final stream = await legacyApi.resolveStream('vid1');

      expect(stream.streamUrl, 'https://example.test/from-legacy-fake');
      expect(stream.format, 'AAC');
      expect(stream.fileSizeBytes, 42);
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
