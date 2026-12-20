import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/home/domain/genre_profile.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

({String sourceId, DateTime playedAt}) _play(String id, DateTime at) =>
    (sourceId: id, playedAt: at);

Track _track(String id, {String artist = 'Artist'}) => Track(
      sourceId: id,
      title: 'Track $id',
      artist: artist,
      durationMs: 1000,
      source: TrackSource.local,
    );

List<String> _ids(List<Track> tracks) =>
    tracks.map((track) => track.sourceId).toList();

void main() {
  final now = DateTime(2026, 3, 15, 12);

  group('preferredGenres', () {
    test('ranks genres by weighted plays in the last 30 days', () {
      final plays = [
        _play('rock', now.subtract(const Duration(days: 1))),
        _play('pop', now.subtract(const Duration(days: 10))),
        _play('jazz', now.subtract(const Duration(days: 31))),
      ];
      final genres = {'rock': 'Rock', 'pop': 'Pop', 'jazz': 'Jazz'};

      expect(preferredGenres(plays, genres, now), ['Rock', 'Pop']);
    });

    test('weighs plays from the last 7 days double', () {
      final plays = [
        _play('rock', now.subtract(const Duration(days: 2))),
        _play('pop', now.subtract(const Duration(days: 10))),
      ];
      final genres = {'rock': 'Rock', 'pop': 'Pop'};

      expect(preferredGenres(plays, genres, now), ['Rock', 'Pop']);
    });

    test('counts one play per track per local date', () {
      final recent = now.subtract(const Duration(days: 1));
      final plays = [
        _play('rock', recent),
        _play('rock', recent.add(const Duration(hours: 3))),
        _play('pop', recent),
      ];
      final genres = {'rock': 'Rock', 'pop': 'Pop'};

      expect(preferredGenres(plays, genres, now), ['Pop', 'Rock']);
    });

    test('counts the same track again on another date', () {
      final plays = [
        _play('rock', now.subtract(const Duration(days: 1))),
        _play('rock', now.subtract(const Duration(days: 2))),
        _play('pop', now.subtract(const Duration(days: 1))),
      ];
      final genres = {'rock': 'Rock', 'pop': 'Pop'};

      expect(preferredGenres(plays, genres, now), ['Rock', 'Pop']);
    });

    test('splits multi genre values and keeps R&B whole', () {
      final recent = now.subtract(const Duration(days: 1));
      final plays = [
        _play('a', recent),
        _play('b', recent),
        _play('c', recent)
      ];
      final genres = {
        'a': 'R&B/Soul',
        'b': 'Rock; Pop',
        'c': 'Hip-Hop/Rap',
      };

      expect(
        preferredGenres(plays, genres, now),
        ['Hip-Hop', 'Pop', 'R&B', 'Rap', 'Rock', 'Soul'],
      );
    });

    test('one play splits its weight across genres and ignores N/A', () {
      expect(
          preferredGenres([_play('a', now), _play('b', now), _play('c', now)],
              {'a': 'Jazz/Pop', 'b': 'Rock', 'c': 'N/A'}, now),
          ['Rock', 'Jazz', 'Pop']);
    });

    test('folds alias spellings onto one genre', () {
      final recent = now.subtract(const Duration(days: 1));
      final plays = [
        _play('a', recent),
        _play('b', recent),
        _play('c', recent)
      ];
      final genres = {'a': 'rnb', 'b': 'R&B', 'c': 'hip hop'};

      expect(preferredGenres(plays, genres, now), ['R&B', 'Hip-Hop']);
    });

    test('ignores empty, unknown and uncatalogued genres', () {
      final recent = now.subtract(const Duration(days: 1));
      final plays = [
        _play('a', recent),
        _play('b', recent),
        _play('c', recent)
      ];
      final genres = {'a': '', 'b': 'Unknown'};

      expect(preferredGenres(plays, genres, now), isEmpty);
    });

    test('ignores plays outside the window and in the future', () {
      final plays = [
        _play('edge', now.subtract(const Duration(days: 30))),
        _play('old', now.subtract(const Duration(days: 30, seconds: 1))),
        _play('future', now.add(const Duration(hours: 1))),
      ];
      final genres = {'edge': 'Rock', 'old': 'Pop', 'future': 'Jazz'};

      expect(preferredGenres(plays, genres, now), ['Rock']);
    });

    test('is deterministic regardless of play order', () {
      final recent = now.subtract(const Duration(days: 1));
      final plays = [
        _play('rock', recent),
        _play('pop', recent),
        _play('jazz', recent),
      ];
      final genres = {'rock': 'Rock', 'pop': 'Pop', 'jazz': 'Jazz'};
      final expected = preferredGenres(plays, genres, now);

      expect(preferredGenres(plays.reversed.toList(), genres, now), expected);
      expect(expected, ['Jazz', 'Pop', 'Rock']);
    });
  });

  group('rankMixTracks', () {
    test('orders matches by preference, then unmatched tracks', () {
      final candidates = [
        _track('rock', artist: 'A'),
        _track('jazz', artist: 'B'),
        _track('pop', artist: 'C'),
      ];
      final genres = {'rock': 'Rock', 'jazz': 'Jazz', 'pop': 'Pop'};

      expect(
        _ids(rankMixTracks(candidates, genres, ['Jazz', 'Rock'])),
        ['jazz', 'rock', 'pop'],
      );
    });

    test('matches genre tokens inside multi genre values', () {
      final candidates = [
        _track('a', artist: 'A'),
        _track('b', artist: 'B'),
      ];
      final genres = {'a': 'Rock', 'b': 'R&B/Soul'};

      expect(_ids(rankMixTracks(candidates, genres, ['r&b'])), ['b', 'a']);
    });

    test('dedups candidates by sourceId keeping the first', () {
      final candidates = [
        _track('a', artist: 'First'),
        _track('a', artist: 'Second'),
        _track('b', artist: 'B'),
      ];

      final result = rankMixTracks(candidates, const {}, const []);

      expect(_ids(result), ['a', 'b']);
      expect(result.first.artist, 'First');
    });

    test('spreads artists before repeating one', () {
      final candidates = [
        _track('a1', artist: 'A'),
        _track('a2', artist: 'A'),
        _track('b1', artist: 'B'),
        _track('c1', artist: 'C'),
      ];

      expect(
        _ids(rankMixTracks(candidates, const {}, const [])),
        ['a1', 'b1', 'c1', 'a2'],
      );
    });

    test('keeps lower ranked candidates when artists run out', () {
      final candidates = [
        _track('a1', artist: 'A'),
        _track('a2', artist: 'A'),
        _track('a3', artist: 'A'),
        _track('b1', artist: 'B'),
      ];

      expect(
        _ids(rankMixTracks(candidates, const {}, const [])),
        ['a1', 'b1', 'a2', 'a3'],
      );
    });

    test('caps the mix at eight tracks', () {
      final candidates = [
        for (var i = 0; i < 10; i++) _track('t$i', artist: 'A$i'),
      ];

      expect(rankMixTracks(candidates, const {}, const []), hasLength(8));
    });

    test('keeps unmatched tracks to fill the mix', () {
      final candidates = [
        for (var i = 0; i < 5; i++) _track('t$i', artist: 'A$i'),
      ];
      final genres = {'t4': 'Jazz'};

      expect(
        _ids(rankMixTracks(candidates, genres, ['Jazz'])),
        ['t4', 't0', 't1', 't2', 't3'],
      );
    });

    test('returns every candidate when fewer than eight', () {
      final candidates = [
        _track('a', artist: 'A'),
        _track('b', artist: 'B'),
      ];

      expect(rankMixTracks(candidates, const {}, const []), hasLength(2));
    });
  });
}
