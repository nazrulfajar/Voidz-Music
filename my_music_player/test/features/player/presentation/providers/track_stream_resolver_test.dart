import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
import 'package:my_music_player/features/player/presentation/providers/track_stream_resolver.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import 'fakes.dart';

/// Answers only the typed entry point; the legacy map entry fails loudly
/// so a caller still on `resolve()` cannot pass by accident.
class _TypedApiService extends FakeApiService {
  ResolvedStream result =
      const ResolvedStream(streamUrl: 'https://example.test/fresh');
  int streamCalls = 0;
  int legacyCalls = 0;

  @override
  Future<ResolvedStream> resolveStream(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    streamCalls++;
    return result;
  }

  @override
  Future<Map<String, dynamic>> resolve(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    legacyCalls++;
    throw StateError('legacy resolve must not be used by TrackStreamResolver');
  }
}

Track _track() => const Track(
      sourceId: 'v1',
      title: 'Track v1',
      durationMs: 1000,
      source: TrackSource.youtube,
      streamUrl: 'https://old.example/v1',
      audioFormat: 'opus',
      bitrateKbps: 96,
      fileSizeBytes: 111,
    );

void main() {
  late _TypedApiService api;
  late FakeTrackRepository repo;
  late TrackStreamResolver resolver;

  setUp(() {
    api = _TypedApiService();
    repo = FakeTrackRepository();
    resolver = TrackStreamResolver(apiService: api, trackRepository: repo);
  });

  Future<StreamResolution> resolveTrack() => resolver.resolve(
        _track(),
        preferredQuality: 'medium',
        isOnline: () => true,
        isStale: () => false,
      );

  test('uses resolveStream typed fields and stores its headers', () async {
    api.result = ResolvedStream(
      streamUrl: 'https://example.test/fresh',
      expiresAt: DateTime.utc(2030, 1, 2, 3, 4, 5),
      format: 'AAC',
      bitrateKbps: 128,
      fileSizeBytes: 222,
      headers: const {'User-Agent': 'typed-agent'},
    );

    final resolution = await resolveTrack();

    expect(api.streamCalls, 1);
    expect(api.legacyCalls, 0);
    expect(resolution.track?.streamUrl, 'https://example.test/fresh');
    expect(resolution.track?.streamUrlExpiresAt,
        DateTime.utc(2030, 1, 2, 3, 4, 5));
    expect(resolution.track?.audioFormat, 'AAC');
    expect(resolution.track?.bitrateKbps, 128);
    expect(resolution.track?.fileSizeBytes, 222);
    expect(resolution.headers, {'User-Agent': 'typed-agent'});
    expect(resolver.headersFor('v1'), {'User-Agent': 'typed-agent'});
    expect(repo.tracks['v1']?.streamUrl, 'https://example.test/fresh');
  });

  test(
      'absent headers keep the stored entry and absent optionals clear '
      'metadata (no fallback at this site)', () async {
    api.result = const ResolvedStream(
      streamUrl: 'https://example.test/first',
      headers: {'User-Agent': 'typed-agent'},
    );
    await resolveTrack();

    api.result = const ResolvedStream(streamUrl: 'https://example.test/second');
    final resolution = await resolveTrack();

    expect(api.streamCalls, 2);
    expect(api.legacyCalls, 0);
    expect(resolution.headers, isNull);
    // Previously known headers survive a header-less re-resolve.
    expect(resolver.headersFor('v1'), {'User-Agent': 'typed-agent'});
    // Unlike the cache re-resolve, this site never fell back to the
    // track's previous format/bitrate/size: absent stays null.
    expect(resolution.track?.streamUrl, 'https://example.test/second');
    expect(resolution.track?.audioFormat, isNull);
    expect(resolution.track?.bitrateKbps, isNull);
    expect(resolution.track?.fileSizeBytes, isNull);
    expect(resolution.track?.streamUrlExpiresAt, isNull);
  });
}
