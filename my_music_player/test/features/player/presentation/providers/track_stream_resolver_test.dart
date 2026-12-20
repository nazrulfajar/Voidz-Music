import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show PlayerException;
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
import 'package:my_music_player/features/player/presentation/providers/track_stream_resolver.dart';
import 'package:logger/logger.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import 'fakes.dart';

class _TypedApiService extends FakeApiService {
  ResolvedStream result =
      const ResolvedStream(streamUrl: 'https://example.test/fresh');
  Object? error;
  int streamCalls = 0;

  @override
  Future<ResolvedStream> resolveStream(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    streamCalls++;
    if (error != null) throw error!;
    return result;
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

DioException _cancelled() => DioException(
      requestOptions: RequestOptions(path: '/stream'),
      type: DioExceptionType.cancel,
      message: 'cancelled',
    );

class _CaptureOutput extends LogOutput {
  final lines = <String>[];

  @override
  void output(OutputEvent event) => lines.addAll(event.lines);
}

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

  group('preRefresh', () {
    test('applies updated URL/expiry via callback, headers not stored',
        () async {
      api.result = ResolvedStream(
        streamUrl: 'https://example.test/refreshed',
        expiresAt: DateTime.utc(2031, 2, 3, 4, 5, 6),
        format: 'should-not-apply',
        bitrateKbps: 999,
        fileSizeBytes: 999,
        headers: const {'User-Agent': 'must-not-store'},
      );
      Track? applied;

      await resolver.preRefresh(
        _track(),
        quality: 'medium',
        isCurrent: () => true,
        onRefreshed: (refreshed) => applied = refreshed,
      );

      expect(api.streamCalls, 1);
      expect(applied?.sourceId, 'v1');
      expect(applied?.streamUrl, 'https://example.test/refreshed');
      expect(applied?.streamUrlExpiresAt, DateTime.utc(2031, 2, 3, 4, 5, 6));
      // Only URL/expiry are refreshed; the rest of the track is untouched.
      expect(applied?.audioFormat, 'opus');
      expect(applied?.bitrateKbps, 96);
      expect(applied?.fileSizeBytes, 111);
      // Quirk preserved: pre-refresh never stored the fresh headers.
      expect(resolver.headersFor('v1'), isNull);
    });

    test('stale session applies nothing', () async {
      var callbackCalls = 0;

      await resolver.preRefresh(
        _track(),
        quality: 'medium',
        isCurrent: () => false,
        onRefreshed: (_) => callbackCalls++,
      );

      expect(api.streamCalls, 1);
      expect(callbackCalls, 0);
    });

    test('error is swallowed and applies nothing', () async {
      api.error = Exception('resolve failed');
      var callbackCalls = 0;

      await resolver.preRefresh(
        _track(),
        quality: 'medium',
        isCurrent: () => true,
        onRefreshed: (_) => callbackCalls++,
      );

      expect(api.streamCalls, 1);
      expect(callbackCalls, 0);
    });

    test('non-cancellation failure is logged, never silent', () async {
      final output = _CaptureOutput();
      final logging = TrackStreamResolver(
        apiService: api,
        trackRepository: repo,
        logger: Logger(
          printer: SimplePrinter(printTime: false),
          output: output,
        ),
      );
      api.error = Exception('resolve failed');

      await logging.preRefresh(
        _track(),
        quality: 'medium',
        isCurrent: () => true,
        onRefreshed: (_) {},
      );

      expect(output.lines.join('\n'), contains('v1'));
      expect(output.lines.join('\n'), contains('resolve failed'));
    });

    test('cancellation is rethrown to the caller boundary', () async {
      final cancel = _cancelled();
      api.error = cancel;

      await expectLater(
        resolver.preRefresh(
          _track(),
          quality: 'medium',
          isCurrent: () => true,
          onRefreshed: (_) {},
        ),
        throwsA(same(cancel)),
      );
    });
  });

  group('resolve cancellation', () {
    test('Dio cancellation is rethrown unchanged, not turned into none',
        () async {
      final cancel = _cancelled();
      api.error = cancel;

      await expectLater(resolveTrack(), throwsA(same(cancel)));
    });

    test('non-cancellation failure still resolves to none', () async {
      api.error = Exception('boom');

      final resolution = await resolveTrack();

      expect(resolution.track, isNull);
      expect(resolution.needsPreRefresh, isFalse);
    });
  });

  group('expired stream classification', () {
    DioException dioError(int? statusCode, {String? message}) {
      final options = RequestOptions(path: '/stream');
      return DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        message: message,
        response: statusCode == null
            ? null
            : Response<dynamic>(
                requestOptions: options, statusCode: statusCode),
      );
    }

    test('typed PlayerException code wins over its message', () {
      expect(resolver.isExpiredStreamError(PlayerException(403, 'expired', 0)),
          isTrue);
      expect(
        resolver
            .isExpiredStreamError(PlayerException(500, '403 in message', 0)),
        isFalse,
        reason: 'a typed non-403 code must not fall back to the string match',
      );
    });

    test('player source errors use an explicit HTTP status when available', () {
      bool expired(int code, String message) =>
          resolver.isExpiredStreamError(PlayerException(code, message, 0));

      expect(expired(0, 'Response code: 403'), isTrue);
      expect(expired(1, 'HTTP/1.1 403 Forbidden'), isTrue);
      expect(expired(0, 'Source error'), isFalse);
      expect(expired(0, 'Response code: 1403'), isFalse);
      expect(expired(0, 'Track 403 failed'), isFalse);
      expect(expired(500, 'Response code: 403'), isFalse);
    });

    test('typed Dio status wins over its message', () {
      expect(resolver.isExpiredStreamError(dioError(403)), isTrue);
      expect(
        resolver.isExpiredStreamError(dioError(500, message: '403')),
        isFalse,
        reason: 'a typed non-403 status must not fall back to the string match',
      );
      expect(
        resolver.isExpiredStreamError(dioError(null, message: '403')),
        isFalse,
        reason: 'a typed Dio error without a response is not expired',
      );
    });

    test('wrapped errors fall back to a 403 string match', () {
      expect(
        resolver.isExpiredStreamError(Exception('403 response from stream')),
        isTrue,
      );
      expect(resolver.isExpiredStreamError(Exception('network gone')), isFalse);
    });
  });

