import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart' hide LyricsType;
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/features/lyrics/di/lyrics_providers.dart';
import 'package:my_music_player/features/lyrics/domain/entities/lyrics.dart';
import 'package:my_music_player/features/lyrics/domain/repositories/lyrics_repository.dart';
import 'package:my_music_player/main.dart' show silentLyricsPrefetchOverride;
import 'package:my_music_player/shared/domain/entities/track.dart';

class _RecordingLyricsRepository implements LyricsRepository {
  _RecordingLyricsRepository(this.result);

  Either<Failure, Lyrics> result;
  final calls = <(String, String, String)>[];

  @override
  Future<Either<Failure, Lyrics>> getLyrics(
    String sourceId,
    String title,
    String artist,
  ) async {
    calls.add((sourceId, title, artist));
    return result;
  }
}

Track _track() {
  return const Track(
    sourceId: 'a',
    title: 'Track a',
    artist: 'Artist a',
    durationMs: 1000,
    source: TrackSource.youtube,
  );
}

void main() {
  test('composition root binds silent prefetch to the lyrics repository',
      () async {
    final repo = _RecordingLyricsRepository(
      Right(Lyrics(sourceId: 'a', plainLyrics: 'la', type: LyricsType.plain)),
    );
    final container = ProviderContainer(
      overrides: [
        lyricsRepositoryProvider.overrideWithValue(repo),
        silentLyricsPrefetchOverride,
      ],
    );
    addTearDown(container.dispose);

    final prefetch = container.read(silentLyricsPrefetchProvider);
    expect(prefetch, isNotNull);
    expect(await prefetch!(_track()), isNull);
    expect(repo.calls, [('a', 'Track a', 'Artist a')]);

    repo.result = const Left(CacheFailure('no lyrics'));
    final failure = await prefetch(_track());
    expect(failure, isA<CacheFailure>());
    expect(failure?.message, 'no lyrics');
  });

  test('cache DI leaves silent prefetch unbound by default', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(silentLyricsPrefetchProvider), isNull);
  });
}
