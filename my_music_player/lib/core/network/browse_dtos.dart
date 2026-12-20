import '../../shared/domain/entities/track.dart';
import 'track_search_result.dart';

/// Typed artist summary from a search or a browse shelf.
class ArtistSummaryDto {
  const ArtistSummaryDto({
    required this.browseId,
    required this.name,
    this.thumbnailUrl,
    this.subscribers,
  });

  factory ArtistSummaryDto.fromJson(Map<String, dynamic> json) {
    final browseId = json['browse_id'];
    final name = json['name'];
    if (browseId is! String || name is! String) {
      throw const FormatException('Invalid artist summary');
    }
    return ArtistSummaryDto(
      browseId: browseId,
      name: name,
      thumbnailUrl: json['thumbnail_url'] as String?,
      subscribers: json['subscribers'] as String?,
    );
  }

  final String browseId;
  final String name;
  final String? thumbnailUrl;
  final String? subscribers;
}

/// Typed album summary from a search or a browse shelf.
class AlbumSummaryDto {
  const AlbumSummaryDto({
    required this.browseId,
    required this.title,
    this.artist,
    this.year,
    this.thumbnailUrl,
  });

  factory AlbumSummaryDto.fromJson(Map<String, dynamic> json) {
    final browseId = json['browse_id'];
    final title = json['title'];
    if (browseId is! String || title is! String) {
      throw const FormatException('Invalid album summary');
    }
    return AlbumSummaryDto(
      browseId: browseId,
      title: title,
      artist: json['artist'] as String?,
      year: json['year'] as String?,
      thumbnailUrl: json['thumbnail_url'] as String?,
    );
  }

  final String browseId;
  final String title;
  final String? artist;
  final String? year;
  final String? thumbnailUrl;
}

/// Typed playlist summary from a search or a browse shelf.
class PlaylistSummaryDto {
  const PlaylistSummaryDto({
    required this.browseId,
    required this.title,
    this.author,
    this.thumbnailUrl,
  });

  factory PlaylistSummaryDto.fromJson(Map<String, dynamic> json) {
    final browseId = json['browse_id'];
    final title = json['title'];
    if (browseId is! String || title is! String) {
      throw const FormatException('Invalid playlist summary');
    }
    return PlaylistSummaryDto(
      browseId: browseId,
      title: title,
      author: json['author'] as String?,
      thumbnailUrl: json['thumbnail_url'] as String?,
    );
  }

  final String browseId;
  final String title;
  final String? author;
  final String? thumbnailUrl;
}

/// Typed artist page payload from the YouTube Music adapter.
class ArtistDetailsDto {
  const ArtistDetailsDto({
    required this.browseId,
    required this.name,
    this.description,
    this.subscribers,
    this.thumbnailUrl,
    this.topSongs = const [],
    this.albums = const [],
    this.singles = const [],
    this.playlists = const [],
  });

  factory ArtistDetailsDto.fromJson(Map<String, dynamic> json) {
    final browseId = json['browse_id'];
    final name = json['name'];
    if (browseId is! String || name is! String) {
      throw const FormatException('Invalid artist details');
    }
    List<Map<String, dynamic>> maps(Object? value) =>
        (value as List? ?? const []).whereType<Map<String, dynamic>>().toList();
    return ArtistDetailsDto(
      browseId: browseId,
      name: name,
      description: json['description'] as String?,
      subscribers: json['subscribers'] as String?,
      thumbnailUrl: json['thumbnail_url'] as String?,
      topSongs: maps(json['top_songs']).map(Track.fromJson).toList(),
      albums: maps(json['albums']).map(AlbumSummaryDto.fromJson).toList(),
      singles: maps(json['singles']).map(AlbumSummaryDto.fromJson).toList(),
      playlists:
          maps(json['playlists']).map(PlaylistSummaryDto.fromJson).toList(),
    );
  }

  final String browseId;
  final String name;
  final String? description;
  final String? subscribers;
  final String? thumbnailUrl;
  final List<Track> topSongs;
  final List<AlbumSummaryDto> albums;
  final List<AlbumSummaryDto> singles;
  final List<PlaylistSummaryDto> playlists;
}

/// Typed album page payload from the YouTube Music adapter.
class AlbumDetailsDto {
  const AlbumDetailsDto({
    required this.browseId,
    required this.title,
    this.artist,
    this.year,
    this.trackCount,
    this.duration,
    this.thumbnailUrl,
    this.tracks = const [],
  });

