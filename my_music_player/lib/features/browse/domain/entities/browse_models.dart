// ignore_for_file: invalid_annotation_target
import 'package:freezed_annotation/freezed_annotation.dart';
import '../../../../core/network/browse_dtos.dart';
import '../../../../shared/domain/entities/track.dart';

part 'browse_models.freezed.dart';
part 'browse_models.g.dart';

@freezed
class ArtistItem with _$ArtistItem {
  @JsonSerializable(fieldRename: FieldRename.snake)
  const factory ArtistItem({
    required String browseId,
    required String name,
    String? thumbnailUrl,
    String? subscribers,
  }) = _ArtistItem;

  factory ArtistItem.fromJson(Map<String, dynamic> json) =>
      _$ArtistItemFromJson(json);

  /// Builds from the typed API payload; presentation never sees a raw map.
  factory ArtistItem.fromSummary(ArtistSummaryDto dto) => ArtistItem(
        browseId: dto.browseId,
        name: dto.name,
        thumbnailUrl: dto.thumbnailUrl,
        subscribers: dto.subscribers,
      );
}

@freezed
class AlbumItem with _$AlbumItem {
  @JsonSerializable(fieldRename: FieldRename.snake)
  const factory AlbumItem({
    required String browseId,
    required String title,
    String? artist,
    String? year,
    String? thumbnailUrl,
  }) = _AlbumItem;

  factory AlbumItem.fromJson(Map<String, dynamic> json) =>
      _$AlbumItemFromJson(json);

  /// Builds from the typed API payload; presentation never sees a raw map.
  factory AlbumItem.fromSummary(AlbumSummaryDto dto) => AlbumItem(
        browseId: dto.browseId,
        title: dto.title,
        artist: dto.artist,
        year: dto.year,
        thumbnailUrl: dto.thumbnailUrl,
      );
}

@freezed
class ArtistDetails with _$ArtistDetails {
  @JsonSerializable(fieldRename: FieldRename.snake)
  const factory ArtistDetails({
    required String browseId,
    required String name,
    String? description,
    String? views,
    String? subscribers,
    String? thumbnailUrl,
    @Default([]) List<Track> topSongs,
    @Default([]) List<AlbumItem> albums,
    @Default([]) List<AlbumItem> singles,
    @Default([]) List<PlaylistItem> playlists,
  }) = _ArtistDetails;

  factory ArtistDetails.fromJson(Map<String, dynamic> json) =>
      _$ArtistDetailsFromJson(json);

  /// Builds from the typed API payload; presentation never sees a raw map.
  factory ArtistDetails.fromDto(ArtistDetailsDto dto) => ArtistDetails(
        browseId: dto.browseId,
        name: dto.name,
        description: dto.description,
        subscribers: dto.subscribers,
        thumbnailUrl: dto.thumbnailUrl,
        topSongs: dto.topSongs,
        albums: dto.albums.map(AlbumItem.fromSummary).toList(),
        singles: dto.singles.map(AlbumItem.fromSummary).toList(),
        playlists: dto.playlists.map(PlaylistItem.fromSummary).toList(),
      );
}

@freezed
class AlbumDetails with _$AlbumDetails {
  @JsonSerializable(fieldRename: FieldRename.snake)
  const factory AlbumDetails({
    required String browseId,
    required String title,
    String? artist,
    String? year,
    int? trackCount,
    String? duration,
    String? thumbnailUrl,
    @Default([]) List<Track> tracks,
  }) = _AlbumDetails;

  factory AlbumDetails.fromJson(Map<String, dynamic> json) =>
      _$AlbumDetailsFromJson(json);

  /// Builds from the typed API payload; presentation never sees a raw map.
  factory AlbumDetails.fromDto(AlbumDetailsDto dto) => AlbumDetails(
        browseId: dto.browseId,
        title: dto.title,
        artist: dto.artist,
        year: dto.year,
        trackCount: dto.trackCount,
        duration: dto.duration,
        thumbnailUrl: dto.thumbnailUrl,
        tracks: dto.tracks,
      );
}

@freezed
class PlaylistItem with _$PlaylistItem {
  @JsonSerializable(fieldRename: FieldRename.snake)
  const factory PlaylistItem({
    required String browseId,
    required String title,
    String? author,
    String? itemCount,
    String? thumbnailUrl,
  }) = _PlaylistItem;

  factory PlaylistItem.fromJson(Map<String, dynamic> json) =>
      _$PlaylistItemFromJson(json);

  /// Builds from the typed API payload; presentation never sees a raw map.
  factory PlaylistItem.fromSummary(PlaylistSummaryDto dto) => PlaylistItem(
        browseId: dto.browseId,
        title: dto.title,
        author: dto.author,
        thumbnailUrl: dto.thumbnailUrl,
      );
}

@freezed
class PlaylistDetails with _$PlaylistDetails {
  @JsonSerializable(fieldRename: FieldRename.snake)
  const factory PlaylistDetails({
    required String browseId,
    required String title,
    String? author,
    int? trackCount,
    String? thumbnailUrl,
    @Default([]) List<Track> tracks,
  }) = _PlaylistDetails;

  factory PlaylistDetails.fromJson(Map<String, dynamic> json) =>
      _$PlaylistDetailsFromJson(json);

  /// Builds from the typed API payload; presentation never sees a raw map.
  factory PlaylistDetails.fromDto(PlaylistDetailsDto dto) => PlaylistDetails(
        browseId: dto.browseId,
        title: dto.title,
        author: dto.author,
        trackCount: dto.trackCount,
        thumbnailUrl: dto.thumbnailUrl,
        tracks: dto.tracks,
      );
}
