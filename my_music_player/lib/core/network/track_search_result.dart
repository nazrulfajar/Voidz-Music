/// Typed song search result produced by the YouTube Music adapter.
///
/// Parsing happens once, here, so callers never depend on raw InnerTube map
/// keys. The shape mirrors the fields the app actually consumes.
class TrackSearchResult {
  const TrackSearchResult({
    required this.sourceId,
    required this.title,
    this.artist = 'Unknown Artist',
    this.album,
    required this.durationMs,
    this.thumbnailUrl,
  });

  /// Parses one song entry from a [YoutubeMusicService] search response.
  ///
  /// Throws [FormatException] when a required field is missing or malformed;
  /// [ApiService] maps that to a typed failure like any other parse error.
  factory TrackSearchResult.fromJson(Map<String, dynamic> json) {
    final sourceId = json['source_id'];
    final title = json['title'];
    final durationMs = json['duration_ms'];
    if (sourceId is! String || title is! String || durationMs is! num) {
      throw const FormatException('Invalid song search result');
    }
    return TrackSearchResult(
      sourceId: sourceId,
      title: title,
      artist: json['artist'] as String? ?? 'Unknown Artist',
      album: json['album'] as String?,
      durationMs: durationMs.toInt(),
      thumbnailUrl: json['thumbnail_url'] as String?,
    );
  }

  final String sourceId;
  final String title;
  final String artist;
  final String? album;
  final int durationMs;
  final String? thumbnailUrl;
}
