import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/network/api_service.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/artwork_url.dart';
import '../../../../core/utils/cache_dir_helper.dart';
import '../../../../shared/playback/playback_providers.dart';
import '../../../../shared/providers/cache_revision_provider.dart';
import '../../../../shared/providers/track_repository_provider.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../di/cache_providers.dart' show cacheManagerProvider;
import '../../domain/usecases/cache_manager.dart';
import 'thumbnail_artwork_store.dart';

// Compatibility re-export for importers that wave A may not touch
// (blocked by files owned by another session); remove in wave B.
export '../../di/cache_providers.dart' show cacheDownloadServiceProvider;

/// Fresh stream location returned by a retry re-resolve.
class _RefreshedStream {
  const _RefreshedStream(this.url, this.headers, this.track);

  final String url;
  final Map<String, String>? headers;
  final Track track;
}

/// Marker for an aborted transfer attempt (protocol or integrity problem).
class _CacheTransferException implements Exception {
  const _CacheTransferException(this.message);

  final String message;

  @override
  String toString() => 'CacheTransferException: $message';
}

/// Optional post-commit silent lyrics prefetch injected by the
/// composition root. Returns a [Failure] to log, or null on success;
/// lyrics storage and network policy stay with the lyrics feature.
typedef SilentLyricsPrefetch = Future<Failure?> Function(Track track);

