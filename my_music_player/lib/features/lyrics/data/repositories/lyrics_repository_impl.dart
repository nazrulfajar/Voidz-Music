import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:isar/isar.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/utils/app_logger.dart';
import '../../domain/entities/lyrics.dart' as entity;
import '../../domain/repositories/lyrics_repository.dart';
import '../models/lyrics_cache_model.dart';

/// How long a "no lyrics" answer is trusted before asking LRCLIB again.
const Duration kLyricsNotFoundTtl = Duration(days: 7);

/// Cache seam so the repository logic can be tested without Isar.
abstract interface class LyricsCacheStore {
  Future<LyricsCacheModel?> findBySourceId(String sourceId);

  Future<void> put(LyricsCacheModel model);
}

class IsarLyricsCacheStore implements LyricsCacheStore {
  IsarLyricsCacheStore(this._isar);

  final Isar _isar;

  @override
  Future<LyricsCacheModel?> findBySourceId(String sourceId) =>
      _isar.lyricsCacheModels.where().sourceIdEqualTo(sourceId).findFirst();

  @override
  Future<void> put(LyricsCacheModel model) async {
    await _isar.writeTxn(() async {
      await _isar.lyricsCacheModels.put(model);
    });
  }
}

class LyricsRepositoryImpl implements LyricsRepository {
  LyricsRepositoryImpl({
    required LyricsCacheStore cache,
    required this.dio,
    DateTime Function()? now,
    Duration notFoundTtl = kLyricsNotFoundTtl,
  })  : _cache = cache,
        _now = now ?? DateTime.now,
        _notFoundTtl = notFoundTtl;

  final LyricsCacheStore _cache;
  final Dio dio;
  final DateTime Function() _now;
  final Duration _notFoundTtl;

  @override
  Future<Either<Failure, entity.Lyrics>> getLyrics(
    String sourceId,
    String title,
    String artist,
  ) async {
    // 1. Cache lokal. notFound hanya dipercaya selama TTL.
    final cached = await _readCache(sourceId);
    if (cached != null) {
      if (cached.lyricsType != LyricsType.notFound) {
        return Right(_toEntity(cached));
      }
      if (_now().difference(cached.fetchedAt) < _notFoundTtl) {
        return Right(_notFound(sourceId));
      }
    }

    // 2. Ambil langsung dari LRCLIB (tanpa proxy backend).
    try {
      final response = await dio.get(
        '/api/get',
        queryParameters: {
          'track_name': title,
          'artist_name': artist,
        },
      );

      final data = response.data;
      final model = _modelFor(
        sourceId,
        data is Map ? Map<String, dynamic>.from(data) : null,
      );
      await _writeCache(model);
      return Right(_toEntity(model));
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      if (error.response?.statusCode == 404) {
        final model = _modelFor(sourceId, null);
        await _writeCache(model);
        return Right(_notFound(sourceId));
      }
      return Left(_networkFailure(error));
    } catch (error) {
      return Left(_networkFailure(error));
    }
  }

  Future<LyricsCacheModel?> _readCache(String sourceId) async {
    try {
      return await _cache.findBySourceId(sourceId);
    } catch (e) {
      appLogger.d('Lyrics cache read failed: $e');
      return null;
    }
  }

  Future<void> _writeCache(LyricsCacheModel model) async {
    try {
      await _cache.put(model);
    } catch (e) {
      appLogger.d('Lyrics cache write failed: $e');
    }
  }

  LyricsCacheModel _modelFor(
    String sourceId,
    Map<String, dynamic>? data,
  ) {
    final synced = data?['syncedLyrics'] as String?;
    final plain = data?['plainLyrics'] as String?;
    final instrumental = data?['instrumental'] == true;
    final type = instrumental || (synced == null && plain == null)
        ? LyricsType.notFound
        : (synced != null ? LyricsType.synced : LyricsType.plain);

    return LyricsCacheModel()
      ..sourceId = sourceId
      ..syncedLyrics = synced
      ..plainLyrics = plain
      ..lyricsType = type
      ..fetchedAt = _now();
  }

  entity.Lyrics _toEntity(LyricsCacheModel model) => entity.Lyrics(
        sourceId: model.sourceId,
        syncedLyrics: model.syncedLyrics,
        plainLyrics: model.plainLyrics,
        type: _mapTypeToEntity(model.lyricsType),
      );

  entity.Lyrics _notFound(String sourceId) =>
      entity.Lyrics(sourceId: sourceId, type: entity.LyricsType.notFound);

  NetworkFailure _networkFailure(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      return NetworkFailure(
        status == null
            ? 'Lyrics request failed: ${error.type.name}'
            : 'Lyrics request failed: HTTP $status',
      );
    }
    return NetworkFailure('Lyrics request failed: $error');
  }

  entity.LyricsType _mapTypeToEntity(LyricsType type) {
    switch (type) {
      case LyricsType.synced:
        return entity.LyricsType.synced;
      case LyricsType.plain:
        return entity.LyricsType.plain;
      case LyricsType.notFound:
        return entity.LyricsType.notFound;
    }
  }
}
