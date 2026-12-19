import 'package:isar/isar.dart';
import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../domain/entities/playlist.dart';
import '../../domain/failures/playlist_failures.dart';
import '../../domain/repositories/playlist_repository.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/data/models/track_model.dart';
import '../../../../core/constants/enums.dart';
import '../models/playlist_model.dart';
import '../models/playlist_track_model.dart';
import '../models/play_history_model.dart';
import 'package:my_music_player/shared/data/mappers/track_mapper.dart';

// Compatibility re-export for importers that wave A may not touch
// (blocked by files owned by another session); remove in wave B.
export '../../di/library_providers.dart' show playlistRepositoryProvider;

class PlaylistRepositoryImpl implements PlaylistRepository {
  final Isar isar;

  PlaylistRepositoryImpl(this.isar);

  Future<Playlist> _createPlaylist(String name, {String? description}) async {
    final now = DateTime.now();
    final model = PlaylistModel()
      ..name = name
      ..description = description
      ..createdAt = now
      ..updatedAt = now;

    try {
      await isar.writeTxn(() async {
        final existing =
            await isar.playlistModels.filter().nameEqualTo(name).findFirst();
        if (existing != null) throw PlaylistNameExistsFailure(name);
        await isar.playlistModels.put(model);
      });
    } on IsarUniqueViolationError {
      // The unique index still rejects the write under a race.
      throw PlaylistNameExistsFailure(name);
    }

    return _mapPlaylistModelToEntity(model, 0, const [], 0);
  }

  Future<void> _updatePlaylist(Playlist playlist) async {
    if (playlist.id == null) return;

    final model = await isar.playlistModels.get(playlist.id!);
    if (model == null) return;

    model.name = playlist.name;
    model.description = playlist.description;
    model.updatedAt = DateTime.now();

    await isar.writeTxn(() async {
      await isar.playlistModels.put(model);
    });
  }

  Future<void> _deletePlaylist(int id) async {
    await isar.writeTxn(() async {
      await isar.playlistModels.delete(id);
      await isar.playlistTrackModels.filter().playlistIdEqualTo(id).deleteAll();
    });
  }

  // Premium: single helper — tidak duplikat mosaic logic di 2 method
  Future<List<String>> _thumbUrlsForPlaylist(int playlistId) async {
    final firstPtModels = await isar.playlistTrackModels
        .filter()
        .playlistIdEqualTo(playlistId)
        .sortByOrderIndex()
        .limit(4)
        .findAll();
    final urls = <String>[];
    for (final pt in firstPtModels) {
      final tm = await isar.trackModels
          .filter()
          .sourceIdEqualTo(pt.trackSourceId)
          .findFirst();
      if (tm != null) {
        final url = tm.localThumbnailPath ?? tm.thumbnailUrl;
        if (url != null && url.isNotEmpty) urls.add(url);
      }
    }
    return urls;
  }

  /// Sums track durations with one query per 64 playlist entries instead of
  /// one query per track.
  Future<int> _totalDurationMsForPlaylist(int playlistId) async {
    final items = await isar.playlistTrackModels
        .filter()
        .playlistIdEqualTo(playlistId)
        .findAll();
    if (items.isEmpty) return 0;

    final ids = items.map((item) => item.trackSourceId).toList();
    var total = 0;
    const chunkSize = 64;
    for (var start = 0; start < ids.length; start += chunkSize) {
      final end =
          start + chunkSize < ids.length ? start + chunkSize : ids.length;
      var query = isar.trackModels.filter().sourceIdEqualTo(ids[start]);
      for (var i = start + 1; i < end; i++) {
        query = query.or().sourceIdEqualTo(ids[i]);
      }
      final models = await query.findAll();
      total += _sumDurationMs(models);
    }
    return total;
  }

  int _sumDurationMs(Iterable<TrackModel> models) {
    var total = 0;
    for (final model in models) {
      total += model.durationMs;
    }
    return total;
  }

  Future<List<Playlist>> _getAllPlaylists() async {
    final models = await isar.playlistModels.where().findAll();
    final result = <Playlist>[];
    for (final model in models) {
      final count = await isar.playlistTrackModels
          .filter()
          .playlistIdEqualTo(model.id)
          .count();
      final thumbnailUrls = await _thumbUrlsForPlaylist(model.id);
      final totalDurationMs = await _totalDurationMsForPlaylist(model.id);
      result.add(
        _mapPlaylistModelToEntity(
          model,
          count,
          thumbnailUrls,
          totalDurationMs,
        ),
      );
    }
    return result;
  }

