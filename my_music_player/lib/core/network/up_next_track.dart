import '../constants/enums.dart';
import '../../shared/domain/entities/track.dart';

/// Typed up-next recommendation produced by the YouTube Music adapter.
///
/// Parsing happens once, here, so callers never depend on raw InnerTube map
/// keys. [toTrack] is the single bridge to the shared playable entity.
class UpNextTrack {
  const UpNextTrack({
    required this.sourceId,
    required this.title,
    this.artist = 'Unknown Artist',
    required this.durationMs,
    this.thumbnailUrl,
    this.source = TrackSource.youtube,
  });

  /// Parses one recommendation entry.
  ///
  /// Throws [FormatException] when a required field is missing or malformed;
  /// [ApiService] maps that to a typed failure like any other parse error.
  factory UpNextTrack.fromJson(Map<String, dynamic> json) {
    final sourceId = json['source_id'];
    final title = json['title'];
    final durationMs = json['duration_ms'];
    if (sourceId is! String || title is! String || durationMs is! num) {
      throw const FormatException('Invalid up-next track');
    }
    final rawSource = json['source'];
    return UpNextTrack(
      sourceId: sourceId,
      title: title,
      artist: json['artist'] as String? ?? 'Unknown Artist',
      durationMs: durationMs.toInt(),
      thumbnailUrl: json['thumbnail_url'] as String?,
      source: TrackSource.values.firstWhere(
        (value) => value.name == rawSource,
        orElse: () => TrackSource.youtube,
      ),
    );
  }

  final String sourceId;
  final String title;
  final String artist;
  final int durationMs;
  final String? thumbnailUrl;
  final TrackSource source;

  /// Converts to the shared playable entity.
  Track toTrack() {
    return Track(
      sourceId: sourceId,
      title: title,
      artist: artist,
      durationMs: durationMs,
      thumbnailUrl: thumbnailUrl,
      source: source,
    );
  }
}
