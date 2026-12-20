import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/isar_provider.dart';
import '../data/repositories/search_history_repository_impl.dart';
import '../domain/repositories/search_history_repository.dart';

/// Dependency-injection surface for the search feature.
final searchHistoryRepositoryProvider =
    Provider<SearchHistoryRepository>((ref) {
  return SearchHistoryRepositoryImpl(ref.watch(isarProvider));
});

/// Load at most 500 tracks once per typing session.
final suggestionTracksProvider = FutureProvider.autoDispose((ref) {
  return readSuggestionTracks(ref.watch(isarProvider));
});