  Future<Playlist?> _getPlaylistById(int id) async {
    final model = await isar.playlistModels.get(id);
    if (model == null) return null;
    final count =
        await isar.playlistTrackModels.filter().playlistIdEqualTo(id).count();
    final thumbnailUrls = await _thumbUrlsForPlaylist(model.id);
    final totalDurationMs = await _totalDurationMsForPlaylist(model.id);
    return _mapPlaylistModelToEntity(
      model,
      count,
      thumbnailUrls,
      totalDurationMs,
    );
  }

  Future<List<Track>> _getPlaylistTracks(int playlistId) async {
    final ptModels = await isar.playlistTrackModels
        .filter()
        .playlistIdEqualTo(playlistId)
        .sortByOrderIndex()
        .findAll();

    final trackSourceIds = ptModels.map((e) => e.trackSourceId).toList();

    final tracks = <Track>[];
    for (final id in trackSourceIds) {
      final trackModel =
          await isar.trackModels.filter().sourceIdEqualTo(id).findFirst();
      if (trackModel != null) {
        tracks.add(trackModel.toTrack());
      }
    }

    return tracks;
  }

  Future<void> _addTrackToPlaylist(int playlistId, Track track) async {
    final res = await _addTracksToPlaylist(playlistId, [track]);
    if (res.existed > 0) {
      // No-op for UI, caller shows AlreadyExists
    }
  }

  Future<({int added, int existed})> _addTracksToPlaylist(
      int playlistId, List<Track> tracks) async {
    // Skip duplicates in the source list, keeping the first occurrence order.
    final seenIds = <String>{};
    final uniqueTracks = <Track>[];
    for (final track in tracks) {
      if (seenIds.add(track.sourceId)) uniqueTracks.add(track);
    }
    if (uniqueTracks.isEmpty) return (added: 0, existed: 0);

    var added = 0;
    var existed = 0;
    // Check membership and insert in one write transaction: a double submit
    // then sees the rows written by the first call.
    await isar.writeTxn(() async {
      final playlist = await isar.playlistModels.get(playlistId);
      if (playlist == null) {
        throw StateError('Playlist $playlistId does not exist');
      }

      final existingModels = await isar.playlistTrackModels
          .filter()
          .playlistIdEqualTo(playlistId)
          .findAll();
      final existingIds = existingModels.map((m) => m.trackSourceId).toSet();

      final toAdd = uniqueTracks
          .where((track) => !existingIds.contains(track.sourceId))
          .toList();
      existed = uniqueTracks.length - toAdd.length;
      if (toAdd.isEmpty) return;

      var nextOrder = 0;
      for (final item in existingModels) {
        if (item.orderIndex >= nextOrder) nextOrder = item.orderIndex + 1;
      }
      final models = toAdd
          .map((track) => PlaylistTrackModel()
            ..playlistId = playlistId
            ..trackSourceId = track.sourceId
            ..orderIndex = nextOrder++
            ..addedAt = DateTime.now())
          .toList();

      // A track that was never played may have no TrackModel row yet. Insert
      // only the missing ones so playlist joins resolve, and never overwrite
      // metadata that is already stored.
      final storedModels = await isar.trackModels.getAllBySourceIdSource(
        toAdd.map((track) => track.sourceId).toList(),
        toAdd.map((track) => track.source).toList(),
      );
      final missingModels = [
        for (var i = 0; i < toAdd.length; i++)
          if (storedModels[i] == null) toAdd[i].toModel(),
      ];

      await isar.playlistTrackModels.putAll(models);
      if (missingModels.isNotEmpty) {
        await isar.trackModels.putAll(missingModels);
      }
      playlist.updatedAt = DateTime.now();
      await isar.playlistModels.put(playlist);
      added = models.length;
    });
    return (added: added, existed: existed);
  }

  Future<void> _removeTrackFromPlaylist(
      int playlistId, String trackSourceId) async {
    await isar.writeTxn(() async {
      await isar.playlistTrackModels
          .filter()
          .playlistIdEqualTo(playlistId)
          .trackSourceIdEqualTo(trackSourceId)
          .deleteAll();

      // We should ideally re-adjust orderIndex for remaining items, but not strictly necessary for display
      final playlist = await isar.playlistModels.get(playlistId);
      if (playlist != null) {
        playlist.updatedAt = DateTime.now();
        await isar.playlistModels.put(playlist);
      }
    });
  }

  Future<void> _reorderTracks(
      int playlistId, int oldIndex, int newIndex) async {
    // Reorder logic
    if (oldIndex == newIndex) return;

    final tracks = await isar.playlistTrackModels
        .filter()
        .playlistIdEqualTo(playlistId)
        .sortByOrderIndex()
        .findAll();

    if (oldIndex >= tracks.length || newIndex > tracks.length) return;

    if (newIndex > oldIndex) {
      newIndex -= 1;
    }

    final item = tracks.removeAt(oldIndex);
    tracks.insert(newIndex, item);

    await isar.writeTxn(() async {
      for (int i = 0; i < tracks.length; i++) {
        tracks[i].orderIndex = i;
        await isar.playlistTrackModels.put(tracks[i]);
      }
    });
  }

