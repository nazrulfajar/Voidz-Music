import 'dart:io';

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
class TrackStreamResolver {
  TrackStreamResolver({
    required ApiService apiService,
    required TrackRepository trackRepository,
    Logger? logger,
  })  : _apiService = apiService,
        _trackRepository = trackRepository,
        _log = logger ?? Logger();

  final ApiService _apiService;
  final TrackRepository _trackRepository;
  final Logger _log;
  final Map<String, Map<String, String>> _headers = {};

  Map<String, String>? headersFor(String sourceId) => _headers[sourceId];

  void setHeaders(String sourceId, Map<String, String>? headers) {
    if (headers == null) {
      _headers.remove(sourceId);
    } else {
      _headers[sourceId] = headers;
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
      final resolveData = await _apiService.resolve(
        track.sourceId,
        source: track.source.name,
        quality: preferredQuality,
      );
      final rawHeaders = resolveData['headers'];
      Map<String, String>? headers;
      if (rawHeaders != null) {
        headers = rawHeaders.map<String, String>(
            (key, value) => MapEntry(key.toString(), value.toString()));
        _headers[track.sourceId] = headers!;
      }

      final updatedTrack = track.copyWith(
        streamUrl: resolveData['stream_url'],
        streamUrlExpiresAt: DateTime.tryParse(resolveData['expires_at'] ?? ''),
        audioFormat: resolveData['format'],
        bitrateKbps: resolveData['bitrate_kbps'],
        fileSizeBytes: resolveData['file_size_bytes'],
        cachedQuality: preferredQuality,
        isCached: false, // Reset cache flags in case the file was missing
        localAudioPath: null,
      );

      if (!shouldStreamOnly) {
        await _trackRepository.saveTrack(updatedTrack);
      }
      return StreamResolution.resolved(updatedTrack, headers: headers);
    } catch (e) {
      _log.d('Resolve error: $e');
      return const StreamResolution.none();
    }
  }
}
