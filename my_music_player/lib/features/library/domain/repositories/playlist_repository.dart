import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../../../../shared/domain/entities/track.dart';
import '../entities/playlist.dart';

abstract class PlaylistRepository {
  Future<Either<Failure, Playlist>> createPlaylist(
    String name, {
    String? description,
  });
  Future<Either<Failure, void>> updatePlaylist(Playlist playlist);
  Future<Either<Failure, void>> deletePlaylist(int id);
  Future<Either<Failure, List<Playlist>>> getAllPlaylists();
  Future<Either<Failure, Playlist?>> getPlaylistById(int id);

  // Track operations inside playlist
  Future<Either<Failure, List<Track>>> getPlaylistTracks(int playlistId);
  Future<Either<Failure, void>> addTrackToPlaylist(int playlistId, Track track);

  /// Premium batch: single writeTxn, return {added, existed}
  Future<Either<Failure, ({int added, int existed})>> addTracksToPlaylist(
      int playlistId, List<Track> tracks);
  Future<Either<Failure, void>> removeTrackFromPlaylist(
      int playlistId, String trackSourceId);
  Future<Either<Failure, void>> reorderTracks(
      int playlistId, int oldIndex, int newIndex);

  // Virtual Playlists (System)
  Future<Either<Failure, Playlist>> getVirtualPlaylist(String virtualId);

  // Play History
  Future<Either<Failure, void>> addToPlayHistory(String trackSourceId);
  Future<Either<Failure, List<Track>>> getPlayHistory({int limit = 20});

  /// Distinct tracks played since [now] minus [days], newest first.
  ///
  /// [now] is injectable so tests can pin the cutoff.
  Future<Either<Failure, List<Track>>> getRecentlyPlayedTracks({
    int days = 30,
    int limit = 100,
    DateTime? now,
  });

  /// Distinct `trackSourceId` values played since [now] minus [days].
  Future<Either<Failure, int>> getRecentlyPlayedCount({
    int days = 30,
    DateTime? now,
  });

  /// Deletes the play history and clears `lastPlayedAt`.
  ///
  /// `playCount` is intentionally preserved for recap and track stats.
  Future<Either<Failure, void>> clearPlayHistory();

  /// Liked tracks, newest-first ordering independent (virtual playlist).
  Future<Either<Failure, List<Track>>> getLikedTracks();

  /// Cached (downloaded) tracks, including local device copies.
  Future<Either<Failure, List<Track>>> getCachedTracks();
}

// Constants for virtual playlists
class VirtualPlaylists {
  static const String likedSongs = '__liked_songs__';
  static const String recentlyPlayed = '__recently_played__';
  static const String cachedSongs = '__cached_songs__';
}
