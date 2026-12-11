import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/providers/device_songs_provider.dart';
import '../../../../shared/providers/library_revision_provider.dart';
import '../../di/library_providers.dart';
import '../../domain/entities/playlist.dart';
import '../../domain/repositories/playlist_repository.dart';
import 'downloaded_provider.dart';
import 'playlist_detail_provider.dart';

final allPlaylistsProvider = FutureProvider<List<Playlist>>((ref) async {
  ref.watch(libraryRevisionProvider);
  final repo = ref.watch(playlistRepositoryProvider);

  final virtuals = [
    (await repo.getVirtualPlaylist(VirtualPlaylists.likedSongs)).orThrow(),
    (await repo.getVirtualPlaylist(VirtualPlaylists.recentlyPlayed)).orThrow(),
    (await repo.getVirtualPlaylist(VirtualPlaylists.cachedSongs)).orThrow(),
  ];

  final users = (await repo.getAllPlaylists()).orThrow();

  return [...virtuals, ...users];
});

/// Premium: fetch single playlist by id deep-link safe (no `extra` needed)
final playlistByIdProvider =
    FutureProvider.autoDispose.family<Playlist?, int>((ref, id) async {
  final repo = ref.watch(playlistRepositoryProvider);
  // virtual playlists use synthetic id -1 — resolve from allPlaylists
  if (id == -1) return null;
  return (await repo.getPlaylistById(id)).orThrow();
});

/// Distinct tracks reachable from the library hub header.
///
/// Unions Liked Songs, every user playlist, device songs and downloads, so a
/// track that appears in more than one place is counted once.
final libraryTrackTotalProvider = FutureProvider<int>((ref) async {
  final playlists = await ref.watch(allPlaylistsProvider.future);
  final liked = playlists
      .where((playlist) => playlist.isSystem && playlist.name == 'Liked Songs')
      .firstOrNull;
  final userPlaylists = playlists.where((playlist) => !playlist.isSystem);

  final sourceIds = <String>{};
  void addAll(Iterable<Track> tracks) {
    for (final track in tracks) {
      sourceIds.add(track.sourceId);
    }
  }

  if (liked != null) {
    addAll(await ref.watch(playlistTracksProvider(liked).future));
  }
  for (final playlist in userPlaylists) {
    addAll(await ref.watch(playlistTracksProvider(playlist).future));
  }
  addAll(await ref.watch(deviceSongsProvider.future));
  addAll(await ref.watch(downloadedTracksProvider.future));

  return sourceIds.length;
});

/// True when the library has no user content yet: no user playlist, no liked
/// tracks, no local songs, no cache and no listening history.
///
/// Derived from provider state only. Reading the providers performs the I/O;
/// this provider never touches storage during widget `build()`.
final libraryFirstRunProvider = Provider<bool>((ref) {
  final playlists = ref.watch(allPlaylistsProvider).valueOrNull;
  if (playlists == null) return false;
  final deviceSongs = ref.watch(deviceSongsProvider).valueOrNull;
  final hasUserPlaylist = playlists.any((playlist) => !playlist.isSystem);
  int systemTrackCount(String name) => playlists
      .where((playlist) => playlist.isSystem && playlist.name == name)
      .fold<int>(0, (sum, playlist) => sum + playlist.trackCount);

  return !hasUserPlaylist &&
      (deviceSongs?.isEmpty ?? true) &&
      systemTrackCount('Liked Songs') == 0 &&
      systemTrackCount('Downloaded') == 0 &&
      systemTrackCount('Recently Played') == 0;
});