  Future<Playlist> _getVirtualPlaylist(String virtualId) async {
    String name = 'Playlist';
    int count = 0;
    int totalDurationMs = 0;
    List<String> thumbnailUrls = [];
    List<TrackModel> tracks = [];

    if (virtualId == VirtualPlaylists.likedSongs) {
      name = 'Liked Songs';
      tracks = await isar.trackModels.filter().isLikedEqualTo(true).findAll();
      count = tracks.length;
      totalDurationMs = _sumDurationMs(tracks);
    } else if (virtualId == VirtualPlaylists.recentlyPlayed) {
      name = 'Recently Played';
      tracks = await isar.trackModels
          .filter()
          .lastPlayedAtIsNotNull()
          .sortByLastPlayedAtDesc()
          .findAll();
      count = tracks.length;
      totalDurationMs = _sumDurationMs(tracks);
    } else if (virtualId == VirtualPlaylists.cachedSongs) {
      name = 'Downloaded';
      // Exclude local device songs
      final allCached =
          await isar.trackModels.filter().isCachedEqualTo(true).findAll();
      tracks = allCached.where((t) => t.source != TrackSource.local).toList();
      count = tracks.length;
      totalDurationMs = _sumDurationMs(tracks);
    }

    for (final trackModel in tracks.take(4)) {
      final url = trackModel.localThumbnailPath ?? trackModel.thumbnailUrl;
      if (url != null && url.isNotEmpty) {
        thumbnailUrls.add(url);
      }
    }

    return Playlist(
      id: -1, // Use -1 to denote virtual
      name: name,
      isSystem: true,
      trackCount: count,
      thumbnailUrls: thumbnailUrls,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      totalDurationMs: totalDurationMs,
    );
  }

  Future<void> _addToPlayHistory(String trackSourceId) async {
    final model = PlayHistoryModel()
      ..trackSourceId = trackSourceId
      ..playedAt = DateTime.now();

    await isar.writeTxn(() async {
      await isar.playHistoryModels.put(model);

      // Enforce 10000 items limit for yearly Recap (was 1000 → hilang Jan-Nov)
      final count = await isar.playHistoryModels.count();
      if (count > 10000) {
        // Delete oldest
        final toDeleteCount = count - 10000;
        final toDelete = await isar.playHistoryModels
            .where()
            .sortByPlayedAt()
            .limit(toDeleteCount)
            .findAll();
        for (final item in toDelete) {
          await isar.playHistoryModels.delete(item.id);
        }
      }
    });
  }

  Future<List<Track>> _getPlayHistory({int limit = 20}) async {
    final trackModels = await isar.trackModels
        .filter()
        .lastPlayedAtIsNotNull()
        .sortByLastPlayedAtDesc()
        .limit(limit)
        .findAll();

    return trackModels.map((m) => m.toTrack()).toList();
  }

  Future<List<Track>> _getRecentlyPlayedTracks({
    int days = 30,
    int limit = 100,
    DateTime? now,
  }) async {
    if (days <= 0 || limit <= 0) return const [];

    final history = await _playHistorySince(days: days, now: now);
    final seen = <String>{};
    final sourceIds = <String>[];
    for (final entry in history) {
      if (!seen.add(entry.trackSourceId)) continue;
      sourceIds.add(entry.trackSourceId);
      if (sourceIds.length >= limit) break;
    }

    final tracks = <Track>[];
    for (final sourceId in sourceIds) {
      final model =
          await isar.trackModels.filter().sourceIdEqualTo(sourceId).findFirst();
      if (model != null) tracks.add(model.toTrack());
    }
    return tracks;
  }

  Future<int> _getRecentlyPlayedCount({int days = 30, DateTime? now}) async {
    if (days <= 0) return 0;
    final history = await _playHistorySince(days: days, now: now);
    return history.map((entry) => entry.trackSourceId).toSet().length;
  }

