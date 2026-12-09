// ignore_for_file: invalid_annotation_target
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/track_search_result.dart';

part 'track.freezed.dart';
part 'track.g.dart';

@freezed
class Track with _$Track {
  const Track._();

  const factory Track({
    @JsonKey(name: 'source_id') required String sourceId,
    required String title,
    @Default('Unknown Artist') String artist,
    String? album,
    @JsonKey(name: 'duration_ms') required int durationMs,
    @JsonKey(name: 'thumbnail_url') String? thumbnailUrl,
    String? localThumbnailPath,
    required TrackSource source,
    String? streamUrl,
    DateTime? streamUrlExpiresAt,
    String? localAudioPath,
    @Default(false) bool isCached,
    @Default(false) bool isLiked,
    @Default(false) bool isPinned,
    int? fileSizeBytes,
    String? audioFormat,
    int? bitrateKbps,
    String? cachedQuality,
    String? cacheEtag,
    DateTime? cachedAt,
    DateTime? lastPlayedAt,
    @Default(0) int playCount,
    int? trackNumber,
    int? discNumber,
    int? year,
  }) = _Track;

  factory Track.fromJson(Map<String, dynamic> json) => _$TrackFromJson(json);

  /// Maps a typed network search result into the domain entity.
  factory Track.fromSearchResult(TrackSearchResult result) => Track(
        sourceId: result.sourceId,
        title: result.title,
        artist: result.artist,
        album: result.album,
        durationMs: result.durationMs,
        thumbnailUrl: result.thumbnailUrl,
        source: TrackSource.youtube,
      );
}
