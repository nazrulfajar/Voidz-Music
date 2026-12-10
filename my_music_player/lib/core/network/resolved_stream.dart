/// Typed resolved stream produced by the on-device resolver.
///
/// Parsing happens once, here, so callers never depend on raw resolver map
/// keys. The shape mirrors the fields the app actually consumes:
/// [streamUrl] is required by playback, the rest are optional metadata.
class ResolvedStream {
  const ResolvedStream({
    required this.streamUrl,
    this.expiresAt,
    this.format,
    this.bitrateKbps,
    this.fileSizeBytes,
    this.headers,
  });

  /// Parses one legacy resolver payload.
  ///
  /// Throws [FormatException] when a present field (except `expires_at`,
  /// which stays null when malformed) is malformed. [ApiService] maps
  /// that to a typed failure like any other parse error.
  factory ResolvedStream.fromJson(Map<String, dynamic> json) {
    final streamUrl = json['stream_url'];
    if (streamUrl is! String || streamUrl.isEmpty) {
      throw const FormatException('Invalid resolved stream');
    }
    return ResolvedStream(
      streamUrl: streamUrl,
      // Callers used DateTime.tryParse(value ?? ''), so a missing or
      // malformed expiry stays null instead of failing a playable URL.
      expiresAt: json['expires_at'] is String
          ? DateTime.tryParse(json['expires_at'] as String)
          : null,
      format: _optionalString(json['format'], 'format'),
      bitrateKbps: _optionalInt(json['bitrate_kbps'], 'bitrate_kbps'),
      fileSizeBytes: _optionalInt(
        json['file_size_bytes'],
        'file_size_bytes',
      ),
      headers: _headers(json['headers']),
    );
  }

  final String streamUrl;
  final DateTime? expiresAt;
  final String? format;
  final int? bitrateKbps;
  final int? fileSizeBytes;
  final Map<String, String>? headers;

  static String? _optionalString(Object? value, String key) {
    if (value == null) return null;
    if (value is String) return value;
    throw FormatException('Invalid resolved stream: $key');
  }

  static int? _optionalInt(Object? value, String key) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    throw FormatException('Invalid resolved stream: $key');
  }

  static Map<String, String>? _headers(Object? value) {
    if (value == null) return null;
    if (value is! Map) {
      throw const FormatException('Invalid resolved stream: headers');
    }
    // Callers coerced every key/value with toString(); keep that here.
    return value.map<String, String>(
      (key, entry) => MapEntry(key.toString(), entry.toString()),
    );
  }
}
