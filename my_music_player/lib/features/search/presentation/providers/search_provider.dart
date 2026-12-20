import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../../../core/network/api_service.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../di/search_providers.dart';
import '../../domain/entities/search_history_entry.dart';
import '../../domain/repositories/search_history_repository.dart';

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
    final previous = results.value;
    if (limit > 20 && previous != null && previous.isNotEmpty) {
      return SearchData(previous, isLoadingMore: true);
    }
    return const SearchLoading();
  }
  if (results.hasError) {
    return SearchError(query: query, error: results.error!);
  }

  final items = results.value ?? const <Object>[];
  if (items.isEmpty) {
    return SearchEmpty(query: query);
  }
  return SearchData(items);
});

final searchHistoryProvider =
    StreamProvider.autoDispose<List<SearchHistoryEntry>>((ref) {
  return ref
      .watch(searchHistoryRepositoryProvider)
      .watch()
      .map((either) => either.orThrow());
});

/// Fire-and-forget history writes for user actions (submit, chip remove,
/// clear-all). A database failure is logged, never thrown into the widget
/// tree; cancellation still propagates untouched from the repository guard.
class SearchHistoryActions {
  SearchHistoryActions(this._repository);

  final SearchHistoryRepository _repository;

  Future<void> add(String query) => _run(() => _repository.add(query));

  Future<void> delete(int id) => _run(() => _repository.delete(id));

  Future<void> clear() => _run(_repository.clear);

  Future<void> _run(Future<Either<Failure, void>> Function() action) async {
    final result = await action();
    result.fold(
      (failure) =>
          appLogger.d('Search history write failed: ${failure.message}'),
      (_) {},
    );
  }
}

final searchHistoryActionsProvider = Provider<SearchHistoryActions>((ref) {
  return SearchHistoryActions(ref.watch(searchHistoryRepositoryProvider));
});
