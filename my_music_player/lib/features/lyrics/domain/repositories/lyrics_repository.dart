import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/failures.dart';
import '../entities/lyrics.dart';

import '../../../../core/providers/isar_provider.dart';
import '../../../../core/network/dio_client.dart';
import '../../data/repositories/lyrics_repository_impl.dart';

final lyricsRepositoryProvider = Provider<LyricsRepository>((ref) {
  return LyricsRepositoryImpl(
    cache: IsarLyricsCacheStore(ref.watch(isarProvider)),
    dio: ref.watch(dioProvider),
  );
});

abstract class LyricsRepository {
  /// Returns [Failure] for network/server problems and a [Lyrics] value with
  /// [LyricsType.notFound] only when the song genuinely has no lyrics.
  Future<Either<Failure, Lyrics>> getLyrics(
    String sourceId,
    String title,
    String artist,
  );
}