  group('expired stream retry window', () {
    late DateTime now;

    TrackStreamResolver policyResolver() => TrackStreamResolver(
          apiService: api,
          trackRepository: repo,
          now: () => now,
        );

    setUp(() => now = DateTime.utc(2026, 1, 1, 12));

    test('one claim per track, restamped by the claim itself', () {
      final policy = policyResolver();
      expect(policy.claimExpiredStreamRetry('a'), isTrue);
      expect(policy.claimExpiredStreamRetry('a'), isFalse);
    });

    test('retry is allowed only strictly after two minutes', () {
      final policy = policyResolver();
      expect(policy.claimExpiredStreamRetry('a'), isTrue);

      now = now.add(const Duration(minutes: 2));
      expect(policy.claimExpiredStreamRetry('a'), isFalse,
          reason: 'exactly two minutes is not beyond the window');

      now = now.add(const Duration(milliseconds: 1));
      expect(policy.claimExpiredStreamRetry('a'), isTrue);
      expect(policy.claimExpiredStreamRetry('a'), isFalse,
          reason: 'the allowed retry restamps the window');
    });

    test('only the last track is remembered (A/B/A)', () {
      final policy = policyResolver();
      expect(policy.claimExpiredStreamRetry('a'), isTrue);
      expect(policy.claimExpiredStreamRetry('b'), isTrue);
      expect(policy.claimExpiredStreamRetry('a'), isTrue,
          reason: 'single-slot policy forgets a once B took the slot');
      expect(policy.claimExpiredStreamRetry('a'), isFalse);
    });
  });
}
