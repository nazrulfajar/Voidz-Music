/// Local autocomplete suggestions for the search field.
///
/// Pure Dart so it can run on every keystroke: the screen feeds it history
/// queries plus the track titles and artist names it already has, and it
/// never touches the network.
enum SearchSuggestionSource { history, trackTitle, artist }

/// One completion offered while the user is still typing a draft.
class SearchSuggestion {
  const SearchSuggestion({required this.value, required this.source});

  /// Text inserted into the field, and the query submitted when tapped.
  final String value;

  /// Where the suggestion came from.
  final SearchSuggestionSource source;
}

/// Track titles and artist names already known locally.
class SearchSuggestionSeeds {
  const SearchSuggestionSeeds({
    this.titles = const <String>[],
    this.artists = const <String>[],
  });

  final List<String> titles;
  final List<String> artists;
}

/// At most [limit] suggestions for [query], best match first.
///
/// Matching ignores case and surrounding whitespace. Prefix matches rank
/// before matches inside a word, then sources keep their order: history,
/// track titles, artist names. The same text is only suggested once, and an
/// exact copy of the draft is dropped because it would complete nothing.
List<SearchSuggestion> buildSearchSuggestions({
  required String query,
  Iterable<String> history = const <String>[],
  Iterable<String> titles = const <String>[],
  Iterable<String> artists = const <String>[],
  int limit = 6,
}) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty || limit <= 0) {
    return const <SearchSuggestion>[];
  }

  final seen = <String>{};
  final matches = <_SuggestionMatch>[];

  void collect(Iterable<String> values, SearchSuggestionSource source) {
    for (final raw in values) {
      final value = raw.trim();
      if (value.isEmpty) continue;
      final key = value.toLowerCase();
      if (key == normalized || !seen.add(key)) continue;
      final index = key.indexOf(normalized);
      if (index < 0) continue;
      matches.add(
        _SuggestionMatch(
          suggestion: SearchSuggestion(value: value, source: source),
          isPrefix: index == 0,
          order: matches.length,
        ),
      );
    }
  }

  collect(history, SearchSuggestionSource.history);
  collect(titles, SearchSuggestionSource.trackTitle);
  collect(artists, SearchSuggestionSource.artist);

  matches.sort((a, b) {
    if (a.isPrefix != b.isPrefix) return a.isPrefix ? -1 : 1;
    return a.order.compareTo(b.order);
  });

  return <SearchSuggestion>[
    for (final match in matches.take(limit)) match.suggestion,
  ];
}

class _SuggestionMatch {
  const _SuggestionMatch({
    required this.suggestion,
    required this.isPrefix,
    required this.order,
  });

  final SearchSuggestion suggestion;
  final bool isPrefix;
  final int order;
}
