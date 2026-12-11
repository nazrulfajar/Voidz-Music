/// Typed resolved stream produced by the on-device resolver.
///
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

  final String streamUrl;
  final DateTime? expiresAt;
  final String? format;
  final int? bitrateKbps;
  final int? fileSizeBytes;
  final Map<String, String>? headers;
}