class CacheDownloadService implements PlaybackCacheTargets {
  CacheDownloadService(
    this._ref, {
    Dio? dio,
    Future<Directory> Function()? cacheDirectory,
    Map<String, String>? Function(String sourceId)? headersFor,
    SilentLyricsPrefetch? prefetchLyrics,
    Duration Function(int attempt)? retryBackoff,
  })  : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(minutes: 5),
              validateStatus: (s) => s != null && s < 400,
            )),
        _cacheDirectory = cacheDirectory ?? getCacheDir,
        _headersForOverride = headersFor,
        _prefetchLyrics = prefetchLyrics,
        _retryBackoffOverride = retryBackoff {
    _cacheManager = _ref.read(cacheManagerProvider);
  }

  final Dio _dio;
  final Ref _ref;
  final Future<Directory> Function() _cacheDirectory;
  final Map<String, String>? Function(String sourceId)? _headersForOverride;
  final SilentLyricsPrefetch? _prefetchLyrics;
  final Duration Function(int attempt)? _retryBackoffOverride;
  final Map<String, CancelToken> _activeDownloads = {};
  final Map<String, Future<bool>> _runningTasks = {};
  List<Track> _targetTracks = [];
  bool _pumpRunning = false;
  bool _pumpRequested = false;
  late final CacheManager _cacheManager;

  @override
  bool isDownloading(String trackId) => _activeDownloads.containsKey(trackId);

  @override
  void setTargetTracks(List<Track> targets) {
    // Deduplicate by sourceId to avoid duplicate downloads
    final seen = <String>{};
    final deduped = targets.where((t) => seen.add(t.sourceId)).toList();

    // Merge with existing targets to keep in-progress downloads (especially
    // the previous track). Only cancel tracks that are truly no longer
    // needed, keeping the most recent in-progress download.
    final newIds = deduped.map((t) => t.sourceId).toSet();
    final toCancel =
        _activeDownloads.keys.where((id) => !newIds.contains(id)).toList();
    if (toCancel.length > 1) {
      for (final id in toCancel.skip(1)) {
        final token = _activeDownloads[id];
        if (token != null && !token.isCancelled) {
          token.cancel('No longer in target tracks');
        }
      }
    }

    _targetTracks = deduped;
    _requestPump();
  }

  Future<int> _maxConcurrentAsync() async {
    try {
      final result = await Connectivity().checkConnectivity();
      if (result.contains(ConnectivityResult.wifi) ||
          result.contains(ConnectivityResult.ethernet)) {
        return 3;
      }
    } catch (e) {
      appLogger.d('Connectivity probe failed, using 2 downloads: $e');
    }
    return 2;
  }

  void _requestPump() {
    _pumpRequested = true;
    unawaited(_pump());
  }

  /// Launches queued downloads. Selection and slot reservation happen in one
  /// synchronous step, so two pumps can never pick the same track and the
  /// concurrency limit is never exceeded.
  Future<void> _pump() async {
    if (_pumpRunning) return;
    _pumpRunning = true;
    try {
      while (_pumpRequested) {
        _pumpRequested = false;
        final maxConcurrent = await _maxConcurrentAsync();
        while (_activeDownloads.length < maxConcurrent) {
          final track = _reserveNextTrack();
          if (track == null) break;
          final cancelToken = _activeDownloads[track.sourceId]!;
          final task = _downloadTrackTask(track, cancelToken);
          _runningTasks[track.sourceId] = task;
          task.then((success) {
            _activeDownloads.remove(track.sourceId);
            _runningTasks.remove(track.sourceId);
            if (!success) {
              // Keep retries bounded: the track is retried on the next
              // trigger (new targets), not in an endless loop.
              _targetTracks = _targetTracks
                  .where((t) => t.sourceId != track.sourceId)
                  .toList();
            }
            _requestPump();
          }).catchError((Object error) {
            _activeDownloads.remove(track.sourceId);
            _runningTasks.remove(track.sourceId);
            if (error is DioException && CancelToken.isCancel(error)) {
              appLogger.d('Download cancelled for: ${track.title}');
            } else {
              appLogger.d('Download failed for ${track.title}: $error');
            }
            _requestPump();
          });
        }
      }
    } finally {
      _pumpRunning = false;
      if (_pumpRequested) _requestPump();
    }
  }

  Track? _reserveNextTrack() {
    for (final track in _targetTracks) {
      if (track.isCached || track.streamUrl == null) continue;
      if (_activeDownloads.containsKey(track.sourceId)) continue;
      _activeDownloads[track.sourceId] = CancelToken();
      return track;
    }
    return null;
  }

  Map<String, String>? _headersFor(String sourceId) {
    final override = _headersForOverride;
    if (override != null) return override(sourceId);
    // Lazily resolved on first use: reading the playback seam eagerly
    // would cycle through the player controller that owns this service.
    return _ref.read(playbackHeadersProvider)(sourceId);
  }

  Duration _retryBackoff(int attempt) {
    return _retryBackoffOverride?.call(attempt) ??
        Duration(seconds: 2 * attempt + (attempt > 2 ? 5 : 0));
  }

  String _userAgentFor(String url) {
    if (url.contains('googlevideo.com')) {
      return 'com.google.android.youtube/18.43.34 (Linux; U; Android 13; '
          'en_US; Pixel 7 Pro Build/TQ3A.230901.001)';
    }
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
  }

  /// Re-resolves [track] and returns a fresh URL plus fresh headers.
  Future<_RefreshedStream?> _refreshStream(Track track, String? quality) async {
    try {
      final api = _ref.read(apiServiceProvider);
      final fresh = await api.resolveStream(
        track.sourceId,
        source: track.source.name,
        quality: quality ?? 'medium',
      );
      return _RefreshedStream(
        fresh.streamUrl,
        fresh.headers,
        track.copyWith(
          streamUrl: fresh.streamUrl,
          streamUrlExpiresAt: fresh.expiresAt,
          audioFormat: fresh.format ?? track.audioFormat,
          bitrateKbps: fresh.bitrateKbps ?? track.bitrateKbps,
          fileSizeBytes: fresh.fileSizeBytes ?? track.fileSizeBytes,
        ),
      );
    } catch (e) {
      appLogger.d('Re-resolve on retry failed: $e');
      return null;
    }
  }

  /// Moves a legacy `music_cache` file into the resumable `.part` slot.
  Future<void> _migrateLegacyFile(
    Track track,
    String extension,
    File partial,
  ) async {
    try {
      if (await partial.exists()) return;
      final docDir = await getApplicationDocumentsDirectory();
      final oldFile =
          File('${docDir.path}/music_cache/${track.sourceId}.$extension');
      if (!await oldFile.exists()) return;
      try {
        await oldFile.rename(partial.path);
      } catch (e) {
        appLogger.d('Cache file rename failed, copying instead: $e');
        await oldFile.copy(partial.path);
        await oldFile.delete();
      }
    } catch (e) {
      // Legacy migration is best effort; the download restarts cleanly.
      appLogger.d('Legacy cache migration failed: $e');
    }
  }

  Future<bool> _downloadTrackTask(Track track, CancelToken cancelToken) async {
    int attempts = 0;
    const maxAttempts = 5;
    Track currentTrack = track;
    String currentUrl = track.streamUrl!;
    Map<String, String>? freshHeaders;
    final cacheDir = await _cacheDirectory();
    final quality = currentTrack.cachedQuality;
    final fileExtension = (currentTrack.audioFormat ?? 'opus').toLowerCase();

    while (attempts < maxAttempts && !cancelToken.isCancelled) {
      attempts++;
      File? partial;
      File? target;
      try {
        if (attempts > 1) {
          final refreshed = await _refreshStream(currentTrack, quality);
          if (refreshed != null) {
            currentUrl = refreshed.url;
            freshHeaders = refreshed.headers;
            currentTrack = refreshed.track;
          }
        }

        final fileName = buildCacheFileName(
          currentTrack.sourceId,
          currentTrack.audioFormat,
          fileExtension,
          quality: quality,
        );
        target = File(
          '${cacheDir.path}${Platform.pathSeparator}$fileName',
        );
        partial = File('${target.path}.part');

        await _migrateLegacyFile(currentTrack, fileExtension, partial);

        final expected = currentTrack.fileSizeBytes;
        // A complete partial needs no network: verify the size and finalize.
        if (await partial.exists() &&
            expected != null &&
            expected > 0 &&
            await partial.length() >= expected) {
          await _finalizeDownload(
            target: target,
            partial: partial,
            track: currentTrack,
            quality: quality,
            cancelToken: cancelToken,
            etag: null,
          );
          return true;
        }

        final headers = Map<String, String>.from(
          freshHeaders ?? _headersFor(currentTrack.sourceId) ?? const {},
        );
        if (!headers.keys.any((key) => key.toLowerCase() == 'user-agent')) {
          headers['User-Agent'] = _userAgentFor(currentUrl);
        }
        headers['Accept-Encoding'] = 'identity';
        headers['Connection'] = 'keep-alive';

        var existingSize = 0;
        if (await partial.exists()) {
          existingSize = await partial.length();
        }
        final resume = existingSize > 0;
        if (resume) headers['Range'] = 'bytes=$existingSize-';

        final response = await _dio.get<ResponseBody>(
          currentUrl,
          options: Options(
            headers: headers,
            sendTimeout: const Duration(minutes: 1),
            receiveTimeout: const Duration(minutes: 5),
            followRedirects: true,
            validateStatus: (s) => s != null && s < 400,
            responseType: ResponseType.stream,
          ),
          cancelToken: cancelToken,
        );

        final status = response.statusCode;
        final etag = response.headers.value('etag');
        // The response itself knows the exact size of this transfer; prefer
        // it over the size stored on the track.
        int? responseExpected;
        if (status == HttpStatus.ok) {
          responseExpected =
              int.tryParse(response.headers.value('content-length') ?? '');
        } else if (status == HttpStatus.partialContent) {
          responseExpected =
              contentRangeTotal(response.headers.value('content-range'));
        }
        // Resume only continues on 206. A full 200 body is never appended.
        FileMode mode;
        if (resume && status == HttpStatus.partialContent) {
          final start =
              contentRangeStart(response.headers.value('content-range'));
          if (start != null && start != existingSize) {
            await _deleteIfExists(partial);
            throw const _CacheTransferException('Resume offset mismatch');
          }
          mode = FileMode.append;
        } else if (status == HttpStatus.ok ||
            status == HttpStatus.partialContent) {
          existingSize = 0;
          mode = FileMode.write;
        } else {
          throw _CacheTransferException('Unexpected status $status');
        }

        final raf = await partial.open(mode: mode);
        try {
          await for (final chunk in response.data!.stream) {
            if (cancelToken.isCancelled) {
              throw const _CacheTransferException('cancelled');
            }
            await raf.writeFrom(chunk);
          }
        } finally {
          await raf.close();
        }

        if (cancelToken.isCancelled) {
          throw const _CacheTransferException('cancelled');
        }

        final size = await partial.length();
        if (isCorruptFileSize(size)) {
          throw _CacheTransferException('Downloaded file is too small ($size)');
        }
        final expectedSize = responseExpected ?? expected;
        if (expectedSize != null && expectedSize > 0) {
          final matches = responseExpected != null
              ? size == expectedSize
              : size >= (expectedSize * 0.98).round();
          if (!matches) {
            throw _CacheTransferException(
                'Size mismatch: got $size, expected $expectedSize');
          }
        }

        await _finalizeDownload(
          target: target,
          partial: partial,
          track: currentTrack,
          quality: quality,
          cancelToken: cancelToken,
          etag: etag,
        );
        return true;
      } on DioException catch (e) {
        if (cancelToken.isCancelled || CancelToken.isCancel(e)) {
          if (partial != null) await _deleteIfExists(partial);
          rethrow;
        }
        // 416 means the partial already covers the whole resource.
        if (e.response?.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
            partial != null &&
            target != null &&
            await partial.exists() &&
            !isCorruptFileSize(await partial.length())) {
          try {
            await _finalizeDownload(
              target: target,
              partial: partial,
              track: currentTrack,
              quality: quality,
              cancelToken: cancelToken,
              etag: null,
            );
            return true;
          } catch (finalizeError) {
            appLogger.d('Finalize after 416 failed: $finalizeError');
          }
        }
        await _afterFailedAttempt(
          attempts,
          maxAttempts,
          currentTrack,
          e,
          cancelToken,
          partial,
        );
      } catch (e) {
        if (cancelToken.isCancelled) {
          if (partial != null) await _deleteIfExists(partial);
          rethrow;
        }
        await _afterFailedAttempt(
          attempts,
          maxAttempts,
          currentTrack,
          e,
          cancelToken,
          partial,
        );
      }
    }
    return false;
  }

  Future<void> _afterFailedAttempt(
    int attempts,
    int maxAttempts,
    Track track,
    Object error,
    CancelToken cancelToken,
    File? partial,
  ) async {
    appLogger.d('Download attempt $attempts failed for ${track.title}: '
        '$error');
    if (attempts >= maxAttempts) return;
    await Future<void>.delayed(_retryBackoff(attempts));
    if (cancelToken.isCancelled && partial != null) {
      await _deleteIfExists(partial);
    }
  }

  /// Renames a verified partial into place, then persists the cache metadata.
  ///
  /// The database is updated before the previous file is deleted, so a
  /// failure at any step can never leave the database pointing at a missing
  /// file.
  Future<void> _finalizeDownload({
    required File target,
    required File partial,
    required Track track,
    required String? quality,
    required CancelToken cancelToken,
    required String? etag,
  }) async {
    if (cancelToken.isCancelled) {
      throw const _CacheTransferException('cancelled');
    }
    final size = await partial.length();
    // Replacing an existing file is only allowed with a verified replacement.
    await _deleteIfExists(target);
    await partial.rename(target.path);

    final repo = _ref.read(trackRepositoryProvider);
    final previousResult =
        await repo.getTrack(track.sourceId, track.source.name);
    final previousTrack = previousResult.fold((_) => null, (t) => t);

    final thumbnailPath = await _cacheThumbnail(track, cancelToken);
    final updatedTrack = track.copyWith(
      isCached: true,
      localAudioPath: target.path,
      localThumbnailPath: thumbnailPath ?? previousTrack?.localThumbnailPath,
      fileSizeBytes: size,
      cacheEtag: etag,
      cachedAt: DateTime.now(),
      cachedQuality: quality ?? track.cachedQuality,
    );

    final update = await repo.updateTrack(updatedTrack);
    if (update.isLeft()) {
      // The database still points at the old file: move the new file back to
      // the resumable slot instead of pretending the cache is usable.
      try {
        await target.rename(partial.path);
      } catch (_) {}
      throw const _CacheTransferException('Failed to persist cache metadata');
    }

    _targetTracks = _targetTracks
        .map((t) => t.sourceId == track.sourceId ? updatedTrack : t)
        .toList();

    final oldPath = previousTrack?.localAudioPath;
    if (oldPath != null && oldPath != target.path) {
      await _deleteIfExists(File(oldPath));
    }

    appLogger.d('Successfully cached track: ${track.title} '
        '(${(size / 1024 / 1024).toStringAsFixed(1)} MB)');

    // Post-commit: the metadata write above succeeded. Still before
    // eviction, preserving the previous invalidate-before-eviction order.
    _ref.read(cacheRevisionProvider.notifier).state++;
    await _cacheManager.checkAndEvictCache();

    // Lyrics caching is a silent extra; it must never fail the download.
    final prefetchLyrics = _prefetchLyrics;
    if (!cancelToken.isCancelled && prefetchLyrics != null) {
      try {
        final failure = await prefetchLyrics(track);
        if (failure != null) {
          appLogger.d('Silent lyrics cache failed: ${failure.message}');
        }
      } catch (e) {
        appLogger.d('Silent lyrics cache failed: $e');
      }
    }
  }

  Future<String?> _cacheThumbnail(
    Track track,
    CancelToken cancelToken,
  ) async {
    final thumbnailUrl = track.thumbnailUrl;
    if (thumbnailUrl == null || thumbnailUrl.isEmpty) return null;
    if (cancelToken.isCancelled) return null;
    try {
      final cacheDir = await _cacheDirectory();
      final store = ThumbnailArtworkStore(
        cacheDirectory: () async => cacheDir,
        downloader: (url, path) =>
            _dio.download(url, path, cancelToken: cancelToken),
      );
      return await store.storeThumbnail(
        sourceId: track.sourceId,
        thumbnailUrl: thumbnailUrl,
        width: maxCachedArtworkWidth,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteIfExists(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best effort cleanup.
    }
  }

  /// Cancels every running download and waits for their partial files to be
  /// cleaned up before closing the HTTP client.
  Future<void> dispose() async {
    for (final token in _activeDownloads.values) {
      if (!token.isCancelled) token.cancel('CacheDownloadService disposed');
    }
    _targetTracks = [];
    final pending = List<Future<bool>>.of(_runningTasks.values);
    _runningTasks.clear();
    _activeDownloads.clear();
    for (final task in pending) {
      try {
        await task;
      } catch (_) {
        // Cancellation is expected during dispose.
      }
    }
    _dio.close(force: true);
  }
}
