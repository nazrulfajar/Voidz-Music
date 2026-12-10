import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/network/browse_dtos.dart';

void main() {
  test('artist details DTO parses every section once', () {
    final dto = ArtistDetailsDto.fromJson({
      'browse_id': 'UC1',
      'name': 'Daft Punk',
      'description': 'French duo',
      'subscribers': '10M',
      'thumbnail_url': 'https://img/a',
      'top_songs': [
        {
          'source_id': 't1',
          'title': 'One More Time',
          'duration_ms': 1000,
          'source': 'youtube',
        },
      ],
      'albums': [
        {'browse_id': 'MPRE1', 'title': 'Discovery'},
      ],
      'singles': [
        {'browse_id': 'MPRE2', 'title': 'Get Lucky', 'year': '2013'},
      ],
      'playlists': [
        {'browse_id': 'VL1', 'title': 'Best of'},
      ],
    });

    expect(dto.browseId, 'UC1');
    expect(dto.name, 'Daft Punk');
    expect(dto.description, 'French duo');
    expect(dto.topSongs.single.sourceId, 't1');
    expect(dto.albums.single.title, 'Discovery');
    expect(dto.singles.single.year, '2013');
    expect(dto.playlists.single.browseId, 'VL1');
  });

  test('album details DTO parses metadata and tracks', () {
    final dto = AlbumDetailsDto.fromJson({
      'browse_id': 'MPRE1',
      'title': 'Discovery',
      'artist': 'Daft Punk',
      'year': '2001',
      'track_count': 14,
      'duration': '61 min',
      'tracks': [
        {
          'source_id': 't1',
          'title': 'One More Time',
          'duration_ms': 1000,
          'source': 'youtube',
        },
      ],
    });

    expect(dto.title, 'Discovery');
    expect(dto.trackCount, 14);
    expect(dto.tracks.single.title, 'One More Time');
  });

  test('playlist details DTO parses author and tracks', () {
    final dto = PlaylistDetailsDto.fromJson({
      'browse_id': 'VL1',
      'title': 'Best of',
      'author': 'Someone',
      'track_count': 1,
      'tracks': [
        {
          'source_id': 't1',
          'title': 'One More Time',
          'duration_ms': 1000,
          'source': 'youtube',
        },
      ],
    });

    expect(dto.author, 'Someone');
    expect(dto.trackCount, 1);
    expect(dto.tracks.single.sourceId, 't1');
  });

  test('a malformed payload is a FormatException', () {
    expect(
      () => PlaylistDetailsDto.fromJson({'title': 'missing id'}),
      throwsFormatException,
    );
  });
}
