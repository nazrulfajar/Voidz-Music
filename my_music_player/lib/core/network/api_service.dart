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
      // A typed browse adapter already parsed each entry; a song entry
      // that is not a SearchSongResult (placeholder or wrong kind) fails
      // the whole song search, exactly as a malformed map did before.
      return results.map((result) {
        if (result is SearchSongResult) return result.track;
        throw const FormatException('Invalid song search result');
      }).toList();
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
      // Placeholders for malformed entries are produced by the adapter,
      // preserving order and count; whole-search failures (including
      // cancellation) come from the awaited search and go through
      // [_mapped] below.
      return await _music.search(query, filter: filter, limit: limit);
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal mencari $filter',
        resolver: false,
      );
    }
  }

  Future<ArtistDetailsDto> getArtistDetails(String artistId) async {
    try {
      return await _music.getArtist(artistId);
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
      return await _music.getAlbum(albumId);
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
      return await _music.getPlaylist(playlistId);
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
      return await _music.getUpNext(videoId);
    } catch (error) {
      throw _mapped(
        error,
        context: 'Gagal memuat rekomendasi',
        resolver: false,
      );
    }
  }

  /// Resolves a stream into a typed [ResolvedStream].
  Future<ResolvedStream> resolveStream(
    String sourceId, {
    String source = 'youtube',
    String quality = 'medium',
  }) async {
    if (source != 'youtube' && source != 'ytmusic') {
      throw ResolverFailure('Resolve belum tersedia untuk $source');
    }
    try {
      final stream = await _resolver.resolve(sourceId, quality: quality);
      if (stream.streamUrl.isEmpty) {
        throw const ResolverFailure('stream_url kosong');
      }
      return stream;
    } catch (error) {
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
