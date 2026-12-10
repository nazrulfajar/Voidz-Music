import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../../../core/network/api_service.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../data/models/search_history_model.dart';
import '../../di/search_providers.dart';

final searchQueryProvider = StateProvider<String>((ref) => '');
final searchFilterProvider = StateProvider<String>((ref) => 'top');

final searchLimitProvider = StateProvider<int>((ref) => 20);

/// One explicit search state. The screen maps each variant to exactly one
/// surface, so idle, loading, empty, error, and data cannot be confused.
sealed class SearchState {
  const SearchState();
}

final class SearchIdle extends SearchState {
  const SearchIdle();
}

final class SearchLoading extends SearchState {
  const SearchLoading();
}

final class SearchEmpty extends SearchState {
  const SearchEmpty({required this.query});

  final String query;
}

final class SearchError extends SearchState {
  const SearchError({required this.query, required this.error});

  final String query;
  final Object error;
}

final class SearchData extends SearchState {
  const SearchData(this.items, {this.isLoadingMore = false});

  /// Either [Track]s (songs filter) or typed browse search results; the
  /// screen narrows each item by type.
  final List<Object> items;

  /// True while the current result set is loading an extra page.
  final bool isLoadingMore;
}

final searchResultsProvider =
    FutureProvider.autoDispose<List<Object>>((ref) async {
  final query = ref.watch(searchQueryProvider).trim();
  final filter = ref.watch(searchFilterProvider);
  final limit = ref.watch(searchLimitProvider);

  if (query.isEmpty) {
    return const <Object>[];
  }

  final apiService = ref.read(apiServiceProvider);
  if (filter == 'songs') {
    final results = await apiService.search(query, limit: limit);
    return results.map(Track.fromSearchResult).toList();
  }
  return apiService.searchArtistsOrAlbums(query, filter, limit: limit);
});

final searchStateProvider = Provider.autoDispose<SearchState>((ref) {
  final query = ref.watch(searchQueryProvider).trim();
  if (query.isEmpty) {
    return const SearchIdle();
  }

  final results = ref.watch(searchResultsProvider);
  final limit = ref.watch(searchLimitProvider);
  if (results.isLoading) {
    final previous = results.valueOrNull;
    if (limit > 20 && previous != null && previous.isNotEmpty) {
      return SearchData(previous, isLoadingMore: true);
    }
    return const SearchLoading();
  }
  if (results.hasError) {
    return SearchError(query: query, error: results.error!);
  }

  final items = results.valueOrNull ?? const <Object>[];
  if (items.isEmpty) {
    return SearchEmpty(query: query);
  }
  return SearchData(items);
});

final searchHistoryProvider =
    StreamProvider.autoDispose<List<SearchHistoryModel>>((ref) {
  // shortcut: temporary model adapter until fixtures migrate in wave 2;
  // typed failures/cancellation pass through [Either.orThrow] unchanged.
  return ref.watch(searchHistoryRepositoryProvider).watch().map(
        (either) => either
            .orThrow()
            .map(
              (entry) => SearchHistoryModel()
                ..id = entry.id
                ..query = entry.query
                ..timestamp = entry.timestamp,
            )
            .toList(),
      );
});
