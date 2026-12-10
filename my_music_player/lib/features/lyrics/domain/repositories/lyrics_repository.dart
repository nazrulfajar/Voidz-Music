import 'package:dartz/dartz.dart';
import '../../../../core/errors/failures.dart';
import '../entities/lyrics.dart';

abstract class LyricsRepository {
  /// Returns [Failure] for network/server problems and a [Lyrics] value with
  /// [LyricsType.notFound] only when the song genuinely has no lyrics.
  Future<Either<Failure, Lyrics>> getLyrics(
    String sourceId,
    String title,
    String artist,
  );
}
