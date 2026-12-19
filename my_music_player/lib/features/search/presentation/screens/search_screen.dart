import 'package:cached_network_image/cached_network_image.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/providers/connectivity_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_sizes.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/artwork_url.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_artwork.dart';
import '../../../../shared/widgets/app_chrome_insets.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_section_header.dart';
import '../../../../shared/widgets/glass_filter_chip.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../../../browse/domain/entities/browse_models.dart';
import '../../../browse/presentation/widgets/browse_source_card.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../player/presentation/providers/player_controller.dart';
import '../../data/repositories/search_history_repository.dart';
import '../helpers/search_suggestions.dart';
import '../providers/search_provider.dart';

final searchSuggestionSeedsProvider =
    Provider.autoDispose<SearchSuggestionSeeds>((ref) {
  final stored = ref.watch(suggestionTracksProvider).valueOrNull ?? const [];
  final queue = ref.exists(playerControllerProvider)
      ? ref
          .watch(playerControllerProvider.select((state) => state.currentQueue))
      : const <Track>[];
  return SearchSuggestionSeeds(
    titles: [
      ...queue.map((track) => track.title),
      ...stored.map((track) => track.title)
    ],
    artists: [
      ...queue.map((track) => track.artist),
      ...stored.map((track) => track.artist)
    ],
  );
});

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 50) {
      // Top filter doesn't support pagination
      if (ref.read(searchFilterProvider) == 'top') return;

      // Reached bottom, increase limit
      final currentLimit = ref.read(searchLimitProvider);
      final searchResults = ref.read(searchResultsProvider);

      if (searchResults.isLoading) return;

      final tracks = searchResults.value ?? [];
      if (tracks.length >= currentLimit && currentLimit < 100) {
        ref.read(searchLimitProvider.notifier).state = currentLimit + 10;
      }
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(searchQueryProvider.notifier).state = '';
    setState(() {});
  }

  /// Runs a search from a user action.
  ///
  /// The history entry is written here, not in the results provider: a
  /// provider body also re-runs for paging and filter changes.
  void _runSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    ref.read(searchQueryProvider.notifier).state = trimmed;
    ref.read(searchHistoryRepositoryProvider).add(trimmed).then(
          (result) => _logHistoryFailure(result),
        );
  }

  /// Submits a suggestion: this is a search, so it may write history once.
  void _submitSuggestion(String value) {
    _searchController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _runSearch(value);
    // Reselecting the submitted query does not notify the provider listener.
    setState(() {});
  }

  /// Completes the draft with a suggestion without searching it.
  void _completeSuggestion(String value) {
    _searchController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _searchFocusNode.requestFocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(searchQueryProvider, (previous, next) {
      if (previous != next) {
        ref.read(searchLimitProvider.notifier).state = 20;
      }
      if (next.isEmpty && _searchController.text.isNotEmpty) {
        _searchController.clear();
      } else if (next.isNotEmpty && _searchController.text != next) {
        _searchController.text = next;
      }
      setState(() {});
    });

    ref.listen(searchFilterProvider, (previous, next) {
      if (previous != next) {
        ref.read(searchLimitProvider.notifier).state = 20;
      }
    });

    final searchState = ref.watch(searchStateProvider);
    final currentFilter = ref.watch(searchFilterProvider);
    final isOnline = ref.watch(connectivityProvider).value ?? true;
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);

    final filters = <(String, String)>[
      (l10n.searchFilterAll, 'top'),
      (l10n.searchFilterSongs, 'songs'),
      (l10n.searchFilterArtists, 'artists'),
      (l10n.searchFilterAlbums, 'albums'),
      (l10n.searchFilterPlaylists, 'playlists'),
    ];

    String headerLabel() {
      switch (currentFilter) {
        case 'top':
          return l10n.searchHeaderTop;
        case 'songs':
          return l10n.searchFilterSongs;
        case 'artists':
          return l10n.searchFilterArtists;
        case 'albums':
          return l10n.searchFilterAlbums;
        case 'playlists':
          return l10n.searchFilterPlaylists;
        default:
          return l10n.searchHeaderResults;
      }
    }

    String resultCountLabel(int count) {
      return switch (currentFilter) {
        'songs' => l10n.commonSongCount(count),
        'artists' => l10n.searchArtistsCount(count),
        'albums' => l10n.searchAlbumsCount(count),
        'playlists' => l10n.searchPlaylistsCount(count),
        _ => l10n.searchResultsCount(count),
      };
    }

    // The field is the draft; searchQueryProvider is what was submitted.
    // While the two differ, the draft owns the body so completions are not
    // hidden behind stale results.
    final submittedQuery = ref.watch(searchQueryProvider).trim();
    final draft = _searchController.text.trim();
    final showSuggestions = draft.isNotEmpty && draft != submittedQuery;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.space4,
                    AppSpacing.space3,
                    AppSpacing.space4,
                    AppSpacing.space2,
                  ),
                  child: _buildSearchField(isOnline, t, l10n),
                ),
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.space4,
                    ),
                    itemCount: filters.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: AppSpacing.space2),
                    itemBuilder: (context, index) {
                      final (label, value) = filters[index];
                      return GlassFilterChip(
                        key: ValueKey('search-filter-chip-$value'),
                        label: label,
                        selected: currentFilter == value,
                        semanticsLabel: l10n.searchFilterSemantics(label),
                        onSelected: () => ref
                            .read(searchFilterProvider.notifier)
                            .state = value,
                      );
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.space2),
                Expanded(
                  child: showSuggestions
                      ? _buildSuggestions(context, ref, t, l10n, isOnline)
                      : !isOnline
                          ? _buildOfflineState(l10n)
                          : switch (searchState) {
                              SearchIdle() => _buildIdleState(context, ref, t),
                              SearchLoading() =>
                                const ShimmerSection(itemCount: 6),
                              SearchEmpty(:final query) =>
                                _buildNoResultsState(query, l10n),
                              SearchError(:final error) =>
                                _buildErrorState(error, ref, l10n),
                              SearchData(
                                :final items,
                                :final isLoadingMore,
                              ) =>
                                ListView.builder(
                                  controller: _scrollController,
                                  padding: EdgeInsets.fromLTRB(
                                    AppSpacing.space4,
                                    AppSpacing.space2,
                                    AppSpacing.space4,
                                    AppChromeInsets.bottomOf(context),
                                  ),
                                  itemCount: items.length + 2,
                                  itemBuilder: (context, index) {
                                    if (index == 0) {
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: AppSpacing.space2,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                headerLabel().toUpperCase(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      letterSpacing: 1.1,
                                                      color: t.textSecondary,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(
                                              width: AppSpacing.space2,
                                            ),
                                            Flexible(
                                              child: Text(
                                                resultCountLabel(
                                                  items.length,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      color: t.textSecondary,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }
                                    if (index == items.length + 1) {
                                      return isLoadingMore
                                          ? const Padding(
                                              padding: EdgeInsets.all(
                                                AppSpacing.space4,
                                              ),
                                              child: Center(
                                                child:
                                                    CircularProgressIndicator(),
                                              ),
                                            )
                                          : const SizedBox.shrink();
                                    }
                                    final item = items[index - 1];
                                    final tile = _buildResultTile(
                                      item,
                                      currentFilter,
                                      context,
                                      t,
                                      ref,
                                    );
                                    // A result that fails to parse stays visible
                                    // as an honest fallback row instead of
                                    // silently vanishing from the counted list.
                                    return tile ??
                                        _buildUnparseableTile(context, t, l10n);
                                  },
                                ),
                            },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One result row, or null when the payload cannot be parsed.
  Widget? _buildResultTile(
    Object item,
    String filter,
    BuildContext context,
    AppColorTokens t,
    WidgetRef ref,
  ) {
    try {
      switch (filter) {
        case 'artists':
          if (item is Map<String, dynamic>) {
            return _buildArtistTile(ArtistItem.fromJson(item), context, t);
          }
        case 'albums':
          if (item is Map<String, dynamic>) {
            return _buildAlbumTile(AlbumItem.fromJson(item), context, t);
          }
        case 'playlists':
          if (item is Map<String, dynamic>) {
            return _buildPlaylistTile(PlaylistItem.fromJson(item), context, t);
          }
        case 'top':
          if (item is Map<String, dynamic> && item.containsKey('result_type')) {
            final type = item['result_type'];
            if (type == 'artist') {
              return _buildArtistTile(ArtistItem.fromJson(item), context, t);
            } else if (type == 'album') {
              return _buildAlbumTile(AlbumItem.fromJson(item), context, t);
            } else if (type == 'playlist') {
              return _buildPlaylistTile(
                  PlaylistItem.fromJson(item), context, t);
            }
            return _buildTrackTile(Track.fromJson(item), context, t, ref);
          }
        default:
          if (item is Track) {
            return _buildTrackTile(item, context, t, ref);
          }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Honest placeholder for a result the API returned but we cannot parse.
  Widget _buildUnparseableTile(
    BuildContext context,
    AppColorTokens t,
    AppLocalizations l10n,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.space2),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: t.textMuted),
          const SizedBox(width: AppSpacing.space3),
          Expanded(
            child: Text(
              l10n.searchResultUnavailable,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: t.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineState(AppLocalizations l10n) {
    return AppStatePanel(
      variant: AppStateVariant.offline,
      title: l10n.searchOfflineTitle,
      message: l10n.searchOfflineMessage,
    );
  }

  Widget _buildErrorState(
    Object? error,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    return AppErrorState(
      error: l10n.searchError,
      cause: error,
      onRetry: () => ref.invalidate(searchResultsProvider),
    );
  }

  Widget _buildNoResultsState(String query, AppLocalizations l10n) {
    return AppStatePanel(
      variant: AppStateVariant.empty,
      icon: Icons.search_off_rounded,
      title: l10n.searchNoResultsTitle,
      message: l10n.searchNoResultsMessage(query),
      actionLabel: l10n.searchClear,
      onAction: _clearSearch,
    );
  }

  Widget _buildIdleState(
      BuildContext context, WidgetRef ref, AppColorTokens t) {
    final l10n = AppLocalizations.of(context);
    final historyAsync = ref.watch(searchHistoryProvider);
    // With the keyboard up the viewport shrinks and the big empty panel
    // would only show as a clipped slice covering the screen. Hide it
    // while typing; the browse section below moves into view instead.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return historyAsync.when(
      data: (history) {
        if (history.isEmpty) {
          return SingleChildScrollView(
            padding: EdgeInsets.only(
              bottom: AppChromeInsets.bottomOf(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!keyboardOpen) ...[
                  AppStatePanel(
                    variant: AppStateVariant.empty,
                    icon: Icons.search_rounded,
                    title: l10n.searchIdleTitle,
                    message: l10n.searchIdleMessage,
                  ),
                  const SizedBox(height: AppSpacing.space8),
                ] else
                  const SizedBox(height: AppSpacing.space4),
                _buildBrowseSection(context, t),
              ],
            ),
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: AppChromeInsets.bottomOf(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSectionHeader(
                title: l10n.searchRecentTitle,
                actionLabel: l10n.searchClearHistory,
                onAction: () => ref
                    .read(searchHistoryRepositoryProvider)
                    .clear()
                    .then((result) => _logHistoryFailure(result)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.space4,
                ),
                child: Wrap(
                  spacing: AppSpacing.space2,
                  runSpacing: AppSpacing.space2,
                  children: history.map((item) {
                    return _buildRecentChip(
                      query: item.query,
                      id: item.id,
                      ref: ref,
                      tokens: t,
                      l10n: l10n,
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: AppSpacing.space5),
              _buildBrowseSection(context, t),
            ],
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  /// Up to six local completions for the current draft.
  ///
  /// Everything here is already on the device: history rows and the tracks
  /// the player knows. Nothing is requested, so there is no response to go
  /// stale or arrive out of order.
  Widget _buildSuggestions(
    BuildContext context,
    WidgetRef ref,
    AppColorTokens t,
    AppLocalizations l10n,
    bool isOnline,
  ) {
    final history = ref.watch(searchHistoryProvider).valueOrNull ?? const [];
    final seeds = ref.watch(searchSuggestionSeedsProvider);
    final suggestions = buildSearchSuggestions(
      query: _searchController.text,
      history: history.map((item) => item.query),
      titles: seeds.titles,
      artists: seeds.artists,
    );
    if (suggestions.isEmpty) {
      return isOnline
          ? _buildIdleState(context, ref, t)
          : _buildOfflineState(l10n);
    }

    return ListView.builder(
      key: const ValueKey('search-suggestions'),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.space4,
        0,
        AppSpacing.space4,
        AppChromeInsets.bottomOf(context),
      ),
      itemCount: suggestions.length,
      itemBuilder: (context, index) {
        return _buildSuggestionRow(suggestions[index], t, l10n, isOnline);
      },
    );
  }

  Widget _buildSuggestionRow(
    SearchSuggestion suggestion,
    AppColorTokens t,
    AppLocalizations l10n,
    bool isOnline,
  ) {
    final icon = switch (suggestion.source) {
      SearchSuggestionSource.history => Icons.history_rounded,
      SearchSuggestionSource.trackTitle => Icons.music_note_rounded,
      SearchSuggestionSource.artist => Icons.person_outline_rounded,
    };
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        key: ValueKey('search-suggestion-${suggestion.value}'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => isOnline
            ? _submitSuggestion(suggestion.value)
            : _completeSuggestion(suggestion.value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Icon(icon, size: 18, color: t.textSecondary),
              const SizedBox(width: AppSpacing.space3),
              Expanded(
                child: Text(
                  suggestion.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: t.textPrimary,
                      ),
                ),
              ),
              IconButton(
                key: ValueKey('search-suggestion-complete-${suggestion.value}'),
                tooltip: l10n.searchCompleteQuery(suggestion.value),
                icon: Icon(
                  Icons.north_west_rounded,
                  size: 18,
                  color: t.textSecondary,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                onPressed: () => _completeSuggestion(suggestion.value),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBrowseSection(BuildContext context, AppColorTokens t) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.searchBrowseBySource,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: AppSpacing.space3),
          BrowseSourceCard(
            key: const ValueKey('search-browse-entry'),
            glassQuality: GlassQuality.frosted,
            icon: Icons.travel_explore_rounded,
            title: l10n.searchBrowseSources,
            subtitle: l10n.searchBrowseSourcesSubtitle,
            semanticLabel: l10n.searchBrowseBySource,
            onTap: () => context.push('/browse'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(
    bool isOnline,
    AppColorTokens t,
    AppLocalizations l10n,
  ) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 47),
            child: GlassSurface.card(
              key: const Key('search-field-glass'),
              quality: GlassQuality.blurred,
              showBorder: false,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: TextField(
                focusNode: _searchFocusNode,
                controller: _searchController,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: t.textPrimary,
                    ),
                decoration: InputDecoration(
                  hintText: isOnline ? l10n.searchHint : l10n.searchHintOffline,
                  hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: t.textMuted,
                      ),
                  filled: false,
                  isDense: true,
                  prefixIconConstraints: const BoxConstraints(minWidth: 40),
                  prefixIcon: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 8),
                    child: Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: t.textSecondary,
                    ),
                  ),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : const SizedBox(width: 48),
                  suffixIconConstraints: const BoxConstraints(minWidth: 48),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    borderSide: const BorderSide(color: Colors.transparent),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    borderSide: BorderSide(
                      color: AppGlass.of(context).card.border,
                    ),
                  ),
                  // One focus ring, painted inside the field: a 2px
                  // textSecondary side. `focusedBorder` alone is only 2.2:1
                  // (DESIGN §2.5), while textSecondary is 8.3:1 dark / 5.7:1
                  // light. enabledBorder is transparent, so this ring is the
                  // only line over the glass card border.
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    borderSide: BorderSide(
                      color: t.textSecondary,
                      width: 2,
                    ),
                  ),
                  disabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    borderSide: BorderSide(
                      color: AppGlass.of(context).card.border,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.space4,
                    vertical: AppSpacing.space3,
                  ),
                ),
                onChanged: (value) {
                  if (value.isEmpty) {
                    _clearSearch();
                  } else {
                    setState(() {});
                  }
                },
                onSubmitted: (value) {
                  // Whitespace is not a query: clear it so the hint and the
                  // clear button agree with what a submit would search.
                  if (value.trim().isEmpty) {
                    _clearSearch();
                    return;
                  }
                  if (isOnline) {
                    _runSearch(value);
                  }
                },
              ),
            ),
          ),
          if (_searchController.text.isNotEmpty)
            Positioned(
              right: 0,
              child: Semantics(
                container: true,
                button: true,
                label: l10n.searchClear,
                child: ExcludeSemantics(
                  child: IconButton(
                    tooltip: l10n.searchClear,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: t.textSecondary,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    onPressed: _clearSearch,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRecentChip({
    required String query,
    required int id,
    required WidgetRef ref,
    required AppColorTokens tokens,
    required AppLocalizations l10n,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: GlassSurface.card(
        key: ValueKey('search-recent-glass-$id'),
        quality: GlassQuality.frosted,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          clipBehavior: Clip.antiAlias,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Semantics(
                  button: true,
                  label: l10n.searchRecentQuerySemantics(query),
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () =>
                        ref.read(searchQueryProvider.notifier).state = query,
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          left: AppSpacing.space3,
                          right: AppSpacing.space2,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          widthFactor: 1,
                          child: Text(
                            query,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: tokens.textPrimary),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Semantics(
                container: true,
                button: true,
                label: l10n.searchRemoveRecentSemantics(query),
                child: ExcludeSemantics(
                  child: IconButton(
                    tooltip: l10n.searchRemoveRecentSemantics(query),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: tokens.textSecondary,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    onPressed: () => ref
                        .read(searchHistoryRepositoryProvider)
                        .delete(id)
                        .then((result) => _logHistoryFailure(result)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildArtistTile(
      ArtistItem artist, BuildContext context, AppColorTokens t) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      container: true,
      button: true,
      label: l10n.searchSemanticsArtist(artist.name),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.space2),
        child: GlassSurface.card(
          key: ValueKey('search-artist-glass-${artist.browseId}'),
          quality: GlassQuality.frosted,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              onTap: () {
                context.push('/artist/${artist.browseId}');
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.space2,
                    vertical: AppSpacing.space2,
                  ),
                  child: Row(
                    children: [
                      ClipOval(
                        child: Container(
                          width: 48,
                          height: 48,
                          color: t.raised,
                          child: artist.thumbnailUrl != null
                              ? CachedNetworkImage(
                                  imageUrl: artist.thumbnailUrl!,
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  memCacheWidth: artworkPixelWidth(
                                    48,
                                    MediaQuery.devicePixelRatioOf(context),
                                  ),
                                  errorWidget: (_, __, ___) => Icon(
                                    Icons.person_rounded,
                                    color: t.textSecondary,
                                  ),
                                )
                              : Icon(
                                  Icons.person_rounded,
                                  color: t.textSecondary,
                                ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.space3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              artist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: t.textPrimary,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              artist.subscribers == null
                                  ? l10n.commonArtist
                                  : '${l10n.commonArtist} • '
                                      '${artist.subscribers}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: t.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlbumTile(
      AlbumItem album, BuildContext context, AppColorTokens t) {
    final l10n = AppLocalizations.of(context);
    final artist = album.artist == null || album.artist!.isEmpty
        ? l10n.browseUnknownArtist
        : album.artist!;
    return Semantics(
      container: true,
      button: true,
      label: l10n.searchSemanticsAlbum(album.title, artist),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.space2),
        child: GlassSurface.card(
          key: ValueKey('search-album-glass-${album.browseId}'),
          quality: GlassQuality.frosted,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              onTap: () {
                context.push('/album/${album.browseId}');
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.space2,
                    vertical: AppSpacing.space2,
                  ),
                  child: Row(
                    children: [
                      AppArtwork(
                        imageUrl: album.thumbnailUrl,
                        size: 48,
                        radius: AppRadius.md,
                      ),
                      const SizedBox(width: AppSpacing.space3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              album.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                l10n.commonAlbum,
                                artist,
                                if (album.year != null &&
                                    album.year!.isNotEmpty)
                                  album.year!,
                              ].join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: t.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistTile(
      PlaylistItem playlist, BuildContext context, AppColorTokens t) {
    final l10n = AppLocalizations.of(context);
    final author = playlist.author ?? l10n.commonUnknown;
    return Semantics(
      container: true,
      button: true,
      label: l10n.searchSemanticsPlaylist(playlist.title, author),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.space2),
        child: GlassSurface.card(
          key: ValueKey('search-playlist-glass-${playlist.browseId}'),
          quality: GlassQuality.frosted,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              onTap: () {
                context.push('/playlist/${playlist.browseId}');
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.space2,
                    vertical: AppSpacing.space2,
                  ),
                  child: Row(
                    children: [
                      AppArtwork(
                        imageUrl: playlist.thumbnailUrl,
                        size: 48,
                        radius: AppRadius.md,
                      ),
                      const SizedBox(width: AppSpacing.space3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              playlist.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${l10n.commonPlaylist} • $author • '
                              '${playlist.itemCount ?? '0'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: t.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTrackTile(
    Track track,
    BuildContext context,
    AppColorTokens t,
    WidgetRef ref,
  ) {
    return Consumer(
      builder: (context, ref, child) {
        final l10n = AppLocalizations.of(context);
        final playerState = ref.watch(playerControllerProvider);
        final isPlaying = playerState.currentTrack?.sourceId == track.sourceId;

        return Semantics(
          container: true,
          button: true,
          label: l10n.searchSemanticsTrack(track.title, track.artist),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.space2),
            child: GlassSurface.card(
              key: ValueKey('search-track-glass-${track.sourceId}'),
              quality: GlassQuality.frosted,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  onTap: () {
                    ref
                        .read(playerControllerProvider.notifier)
                        .playTrack(track, queue: [track]);
                  },
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: AppSizes.trackRowHeight,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.space2,
                      vertical: AppSpacing.space2,
                    ),
                    decoration: BoxDecoration(
                      color: isPlaying ? t.raised : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Row(
                      children: [
                        AppArtwork(
                          localPath: track.localThumbnailPath,
                          imageUrl: track.thumbnailUrl,
                          size: 48,
                          radius: AppRadius.md,
                        ),
                        const SizedBox(width: AppSpacing.space3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                  if (track.isCached) ...[
                                    const SizedBox(width: AppSpacing.space1),
                                    Icon(
                                      Icons.offline_pin,
                                      size: 16,
                                      color: t.textSecondary,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: t.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.space2),
                        if (isPlaying)
                          Icon(
                            Icons.graphic_eq_rounded,
                            size: 18,
                            color: t.textPrimary,
                          )
                        else
                          Text(
                            formatTrackDuration(track.durationMs),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: t.textSecondary),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// History writes are fire-and-forget: a database failure is logged, never
/// thrown into the widget tree.
void _logHistoryFailure(Either<Failure, void> result) {
  result.fold(
    (failure) => appLogger.d('Search history write failed: ${failure.message}'),
    (_) {},
  );
}
