import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/network/browse_dtos.dart';

void main() {
  group('SearchBrowseResult.fromJson', () {
    test('parses an artist for the artists filter', () {
      final result = SearchBrowseResult.fromJson(
        const {
          'result_type': 'artist',
          'browse_id': 'UC-first',
          'name': 'First Artist',
          'subscribers': '1M subscribers',
        },
        filter: 'artists',
      );

      expect(result, isA<SearchArtistResult>());
      expect(result.browseId, 'UC-first');
      expect(
        (result as SearchArtistResult).summary.subscribers,
        '1M subscribers',
      );
    });

    test('parses album and playlist for their filters', () {
      final album = SearchBrowseResult.fromJson(
        const {
          'result_type': 'album',
          'browse_id': 'MPRE-album',
          'title': 'Discovery',
          'artist': 'Daft Punk',
          'year': '2001',
        },
        filter: 'albums',
      );
      final playlist = SearchBrowseResult.fromJson(
        const {
          'result_type': 'playlist',
          'browse_id': 'VL-list',
          'title': 'Mix',
          'author': 'YouTube Music',
        },
        filter: 'playlists',
      );

      expect(album, isA<SearchAlbumResult>());
      expect((album as SearchAlbumResult).summary.title, 'Discovery');
      expect(playlist, isA<SearchPlaylistResult>());
      expect(
        (playlist as SearchPlaylistResult).summary.author,
        'YouTube Music',
      );
    });

    test('top dispatch follows result_type, songs carry no browse id', () {
      final song = SearchBrowseResult.fromJson(
        const {
          'result_type': 'song',
          'source_id': 'vid1',
          'title': 'One More Time',
          'artist': 'Daft Punk',
          'duration_ms': 200000,
        },
        filter: 'top',
      );

      expect(song, isA<SearchSongResult>());
      expect(song.browseId, isNull);
      expect((song as SearchSongResult).track.sourceId, 'vid1');
    });

    test('missing required fields throw FormatException', () {
      expect(
        () => SearchBrowseResult.fromJson(
          const {'result_type': 'artist', 'name': 'Missing ID'},
          filter: 'artists',
        ),
        throwsFormatException,
      );
      expect(
        () => SearchBrowseResult.fromJson(
          const {'result_type': 'episode', 'title': 'Nope'},
          filter: 'top',
        ),
        throwsFormatException,
      );
    });
  });
}
