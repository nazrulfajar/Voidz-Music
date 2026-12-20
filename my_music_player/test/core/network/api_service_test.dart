import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/browse_dtos.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
import 'package:my_music_player/core/network/track_search_result.dart';
import 'package:my_music_player/core/network/youtube_music_service.dart';
import 'package:my_music_player/core/network/youtube_resolver_service.dart';

class _FakeMusic extends YoutubeMusicService {
  Object? searchError;
  Object? albumError;
  List<SearchBrowseResult> searchResult = const [];

  @override
  Future<List<SearchBrowseResult>> search(
    String query, {
    String filter = 'top',
    int limit = 20,
  }) async {
    if (searchError != null) throw searchError!;
    return searchResult;
  }

  @override
  Future<AlbumDetailsDto> getAlbum(String browseId) async {
    if (albumError != null) throw albumError!;
    return AlbumDetailsDto(browseId: browseId, title: 'Album');
  }

  @override
  void close() {}
}

class _FakeResolver extends YoutubeResolverService {
  Object? resolveError;
  ResolvedStream result =
      const ResolvedStream(streamUrl: 'https://example.test/audio');

  @override
  Future<ResolvedStream> resolve(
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
      resolver.result = const ResolvedStream(streamUrl: '');

      await expectLater(
        api.resolveStream('vid1'),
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
        api.resolveStream('vid1'),
        throwsA(isA<ResolverFailure>()),
      );
    });

    test('unsupported source is a typed ResolverFailure, not unimplemented',
        () async {
      await expectLater(
        api.resolveStream('vid1', source: 'spotify'),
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
        api.resolveStream('vid1'),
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
        SearchArtistResult(
          ArtistSummaryDto(
            browseId: 'UC-first',
            name: 'First Artist',
            subscribers: '1M subscribers',
          ),
        ),
        SearchArtistResult(
          ArtistSummaryDto(browseId: 'UC-second', name: 'Second Artist'),
        ),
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
        SearchAlbumResult(
          AlbumSummaryDto(
            browseId: 'MPRE-album',
            title: 'Discovery',
            artist: 'Daft Punk',
            year: '2001',
          ),
        ),
        SearchSongResult(
          TrackSearchResult(
            sourceId: 'vid1',
            title: 'One More Time',
            artist: 'Daft Punk',
            durationMs: 200000,
          ),
        ),
        SearchPlaylistResult(
          PlaylistSummaryDto(
            browseId: 'VL-list',
            title: 'Mix',
            author: 'YouTube Music',
          ),
        ),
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
        SearchArtistResult(
          ArtistSummaryDto(browseId: 'UC-ok', name: 'OK Artist'),
        ),
        SearchUnparseableResult(),
        SearchArtistResult(
          ArtistSummaryDto(browseId: 'UC-ok-2', name: 'Also OK'),
        ),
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
    test('returns the full typed stream from the resolver', () async {
      resolver.result = ResolvedStream(
        streamUrl: 'https://example.test/audio',
        expiresAt: DateTime.utc(2030, 1, 2, 3, 4, 5),
        format: 'Opus',
        bitrateKbps: 128,
        fileSizeBytes: 300000,
        headers: const {'User-Agent': 'agent', 'Accept-Encoding': 'identity'},
      );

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
      resolver.result =
          const ResolvedStream(streamUrl: 'https://example.test/audio');

      final stream = await api.resolveStream('vid1');

      expect(stream.streamUrl, 'https://example.test/audio');
      expect(stream.expiresAt, isNull);
      expect(stream.format, isNull);
      expect(stream.bitrateKbps, isNull);
      expect(stream.fileSizeBytes, isNull);
      expect(stream.headers, isNull);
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
  });

  test('successful search still returns tracks', () async {
    music.searchResult = const [
      SearchSongResult(
        TrackSearchResult(
          sourceId: 'vid1',
          title: 'Song',
          artist: 'Artist',
          durationMs: 1000,
        ),
      ),
    ];

    final tracks = await api.search('q');

    expect(tracks, hasLength(1));
    expect(tracks.first.sourceId, 'vid1');
  });
}
