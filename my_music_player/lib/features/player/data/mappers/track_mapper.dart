import 'package:my_music_player/features/player/data/models/track_model.dart';
import 'package:my_music_player/features/player/domain/entities/track.dart';

/// Isar model <-> domain entity mapping for [Track].
///
/// Lives in the data layer so the domain entity stays free of database types.
extension TrackModelMapper on TrackModel {
  /// Maps this Isar row to the domain entity.
  Track toTrack() {
    return Track(
      sourceId: sourceId,
      title: title,
      artist: artist,
      album: album,
      durationMs: durationMs,
      thumbnailUrl: thumbnailUrl,
      localThumbnailPath: localThumbnailPath,
      source: source,
      streamUrl: streamUrl,
      streamUrlExpiresAt: streamUrlExpiresAt,
      localAudioPath: localAudioPath,
      isCached: isCached,
      isLiked: isLiked,
      isPinned: isPinned,
      fileSizeBytes: fileSizeBytes,
      audioFormat: audioFormat,
      bitrateKbps: bitrateKbps,
      cachedQuality: cachedQuality,
      cacheEtag: cacheEtag,
      cachedAt: cachedAt,
      lastPlayedAt: lastPlayedAt,
      playCount: playCount,
      trackNumber: trackNumber,
      discNumber: discNumber,
      year: year,
    );
  }
}

extension TrackEntityMapper on Track {
  /// Maps the domain entity to a fresh Isar row.
  TrackModel toModel() {
    return TrackModel()
      ..sourceId = sourceId
      ..title = title
      ..artist = artist
      ..album = album
      ..durationMs = durationMs
      ..thumbnailUrl = thumbnailUrl
      ..localThumbnailPath = localThumbnailPath
      ..source = source
      ..streamUrl = streamUrl
      ..streamUrlExpiresAt = streamUrlExpiresAt
      ..localAudioPath = localAudioPath
      ..isCached = isCached
      ..isLiked = isLiked
      ..isPinned = isPinned
      ..fileSizeBytes = fileSizeBytes
      ..audioFormat = audioFormat
      ..bitrateKbps = bitrateKbps
      ..cachedQuality = cachedQuality
      ..cacheEtag = cacheEtag
      ..cachedAt = cachedAt
      ..lastPlayedAt = lastPlayedAt
      ..playCount = playCount
      ..trackNumber = trackNumber
      ..discNumber = discNumber
      ..year = year
      ..createdAt = DateTime.now()
      ..updatedAt = DateTime.now();
  }
}
