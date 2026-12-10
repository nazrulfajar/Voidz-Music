import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/resolved_stream.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/library/presentation/providers/downloaded_provider.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/providers/cache_revision_provider.dart';
import 'package:my_music_player/features/settings/data/models/app_settings_model.dart';
import 'package:my_music_player/features/settings/presentation/providers/settings_provider.dart';

import '../player/presentation/providers/fakes.dart';

class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _ResolvingApiService extends FakeApiService {
  _ResolvingApiService(this.responses);

  final List<Map<String, dynamic>> responses;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> resolve(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    if (responses.isEmpty) {
      throw StateError('no resolve responses in test');
    }
    calls++;
    return responses[(calls - 1).clamp(0, responses.length - 1)];
  }
}

/// Answers only the typed entry point; the legacy map entry fails loudly
/// so a caller still on `resolve()` cannot pass by accident.
class _TypedResolvingApiService extends FakeApiService {
  _TypedResolvingApiService(this.result);

  final ResolvedStream result;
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
    throw StateError('legacy resolve must not be used by CacheDownloadService');
  }
}

Track _track({String id = 'a', int? fileSizeBytes = 300000}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    durationMs: 1000,
    source: TrackSource.youtube,
    streamUrl: 'https://stream.example/$id',
    audioFormat: 'opus',
    cachedQuality: 'high',
    fileSizeBytes: fileSizeBytes,
  );
}

Uint8List _bytes(int length, int fill) {
  return Uint8List.fromList(List<int>.filled(length, fill));
}

