import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../errors/failures.dart';
import 'browse_dtos.dart';
import 'resolved_stream.dart';
import 'track_search_result.dart';
import 'up_next_track.dart';
import 'youtube_music_service.dart';
import 'youtube_resolver_service.dart';

final apiServiceProvider = Provider<ApiService>((ref) {
  final music = YoutubeMusicService();
  final resolver = ref.read(youtubeResolverServiceProvider);
  ref.onDispose(music.close);
  return ApiService(music, resolver);
});

/// Facade lokal untuk semua kebutuhan konten.
///
/// Tidak ada HTTP ke backend FastAPI. Metadata diambil dari YouTube Music
/// InnerTube, stream di-resolve langsung di perangkat.
///
/// Kegagalan dipetakan ke [Failure] bertipe agar UI bisa membedakan offline
/// ([NetworkFailure]) dari masalah resolver ([ResolverFailure]). Pembatalan
/// (Dio [CancelToken]) tidak pernah dibungkus.
class ApiService {
  ApiService(this._music, this._resolver);

  final YoutubeMusicService _music;
  final YoutubeResolverService _resolver;

  Future<List<TrackSearchResult>> search(
    String query, {
    String source = 'youtube',
    int limit = 20,
  }) async {
    try {
      final results = await _music.search(
        query,
        filter: 'songs',
        limit: limit,
      );
      return results.map(TrackSearchResult.fromJson).toList();
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal mencari lagu',
        resolver: false,
      );
    }
  }

  Future<List<SearchBrowseResult>> searchArtistsOrAlbums(
    String query,
    String filter, {
    String source = 'youtube',
    int limit = 20,
  }) async {
    try {
      final results = await _music.search(query, filter: filter, limit: limit);
      return results
          .whereType<Map<String, dynamic>>()
          .map((json) => _parseBrowseResult(json, filter))
          .toList();
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal mencari $filter',
        resolver: false,
      );
    }
  }

  /// Parses one entry; a malformed entry becomes a placeholder so the
  /// remaining results, their order, and the count are preserved.
  /// Whole-search failures (including cancellation) never reach here:
  /// they come from the awaited search above and go through [_mapped].
  static SearchBrowseResult _parseBrowseResult(
    Map<String, dynamic> json,
    String filter,
  ) {
    try {
      return SearchBrowseResult.fromJson(json, filter: filter);
    } catch (_) {
      return const SearchUnparseableResult();
    }
  }

  Future<ArtistDetailsDto> getArtistDetails(String artistId) async {
    try {
      return ArtistDetailsDto.fromJson(await _music.getArtist(artistId));
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal memuat artis',
        resolver: false,
      );
    }
  }

  Future<AlbumDetailsDto> getAlbumDetails(String albumId) async {
    try {
      return AlbumDetailsDto.fromJson(await _music.getAlbum(albumId));
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal memuat album',
        resolver: false,
      );
    }
  }

  Future<PlaylistDetailsDto> getPlaylistDetails(String playlistId) async {
    try {
      return PlaylistDetailsDto.fromJson(await _music.getPlaylist(playlistId));
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal memuat playlist',
        resolver: false,
      );
    }
  }

  /// Up-next recommendations, parsed once into [UpNextTrack]s.
  Future<List<UpNextTrack>> getUpNext(String videoId) async {
    try {
      final results = await _music.getUpNext(videoId);
      return results.map(UpNextTrack.fromJson).toList();
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal memuat rekomendasi',
        resolver: false,
      );
    }
  }

  /// Legacy map payload. Kept for existing callers and fake overrides.
  ///
  /// Wave B: migrate the production callers to [resolveStream].
  /// Wave C: delete this and make the resolver return [ResolvedStream].
  Future<Map<String, dynamic>> resolve(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    if (source != 'youtube' && source != 'ytmusic') {
      throw ResolverFailure('Resolve belum tersedia untuk $source');
    }
    try {
      final data = await _resolver.resolve(sourceId, quality: quality);
      final streamUrl = data['stream_url'];
      if (streamUrl is! String || streamUrl.isEmpty) {
        throw const ResolverFailure('stream_url kosong');
      }
      return data;
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal resolve stream YouTube',
        resolver: true,
      );
    }
  }

  /// Resolves a stream and parses the legacy payload once into a
  /// [ResolvedStream].
  ///
  /// Reuses [resolve] dispatch (not the resolver directly) so existing
  /// overrides of [resolve] keep working until Wave C deletes it.
  Future<ResolvedStream> resolveStream(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    try {
      final data = await resolve(sourceId, source: source, quality: quality);
      return ResolvedStream.fromJson(data);
    } catch (error) {
      // Idempotent for errors already mapped by resolve: Failure and
      // cancellation pass through _mapped unchanged.
      throw _mapped(
        error,
        context: 'Gagal resolve stream YouTube',
        resolver: true,
      );
    }
  }

  /// Maps a raw error to a typed [Failure] while letting cancellation pass.
  static Object _mapped(
    Object error, {
    required String context,
    required bool resolver,
  }) {
    if (_isCancellation(error)) return error;
    return _failureFor(error, context: context, resolver: resolver);
  }

  static bool _isCancellation(Object error) =>
      error is DioException && CancelToken.isCancel(error);

  static Failure _failureFor(
    Object error, {
    required String context,
    required bool resolver,
  }) {
    if (error is Failure) return error;

    if (error is YoutubeMusicException) {
      final message = '$context: ${error.message}';
      return _isAuthStatus(error.statusCode)
          ? ResolverFailure(message)
          : NetworkFailure(message);
    }

    if (error is DioException) {
      final status = error.response?.statusCode;
      final detail = status == null
          ? error.type.name
          : '${error.type.name} (HTTP $status)';
      final message = '$context: $detail';
      return _isAuthStatus(status)
          ? ResolverFailure(message)
          : NetworkFailure(message);
    }

    if (error is SocketException ||
        error is TimeoutException ||
        error is HttpException) {
      return NetworkFailure('$context: $error');
    }

    return resolver
        ? ResolverFailure('$context: $error')
        : NetworkFailure('$context: $error');
  }

  static bool _isAuthStatus(int? status) =>
      status == 401 || status == 403 || status == 429;
}
