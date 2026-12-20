import '../../../shared/domain/entities/track.dart';

/// Days of listening history that feed the genre profile.
const Duration _profileWindow = Duration(days: 30);

/// Plays inside this window weigh [_recentWeight] instead of [_olderWeight].
const Duration _recentWindow = Duration(days: 7);
const int _recentWeight = 2;
const int _olderWeight = 1;

/// Most tracks a mix returns.
const int _maxMixTracks = 8;

/// Spelling variants folded onto one display name.
const Map<String, String> _genreAliases = {
  'r&b': 'R&B',
  'r and b': 'R&B',
  'rnb': 'R&B',
  'rhythm and blues': 'R&B',
  'hip hop': 'Hip-Hop',
  'hiphop': 'Hip-Hop',
  'edm': 'Electronic',
  'electronica': 'Electronic',
  'kpop': 'K-Pop',
  'jpop': 'J-Pop',
};

/// Catalog values that mean "no genre".
const Set<String> _unknownGenres = {
  'unknown',
  '<unknown>',
  'n/a',
  'none',
  'null',
  '-',
};

/// Orders the genres a listener favors, strongest first.
///
/// Only plays in the 30 days ending at [now] count, and plays from the last
/// seven days weigh double. A track counts at most once per local calendar
/// day. [genres] maps a track's source id to its catalog genre, which may
/// hold several genres separated by `;` or `/`. Blank, placeholder and
/// uncatalogued genres are ignored, alias spellings are folded together, and
/// ties are broken alphabetically so the result is deterministic.
List<String> preferredGenres(
  List<({String sourceId, DateTime playedAt})> plays,
  Map<String, String> genres,
  DateTime now,
) {
  final cutoff = now.subtract(_profileWindow);
  final recentCutoff = now.subtract(_recentWindow);

  final inWindow = plays
      .where(
        (play) =>
            !play.playedAt.isBefore(cutoff) && !play.playedAt.isAfter(now),
      )
      .toList()
    ..sort((a, b) {
      final byTime = a.playedAt.compareTo(b.playedAt);
      return byTime != 0 ? byTime : a.sourceId.compareTo(b.sourceId);
    });

  final seenTrackDays = <String>{};
  final scores = <String, double>{};
  for (final play in inWindow) {
    final local = play.playedAt.toLocal();
    final dayKey = '${play.sourceId}|${local.year}-${local.month}-${local.day}';
    if (!seenTrackDays.add(dayKey)) continue;

    final tokens = _genreTokens(genres[play.sourceId]);
    if (tokens.isEmpty) continue;

    final weight =
        (play.playedAt.isBefore(recentCutoff) ? _olderWeight : _recentWeight) /
            tokens.length;
    for (final token in tokens) {
      scores.update(token, (score) => score + weight, ifAbsent: () => weight);
    }
  }

  final ranked = scores.keys.toList()
    ..sort((a, b) {
      final byScore = scores[b]!.compareTo(scores[a]!);
      if (byScore != 0) return byScore;
      final byName = a.toLowerCase().compareTo(b.toLowerCase());
      return byName != 0 ? byName : a.compareTo(b);
    });
  return ranked;
}

/// Ranks [candidates] into a mix of at most eight tracks.
///
/// Genre matches come first, in the order of [preferences]. Duplicates by
/// source id keep their first occurrence. One track per artist is taken
/// before any artist repeats, then lower ranked tracks fill the remaining
/// slots, so a short artist list never shrinks the mix.
List<Track> rankMixTracks(
  List<Track> candidates,
  Map<String, String> genres,
  List<String> preferences,
) {
  final preferenceRank = <String, int>{};
  for (var index = 0; index < preferences.length; index++) {
    for (final token in _genreTokens(preferences[index])) {
      preferenceRank.putIfAbsent(token, () => index);
    }
  }

  final seenIds = <String>{};
  final ranked = <({Track track, int match, int order})>[];
  for (final candidate in candidates) {
    if (!seenIds.add(candidate.sourceId)) continue;
    var match = preferences.length;
    for (final token in _genreTokens(genres[candidate.sourceId])) {
      final rank = preferenceRank[token];
      if (rank != null && rank < match) match = rank;
    }
    ranked.add((track: candidate, match: match, order: ranked.length));
  }

  ranked.sort((a, b) {
    final byMatch = a.match.compareTo(b.match);
    return byMatch != 0 ? byMatch : a.order.compareTo(b.order);
  });

  final picked = <String>{};
  final artists = <String>{};
  final mix = <Track>[];
  for (final entry in ranked) {
    if (mix.length == _maxMixTracks) break;
    if (artists.add(_artistKey(entry.track))) {
      picked.add(entry.track.sourceId);
      mix.add(entry.track);
    }
  }
  for (final entry in ranked) {
    if (mix.length == _maxMixTracks) break;
    if (picked.add(entry.track.sourceId)) mix.add(entry.track);
  }
  return mix;
}

/// Canonical genre tokens for a raw catalog value.
List<String> _genreTokens(String? raw) {
  if (raw == null || _unknownGenres.contains(raw.trim().toLowerCase())) {
    return const [];
  }
  final tokens = <String>[];
  for (final part in raw.split(RegExp(r'[;/]'))) {
    final token = _canonicalGenre(part);
    if (token != null && !tokens.contains(token)) tokens.add(token);
  }
  return tokens;
}

/// Folds one genre spelling onto its display name, or null for a placeholder.
String? _canonicalGenre(String raw) {
  final collapsed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (collapsed.isEmpty) return null;
  final lower = collapsed.toLowerCase();
  if (_unknownGenres.contains(lower)) return null;
  return _genreAliases[lower] ?? _titleCase(lower);
}

/// `hip-hop` -> `Hip-Hop`; the alias table covers forms like `R&B`.
String _titleCase(String value) => value.replaceAllMapped(
      RegExp(r'(^|[\s-])([a-z])'),
      (match) => '${match[1]}${match[2]!.toUpperCase()}',
    );

String _artistKey(Track track) {
  final artist = track.artist.trim().toLowerCase();
  return artist.isEmpty ? 'unknown artist' : artist;
}