Future<void> _waitFor(
  bool Function() condition, {
  required String description,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out after ${timeout.inSeconds}s waiting for: $description');
    }
    // A real delay, not Duration.zero: a loaded parallel run must still let
    // timers and the download's IO make progress.
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

final _downloadServiceProvider = Provider<CacheDownloadService>(
  (ref) => throw UnimplementedError('overridden in tests'),
);

void main() {
  late Directory tempDir;
  late FakeTrackRepository trackRepo;
  late Dio dio;
  late FakeHttpAdapter adapter;
  ProviderContainer? container;
  CacheDownloadService? service;
  int headersSeamCreated = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('voidz_cache_test');
    headersSeamCreated = 0;
    trackRepo = FakeTrackRepository();
    dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 400));
  });

  tearDown(() async {
    // Drain background downloads before the container goes away and before
    // the temp directory is deleted: an in-flight task would otherwise read a
    // disposed container or write into a deleted directory.
    await service?.dispose();
    service = null;
    container?.dispose();
    container = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  CacheDownloadService buildService({
    ApiService? api,
    SilentLyricsPrefetch? prefetchLyrics,
    bool usePlaybackHeadersSeam = false,
  }) {
    if (container != null) {
      throw StateError(
        'buildService is once per test; tearDown disposes the service and '
        'the container',
      );
    }
    dio.httpClientAdapter = adapter;
    container = ProviderContainer(
      overrides: [
        trackRepositoryProvider.overrideWithValue(trackRepo),
        apiServiceProvider
            .overrideWithValue(api ?? _ResolvingApiService(const [])),
        if (usePlaybackHeadersSeam)
          playbackHeadersProvider.overrideWith((ref) {
            headersSeamCreated++;
            return (_) => {'User-Agent': 'seam-agent'};
          }),
        appSettingsProvider.overrideWith(
          (ref) => const Stream<AppSettingsModel>.empty(),
        ),
        _downloadServiceProvider.overrideWith(
          (ref) => CacheDownloadService(
            ref,
            dio: dio,
            cacheDirectory: () async => tempDir,
            headersFor: usePlaybackHeadersSeam
                ? null
                : (_) => {'User-Agent': 'old-agent'},
            prefetchLyrics: prefetchLyrics,
            retryBackoff: (_) => Duration.zero,
          ),
        ),
      ],
    );
    service = container!.read(_downloadServiceProvider);
    return service!;
  }

  File cachedFile(String name) => File('${tempDir.path}/$name');

  test('a 200 response to a Range request restarts cleanly and is cached',
      () async {
    // A leftover partial from an earlier interrupted attempt.
    final partial = cachedFile('a_high_opus.opus.part');
    await partial.writeAsBytes(_bytes(150000, 0));

    adapter = FakeHttpAdapter((options) async {
      expect(options.headers['Range'], 'bytes=150000-');
      return ResponseBody(
        Stream.value(_bytes(300000, 7)),
        HttpStatus.ok,
      );
    });

    final service = buildService();
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => adapter.requests.isNotEmpty,
      description: 'the first HTTP request',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    final target = cachedFile('a_high_opus.opus');
    expect(await target.exists(), isTrue);
    final bytes = await target.readAsBytes();
    expect(bytes.length, 300000);
    expect(bytes.every((b) => b == 7), isTrue);
    expect(await partial.exists(), isFalse);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
    expect(trackRepo.tracks['a']?.localAudioPath, endsWith('a_high_opus.opus'));
  });

  test('a 206 resume appends only the remainder', () async {
    final partial = cachedFile('a_high_opus.opus.part');
    await partial.writeAsBytes(_bytes(150000, 0));

    adapter = FakeHttpAdapter((options) async {
      expect(options.headers['Range'], 'bytes=150000-');
      return ResponseBody(
        Stream.value(_bytes(150000, 9)),
        HttpStatus.partialContent,
        headers: {
          'content-range': ['bytes 150000-299999/300000'],
        },
      );
    });

    final service = buildService();
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => adapter.requests.isNotEmpty,
      description: 'the first HTTP request',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    final bytes = await cachedFile('a_high_opus.opus').readAsBytes();
    expect(bytes.length, 300000);
    expect(bytes.sublist(0, 150000).every((b) => b == 0), isTrue);
    expect(bytes.sublist(150000).every((b) => b == 9), isTrue);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
  });

  test('a cut body keeps the partial and resumes on the next attempt',
      () async {
    var calls = 0;
    adapter = FakeHttpAdapter((options) async {
      calls++;
      if (calls == 1) {
        return ResponseBody(
          Stream<Uint8List>.multi((controller) {
            controller.add(_bytes(120000, 3));
            controller.addError(Exception('connection closed'));
            controller.close();
          }),
          HttpStatus.ok,
        );
      }
      expect(options.headers['Range'], 'bytes=120000-');
      return ResponseBody(
        Stream.value(_bytes(180000, 4)),
        HttpStatus.partialContent,
        headers: {
          'content-range': ['bytes 120000-299999/300000'],
        },
      );
    });

    final service = buildService();
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => adapter.requests.length >= 2,
      description: 'the retried HTTP request',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    final bytes = await cachedFile('a_high_opus.opus').readAsBytes();
    expect(bytes.length, 300000);
    expect(bytes.sublist(0, 120000).every((b) => b == 3), isTrue);
    expect(bytes.sublist(120000).every((b) => b == 4), isTrue);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
  });

  test('retry re-resolves and uses the fresh headers', () async {
    var calls = 0;
    adapter = FakeHttpAdapter((options) async {
      calls++;
      if (calls == 1) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      expect(options.headers['User-Agent'], 'fresh-agent');
      return ResponseBody(Stream.value(_bytes(300000, 5)), HttpStatus.ok);
    });

    final api = _ResolvingApiService([
      {
        'stream_url': 'https://stream.example/a?fresh=1',
        'headers': {'User-Agent': 'fresh-agent'},
        'format': 'opus',
        'file_size_bytes': 300000,
      },
    ]);
    final service = buildService(api: api);
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => calls >= 2,
      description: 'the second HTTP attempt',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    expect(api.calls, 1);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
  });

  test('concurrent triggers never download the same track twice', () async {
    final bodies = <String, StreamController<Uint8List>>{};
    adapter = FakeHttpAdapter((options) async {
      final id = options.uri.pathSegments.last;
      final body = StreamController<Uint8List>();
      bodies[id] = body;
      body.add(_bytes(300000, 1));
      return ResponseBody(body.stream, HttpStatus.ok);
    });

    final service = buildService();
    trackRepo.tracks['a'] = _track(id: 'a');
    trackRepo.tracks['b'] = _track(id: 'b');
    service.setTargetTracks([_track(id: 'a'), _track(id: 'b')]);
    await _waitFor(
      () => adapter.requests.length == 2,
      description: 'two HTTP requests in flight',
    );

    // A second trigger while both downloads are in flight must not start
    // another transfer for the same tracks.
    service.setTargetTracks([_track(id: 'a'), _track(id: 'b')]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(adapter.requests.length, 2);
    expect(
      adapter.requests.map((request) => request.uri.pathSegments.last).toSet(),
      {'a', 'b'},
    );

    for (final body in bodies.values) {
      await body.close();
    }
    await _waitFor(
      () => !service.isDownloading('a') && !service.isDownloading('b'),
      description: 'tracks a and b to finish downloading',
    );
  });

  test('respects the concurrency limit across triggers', () async {
    final bodies = <String, StreamController<Uint8List>>{};
    adapter = FakeHttpAdapter((options) async {
      final id = options.uri.pathSegments.last;
      final body = StreamController<Uint8List>();
      bodies[id] = body;
      body.add(_bytes(300000, 1));
      return ResponseBody(body.stream, HttpStatus.ok);
    });

    final service = buildService();
    for (final id in ['a', 'b', 'c']) {
      trackRepo.tracks[id] = _track(id: id);
    }
    service
        .setTargetTracks([_track(id: 'a'), _track(id: 'b'), _track(id: 'c')]);
    await _waitFor(
      () => adapter.requests.length == 2,
      description: 'two HTTP requests in flight',
    );

    // Two downloads are active (the default limit off Wi-Fi); the third
    // waits for a free slot.
    await Future<void>.delayed(Duration.zero);
    expect(adapter.requests.length, 2);

    await bodies['a']?.close();
    await bodies['b']?.close();
    await _waitFor(
      () => adapter.requests.length == 3,
      description: 'the third HTTP request',
    );
    await bodies['c']?.close();
    await _waitFor(
      () => ['a', 'b', 'c'].every((id) => !service.isDownloading(id)),
      description: 'tracks a, b and c to finish downloading',
    );
  });

  test('dispose cancels running downloads and removes their partial file',
      () async {
    final body = StreamController<Uint8List>();
    adapter = FakeHttpAdapter((options) async {
      body.add(_bytes(120000, 1));
      return ResponseBody(body.stream, HttpStatus.ok);
    });

    var prefetchCalls = 0;
    final service = buildService(
      prefetchLyrics: (track) async {
        prefetchCalls++;
        return null;
      },
    );
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => adapter.requests.isNotEmpty,
      description: 'the first HTTP request',
    );
    await _waitFor(
      () => service.isDownloading('a'),
      description: 'track a to start downloading',
    );

    await service.dispose();
    await body.close();

    expect(await cachedFile('a_high_opus.opus.part').exists(), isFalse);
    expect(await cachedFile('a_high_opus.opus').exists(), isFalse);
    expect(trackRepo.tracks['a']?.isCached, isFalse);
    // A cancelled write never committed, so it must not signal consumers.
    expect(container!.read(cacheRevisionProvider), 0);
    expect(prefetchCalls, 0);
  });

  test(
      'retry re-resolve uses resolveStream and keeps track metadata when '
      'typed optionals are absent', () async {
    var calls = 0;
    adapter = FakeHttpAdapter((options) async {
      calls++;
      if (calls == 1) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      // Fresh typed URL, and no fresh headers: the download must fall back
      // to the stored headersFor entry ('old-agent'), not an empty map.
      expect(options.uri.toString(), contains('fresh=1'));
      expect(options.headers['User-Agent'], 'old-agent');
      return ResponseBody(Stream.value(_bytes(300000, 6)), HttpStatus.ok);
    });

    final api = _TypedResolvingApiService(
      const ResolvedStream(streamUrl: 'https://stream.example/a?fresh=1'),
    );
    final service = buildService(api: api);
    final track = _track().copyWith(bitrateKbps: 96);
    trackRepo.tracks['a'] = track;
    service.setTargetTracks([track]);
    await _waitFor(
      () => calls >= 2,
      description: 'the retried HTTP request',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    expect(api.streamCalls, 1);
    expect(api.legacyCalls, 0);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
    // This site fell back to the track's previous metadata when the
    // resolver omitted it.
    expect(trackRepo.tracks['a']?.audioFormat, 'opus');
    expect(trackRepo.tracks['a']?.bitrateKbps, 96);
  });

  test(
    'a successful cache write bumps the revision and refreshes '
    'downloaded tracks without a manual invalidate',
    () async {
      adapter = FakeHttpAdapter((options) async {
        return ResponseBody(Stream.value(_bytes(300000, 7)), HttpStatus.ok);
      });

      final service = buildService();
      trackRepo.tracks['a'] = _track();
      final subscription =
          container!.listen(downloadedTracksProvider, (_, __) {});
      expect(
        await container!.read(downloadedTracksProvider.future),
        isEmpty,
      );
      expect(container!.read(cacheRevisionProvider), 0);

      service.setTargetTracks([_track()]);
      await _waitFor(
        () => trackRepo.updateTrackCalls >= 1,
        description: 'the cache metadata write',
      );
      await _waitFor(
        () => !service.isDownloading('a'),
        description: 'track a to finish downloading',
      );
      await _waitFor(
        () =>
            container!
                .read(downloadedTracksProvider)
                .valueOrNull
                ?.any((t) => t.sourceId == 'a') ??
            false,
        description: 'downloaded tracks to refresh after the cache write',
      );

      expect(container!.read(cacheRevisionProvider), 1);
      expect(trackRepo.tracks['a']?.isCached, isTrue);

      // Manual invalidation (settings clear / library retry) still forces
      // a refresh independently of the revision signal.
      trackRepo.tracks['a'] = _track();
      container!.invalidate(downloadedTracksProvider);
      expect(
        await container!.read(downloadedTracksProvider.future),
        isEmpty,
      );
      subscription.close();
    },
  );

  test(
    'a failed cache metadata write does not bump the revision or '
    'refresh downloaded tracks',
    () async {
      adapter = FakeHttpAdapter((options) async {
        return ResponseBody(Stream.value(_bytes(300000, 7)), HttpStatus.ok);
      });

      final service = buildService();
      trackRepo.failUpdateTrack = true;
      trackRepo.tracks['a'] = _track();
      final subscription =
          container!.listen(downloadedTracksProvider, (_, __) {});
      expect(
        await container!.read(downloadedTracksProvider.future),
        isEmpty,
      );
      expect(container!.read(cacheRevisionProvider), 0);

      service.setTargetTracks([_track()]);
      await _waitFor(
        () => trackRepo.updateTrackCalls >= 1,
        description: 'the failed cache metadata write',
      );
      await _waitFor(
        () => !service.isDownloading('a'),
        description: 'track a to stop downloading after failed writes',
      );

      expect(trackRepo.tracks['a']?.isCached, isFalse);
      expect(container!.read(cacheRevisionProvider), 0);
      expect(
        await container!.read(downloadedTracksProvider.future),
        isEmpty,
      );
      subscription.close();
    },
  );

  test('production headers fallback uses the playback headers seam lazily',
      () async {
    adapter = FakeHttpAdapter((options) async {
      expect(options.headers['User-Agent'], 'seam-agent');
      return ResponseBody(Stream.value(_bytes(300000, 7)), HttpStatus.ok);
    });

    final service = buildService(usePlaybackHeadersSeam: true);
    // Not read while constructing the service (avoids a player cycle);
    // only the first download attempt may resolve the seam.
    expect(headersSeamCreated, 0);
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => adapter.requests.isNotEmpty,
      description: 'the first HTTP request',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    expect(headersSeamCreated, 1);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
  });

  test('silent lyrics prefetch runs after the cache commit on success',
      () async {
    adapter = FakeHttpAdapter((options) async {
      return ResponseBody(Stream.value(_bytes(300000, 7)), HttpStatus.ok);
    });

    Track? prefetched;
    int? revisionAtPrefetch;
    final service = buildService(
      prefetchLyrics: (track) async {
        prefetched = track;
        revisionAtPrefetch = container!.read(cacheRevisionProvider);
        return null;
      },
    );
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => prefetched != null,
      description: 'the silent lyrics prefetch',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    expect(prefetched?.sourceId, 'a');
    expect(revisionAtPrefetch, 1);
    expect(trackRepo.tracks['a']?.isCached, isTrue);
  });

  test('a silent lyrics Failure does not fail the download', () async {
    adapter = FakeHttpAdapter((options) async {
      return ResponseBody(Stream.value(_bytes(300000, 7)), HttpStatus.ok);
    });

    var calls = 0;
    final service = buildService(
      prefetchLyrics: (track) async {
        calls++;
        return const CacheFailure('no lyrics');
      },
    );
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => calls == 1,
      description: 'the silent lyrics prefetch',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    expect(trackRepo.tracks['a']?.isCached, isTrue);
    expect(container!.read(cacheRevisionProvider), 1);
  });

  test('a throwing silent lyrics prefetch does not fail the download',
      () async {
    adapter = FakeHttpAdapter((options) async {
      return ResponseBody(Stream.value(_bytes(300000, 7)), HttpStatus.ok);
    });

    var calls = 0;
    final service = buildService(
      prefetchLyrics: (track) async {
        calls++;
        throw StateError('lyrics boom');
      },
    );
    trackRepo.tracks['a'] = _track();
    service.setTargetTracks([_track()]);
    await _waitFor(
      () => calls == 1,
      description: 'the silent lyrics prefetch',
    );
    await _waitFor(
      () => !service.isDownloading('a'),
      description: 'track a to finish downloading',
    );

    expect(trackRepo.tracks['a']?.isCached, isTrue);
    expect(container!.read(cacheRevisionProvider), 1);
  });
}
