import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_service.dart';
import '../../../../shared/providers/track_repository_provider.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../domain/entities/browse_models.dart';

/// Recent tracks for the browse hub. Uses the same local history as Home —
/// no mock data and no new endpoint.
final browseRecentlyPlayedProvider = FutureProvider<List<Track>>((ref) async {
  final repo = ref.watch(trackRepositoryProvider);
  final result = await repo.getRecentlyPlayedTracks(limit: 6);
  return result.fold(
    (failure) => throw Exception(failure.message),
    (tracks) => tracks,
  );
});

final artistDetailsProvider =
    FutureProvider.autoDispose.family<ArtistDetails, String>((ref, id) async {
  final apiService = ref.read(apiServiceProvider);
  return ArtistDetails.fromDto(await apiService.getArtistDetails(id));
});

final albumDetailsProvider =
    FutureProvider.autoDispose.family<AlbumDetails, String>((ref, id) async {
  final apiService = ref.read(apiServiceProvider);
  return AlbumDetails.fromDto(await apiService.getAlbumDetails(id));
});

final playlistDetailsProvider =
    FutureProvider.autoDispose.family<PlaylistDetails, String>((ref, id) async {
  final apiService = ref.read(apiServiceProvider);
  return PlaylistDetails.fromDto(await apiService.getPlaylistDetails(id));
});
