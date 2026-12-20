import 'dart:io';

import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart' show PlayerException;
import 'package:logger/logger.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/network/api_service.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/domain/repositories/track_repository.dart';

/// Outcome of one stream resolution attempt.
class StreamResolution {
  const StreamResolution._({
    this.track,
    this.headers,
    this.needsPreRefresh = false,
  });

  const StreamResolution.none() : this._();

  const StreamResolution.resolved(
    Track track, {
    Map<String, String>? headers,
  }) : this._(track: track, headers: headers);

  /// The current URL is still usable, but a background refresh should run.
  const StreamResolution.preRefresh(Track track)
      : this._(track: track, needsPreRefresh: true);

  final Track? track;
  final Map<String, String>? headers;
  final bool needsPreRefresh;
}

/// Resolves a playable stream URL for a track and remembers its request
/// headers.
///
/// It holds no Ref and no session: the controller passes the preferred
/// quality, the online check, and its own staleness guard. [isStale] is
/// checked exactly where the controller used to check its disposed flag.
///
/// It also owns expired-stream recovery policy: which errors mean the
/// stream URL expired, and how often a recovery may be claimed. The
/// controller still owns applying a recovered stream to queue and audio
/// and fencing every await with its session.
class TrackStreamResolver {
  TrackStreamResolver({
    required ApiService apiService,
    required TrackRepository trackRepository,
    Logger? logger,
    DateTime Function()? now,
  })  : _apiService = apiService,
        _trackRepository = trackRepository,
        _log = logger ?? Logger(),
        _now = now ?? DateTime.now;

  final ApiService _apiService;
  final TrackRepository _trackRepository;
  final Logger _log;
  final DateTime Function() _now;
  final Map<String, Map<String, String>> _headers = {};
  String? _last403TrackId;
  DateTime? _last403RestartAt;

  Map<String, String>? headersFor(String sourceId) => _headers[sourceId];

  void setHeaders(String sourceId, Map<String, String>? headers) {
    if (headers == null) {
      _headers.remove(sourceId);
    } else {
      _headers[sourceId] = headers;
    }
  }

  /// Whether [error] means the stream URL expired (HTTP 403).
  ///
  /// Android reports a player error category, not an HTTP status. Only
  /// consult the message for an explicit status if no HTTP code is present.
  bool isExpiredStreamError(Object error) {
    if (error is PlayerException) {
      if (error.code >= 100 && error.code <= 599) return error.code == 403;
      final status = RegExp(
        r'\b(?:HTTP(?:/\d+(?:\.\d+)?)?|response code|status code)(?:\s+|:\s*)(\d{3})\b',
        caseSensitive: false,
      ).firstMatch(error.message ?? '');
      return status?.group(1) == '403';
    }
    if (error is DioException) return error.response?.statusCode == 403;
    return error.toString().contains('403');
  }

  /// Claims the one expired-stream recovery allowed for [sourceId].
  ///
  /// Only the last claimed track is remembered, so A/B/A may claim again
  /// immediately. For the same track a new claim needs a restart stamp
  /// strictly more than two minutes old. A successful claim restamps
  /// before the caller resolves anything, exactly as the controller did.
  bool claimExpiredStreamRetry(String sourceId) {
    final canRetry = _last403TrackId != sourceId ||
        _last403RestartAt == null ||
        _now().difference(_last403RestartAt!) > const Duration(minutes: 2);
    if (!canRetry) return false;
    _last403TrackId = sourceId;
    _last403RestartAt = _now();
    return true;
  }

  static bool _isCancellation(Object error) =>
      error is DioException && CancelToken.isCancel(error);

  /// Fire-and-forget refresh of an about-to-expire URL.
  ///
  /// Resolves a fresh stream, drops the result when [isCurrent] is false
  /// (the session that launched it ended or the controller disposed), and
  /// otherwise hands [onRefreshed] a copy of [track] carrying only the new
  /// URL and expiry. Fresh headers are deliberately not stored.
  /// Non-cancellation errors are logged and swallowed: the still-usable
  /// current URL remains the fallback. Cancellation is rethrown unchanged
  /// so the caller's fire-and-forget boundary can log it explicitly.
  Future<void> preRefresh(
    Track track, {
    required String quality,
    required bool Function() isCurrent,
    required void Function(Track refreshed) onRefreshed,
  }) async {
    try {
      final fresh = await _apiService.resolveStream(
        track.sourceId,
        source: track.source.name,
        quality: quality,
      );
      if (!isCurrent()) return;
      onRefreshed(track.copyWith(
        streamUrl: fresh.streamUrl,
        streamUrlExpiresAt: fresh.expiresAt,
      ));
    } catch (e) {
      if (_isCancellation(e)) rethrow;
      _log.d('preRefresh failed for ${track.sourceId}: $e');
    }
  }