  Future<List<PlayHistoryModel>> _playHistorySince({
    required int days,
    DateTime? now,
  }) {
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: days));
    return isar.playHistoryModels
        .filter()
        .playedAtGreaterThan(cutoff, include: true)
        .sortByPlayedAtDesc()
        .findAll();
  }

  Future<void> _clearPlayHistory() async {
    await isar.writeTxn(() async {
      await isar.playHistoryModels.clear();
      final tracks =
          await isar.trackModels.filter().lastPlayedAtIsNotNull().findAll();
      for (final track in tracks) {
        track.lastPlayedAt = null;
      }
      await isar.trackModels.putAll(tracks);
    });
  }

  Playlist _mapPlaylistModelToEntity(
    PlaylistModel model,
    int trackCount,
    List<String> thumbnailUrls,
    int totalDurationMs,
  ) {
    return Playlist(
      id: model.id,
      name: model.name,
      description: model.description,
      isSystem: model.isSystem,
      trackCount: trackCount,
      thumbnailUrls: thumbnailUrls,
      createdAt: model.createdAt,
      updatedAt: model.updatedAt,
      totalDurationMs: totalDurationMs,
    );
  }

  Future<Either<Failure, T>> _guard<T>(
    String context,
    Future<T> Function() action,
  ) {
    return guardRepositoryCall(
      action,
      onError: (error) =>
          error is Failure ? error : CacheFailure('$context failed: $error'),
    );
  }

  @override
  Future<Either<Failure, Playlist>> createPlaylist(
    String name, {
    String? description,
  }) =>
      _guard(
        'create playlist',
        () => _createPlaylist(name, description: description),
      );

  @override
  Future<Either<Failure, void>> updatePlaylist(Playlist playlist) =>
      _guard('update playlist', () => _updatePlaylist(playlist));

  @override
  Future<Either<Failure, void>> deletePlaylist(int id) =>
      _guard('delete playlist', () => _deletePlaylist(id));

  @override
  Future<Either<Failure, List<Playlist>>> getAllPlaylists() =>
      _guard('load playlists', _getAllPlaylists);

  @override
  Future<Either<Failure, Playlist?>> getPlaylistById(int id) =>
      _guard('load playlist', () => _getPlaylistById(id));

  @override
  Future<Either<Failure, List<Track>>> getPlaylistTracks(int playlistId) =>
      _guard('load playlist tracks', () => _getPlaylistTracks(playlistId));

  @override
  Future<Either<Failure, void>> addTrackToPlaylist(
    int playlistId,
    Track track,
  ) =>
      _guard(
        'add track to playlist',
        () => _addTrackToPlaylist(playlistId, track),
      );

  @override
  Future<Either<Failure, ({int added, int existed})>> addTracksToPlaylist(
    int playlistId,
    List<Track> tracks,
  ) =>
      _guard(
        'add tracks to playlist',
        () => _addTracksToPlaylist(playlistId, tracks),
      );

  @override
  Future<Either<Failure, void>> removeTrackFromPlaylist(
    int playlistId,
    String trackSourceId,
  ) =>
      _guard(
        'remove track from playlist',
        () => _removeTrackFromPlaylist(playlistId, trackSourceId),
      );

  @override
  Future<Either<Failure, void>> reorderTracks(
    int playlistId,
    int oldIndex,
    int newIndex,
  ) =>
      _guard(
        'reorder playlist',
        () => _reorderTracks(playlistId, oldIndex, newIndex),
      );

  @override
  Future<Either<Failure, Playlist>> getVirtualPlaylist(String virtualId) =>
      _guard('load virtual playlist', () => _getVirtualPlaylist(virtualId));

  @override
  Future<Either<Failure, void>> addToPlayHistory(String trackSourceId) =>
      _guard('record play history', () => _addToPlayHistory(trackSourceId));

  @override
  Future<Either<Failure, List<Track>>> getPlayHistory({int limit = 20}) =>
      _guard('load play history', () => _getPlayHistory(limit: limit));

  @override
  Future<Either<Failure, List<Track>>> getRecentlyPlayedTracks({
    int days = 30,
    int limit = 100,
    DateTime? now,
  }) =>
      _guard(
        'load recently played tracks',
        () => _getRecentlyPlayedTracks(days: days, limit: limit, now: now),
      );

  @override
  Future<Either<Failure, int>> getRecentlyPlayedCount({
    int days = 30,
    DateTime? now,
  }) =>
      _guard(
        'count recently played tracks',
        () => _getRecentlyPlayedCount(days: days, now: now),
      );

  @override
  Future<Either<Failure, void>> clearPlayHistory() =>
      _guard('clear play history', _clearPlayHistory);

  @override
  Future<Either<Failure, List<Track>>> getLikedTracks() => _guard(
        'load liked tracks',
        () async {
          final models =
              await isar.trackModels.filter().isLikedEqualTo(true).findAll();
          return models.map((m) => m.toTrack()).toList();
        },
      );

  @override
  Future<Either<Failure, List<Track>>> getCachedTracks() => _guard(
        'load cached tracks',
        () async {
          final models =
              await isar.trackModels.filter().isCachedEqualTo(true).findAll();
          return models.map((m) => m.toTrack()).toList();
        },
      );
}
