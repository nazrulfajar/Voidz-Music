import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_service.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../data/models/search_history_model.dart';
import '../../data/repositories/search_history_repository.dart';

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

  /// Either [Track]s or the raw artist/album/playlist maps returned by the
  /// API; the screen narrows each item with `is` checks.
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
  return ref.watch(searchHistoryRepositoryProvider).watch();
});

final searchHistoryControllerProvider = Provider.autoDispose((ref) {
  return SearchHistoryController(ref.watch(searchHistoryRepositoryProvider));
});

/// Thin presentation facade over [SearchHistoryRepository].
class SearchHistoryController {
  final SearchHistoryRepository _repository;
  SearchHistoryController(this._repository);

  Future<void> addHistory(String query) => _repository.add(query);

  Future<void> deleteHistory(int id) => _repository.delete(id);

  Future<void> clearHistory() => _repository.clear();
}