  Future<StreamResolution> resolve(
    Track track, {
    required String preferredQuality,
    required bool Function() isOnline,
    required bool Function() isStale,
  }) async {
    if (isStale()) return const StreamResolution.none();
    // Local device songs: ponytail - don't block with File.exists per track.
    if (track.source == TrackSource.local) {
      if (track.localAudioPath != null && track.localAudioPath!.isNotEmpty) {
        return StreamResolution.resolved(track);
      }
      return const StreamResolution.none();
    }

    int qualityIndex(String? q) {
      if (q == 'high') return 2;
      if (q == 'medium') return 1;
      return 0; // low or null
    }

    bool shouldStreamOnly = false;
    bool upgradePending = false;

    // If the track is marked as cached, verify the file actually exists.
    if (track.isCached && track.localAudioPath != null) {
      final fileExists = await File(track.localAudioPath!).exists();
      if (fileExists) {
        final prefIdx = qualityIndex(preferredQuality);
        final cacheIdx = qualityIndex(track.cachedQuality);
        if (prefIdx > cacheIdx) {
          // Keep the old file and its database metadata until a verified
          // replacement exists: the cached copy must stay playable offline.
          upgradePending = true;
        } else if (prefIdx < cacheIdx) {
          shouldStreamOnly = true;
          // Don't overwrite the high-quality DB entry: just clear memory so
          // it streams at the lower quality.
          track = track.copyWith(isCached: false, localAudioPath: null);
        } else {
          return StreamResolution.resolved(track); // matches or is better
        }
      } else {
        // File is missing: strip cache flags so we don't try to play it.
        track = track.copyWith(isCached: false, localAudioPath: null);
        await _trackRepository.updateTrack(track);
      }
    }

    if (isStale()) return const StreamResolution.none();
    if (!isOnline()) {
      if (upgradePending) {
        // Offline: the existing download is still the best copy available.
        return StreamResolution.resolved(track);
      }
      _log.d('Offline and track not cached');
      return const StreamResolution.none();
    }

    // URLs from the old androidSdkless/ios clients only serve ~1 MiB on
    // music content. Refresh them once so playback starts with VISIONOS.
    final isLegacyClientUrl =
        track.streamUrl != null && !track.streamUrl!.contains('c=VISIONOS');

    // Premium: pre-refresh if expires within 15m (YT Music behavior).
    if (!isLegacyClientUrl &&
        track.streamUrl != null &&
        track.streamUrlExpiresAt != null &&
        track.streamUrlExpiresAt!
            .isAfter(DateTime.now().add(const Duration(minutes: 15)))) {
      return StreamResolution.resolved(track);
    }
    // Expiring soon: keep the current URL but refresh it in the background.
    final isExpiringSoon = !isLegacyClientUrl &&
        track.streamUrl != null &&
        track.streamUrlExpiresAt != null &&
        track.streamUrlExpiresAt!.isAfter(DateTime.now()) &&
        track.streamUrlExpiresAt!
            .isBefore(DateTime.now().add(const Duration(minutes: 15)));
    if (isExpiringSoon) {
      return StreamResolution.preRefresh(track);
    }

    try {
      final stream = await _apiService.resolveStream(
        track.sourceId,
        source: track.source.name,
        quality: preferredQuality,
      );
      final headers = stream.headers;
      if (headers != null) {
        _headers[track.sourceId] = headers;
      }

      final updatedTrack = track.copyWith(
        streamUrl: stream.streamUrl,
        streamUrlExpiresAt: stream.expiresAt,
        audioFormat: stream.format,
        bitrateKbps: stream.bitrateKbps,
        fileSizeBytes: stream.fileSizeBytes,
        cachedQuality: preferredQuality,
        isCached: false, // Reset cache flags in case the file was missing
        localAudioPath: null,
      );

      if (!shouldStreamOnly) {
        await _trackRepository.saveTrack(updatedTrack);
      }
      return StreamResolution.resolved(updatedTrack, headers: headers);
    } catch (e) {
      if (_isCancellation(e)) rethrow;
      _log.d('Resolve error: $e');
      return const StreamResolution.none();
    }
  }
}