  factory AlbumDetailsDto.fromJson(Map<String, dynamic> json) {
    final browseId = json['browse_id'];
    final title = json['title'];
    if (browseId is! String || title is! String) {
      throw const FormatException('Invalid album details');
    }
    return AlbumDetailsDto(
      browseId: browseId,
      title: title,
      artist: json['artist'] as String?,
      year: json['year'] as String?,
      trackCount: (json['track_count'] as num?)?.toInt(),
      duration: json['duration'] as String?,
      thumbnailUrl: json['thumbnail_url'] as String?,
      tracks: (json['tracks'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList(),
    );
  }

  final String browseId;
  final String title;
  final String? artist;
  final String? year;
  final int? trackCount;
  final String? duration;
  final String? thumbnailUrl;
  final List<Track> tracks;
}

/// Typed playlist page payload from the YouTube Music adapter.
class PlaylistDetailsDto {
  const PlaylistDetailsDto({
    required this.browseId,
    required this.title,
    this.author,
    this.trackCount,
    this.thumbnailUrl,
    this.tracks = const [],
  });

  factory PlaylistDetailsDto.fromJson(Map<String, dynamic> json) {
    final browseId = json['browse_id'];
    final title = json['title'];
    if (browseId is! String || title is! String) {
      throw const FormatException('Invalid playlist details');
    }
    return PlaylistDetailsDto(
      browseId: browseId,
      title: title,
      author: json['author'] as String?,
      trackCount: (json['track_count'] as num?)?.toInt(),
      thumbnailUrl: json['thumbnail_url'] as String?,
      tracks: (json['tracks'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList(),
    );
  }

  final String browseId;
  final String title;
  final String? author;
  final int? trackCount;
  final String? thumbnailUrl;
  final List<Track> tracks;
}

/// Typed browse search result produced by the YouTube Music adapter.
///
/// One entry of a non-song search (`artists`/`albums`/`playlists`, or a
/// mixed `top` response). Parsing happens once, here, so callers never
/// depend on raw InnerTube map keys or `result_type` strings.
sealed class SearchBrowseResult {
  const SearchBrowseResult();

  /// Parses one search entry for [filter]; `top` (and any other filter)
  /// dispatches on `result_type`, mirroring the adapter.
  ///
  /// Throws [FormatException] when a required field is missing or
  /// malformed; `ApiService` turns that into a
  /// [SearchUnparseableResult] per entry instead of failing the search.
  factory SearchBrowseResult.fromJson(
    Map<String, dynamic> json, {
    required String filter,
  }) {
    switch (filter) {
      case 'artists':
        return SearchArtistResult(ArtistSummaryDto.fromJson(json));
      case 'albums':
        return SearchAlbumResult(AlbumSummaryDto.fromJson(json));
      case 'playlists':
        return SearchPlaylistResult(PlaylistSummaryDto.fromJson(json));
      case 'songs':
        return SearchSongResult(TrackSearchResult.fromJson(json));
      default:
        switch (json['result_type']) {
          case 'artist':
            return SearchArtistResult(ArtistSummaryDto.fromJson(json));
          case 'album':
            return SearchAlbumResult(AlbumSummaryDto.fromJson(json));
          case 'playlist':
            return SearchPlaylistResult(PlaylistSummaryDto.fromJson(json));
          case 'song':
            return SearchSongResult(TrackSearchResult.fromJson(json));
          default:
            throw const FormatException('Invalid search result type');
        }
    }
  }

  /// Browse id for artist/album/playlist results, else null.
  String? get browseId => null;
}

final class SearchArtistResult extends SearchBrowseResult {
  const SearchArtistResult(this.summary);

  final ArtistSummaryDto summary;

  @override
  String? get browseId => summary.browseId;
}

final class SearchAlbumResult extends SearchBrowseResult {
  const SearchAlbumResult(this.summary);

  final AlbumSummaryDto summary;

  @override
  String? get browseId => summary.browseId;
}

final class SearchPlaylistResult extends SearchBrowseResult {
  const SearchPlaylistResult(this.summary);

  final PlaylistSummaryDto summary;

  @override
  String? get browseId => summary.browseId;
}

final class SearchSongResult extends SearchBrowseResult {
  const SearchSongResult(this.track);

  final TrackSearchResult track;
}

/// Placeholder for one entry that could not be parsed. Keeping it in the
/// list preserves the result count and order; the UI shows a fallback row.
final class SearchUnparseableResult extends SearchBrowseResult {
  const SearchUnparseableResult();
}
