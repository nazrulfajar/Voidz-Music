import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_list_tile.dart';
import '../../../../shared/widgets/app_track_options_menu.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/providers/add_to_playlist_provider.dart';
import '../../../../shared/providers/track_repository_provider.dart';
import '../../../../shared/domain/entities/track.dart';
import '../providers/player_controller.dart';

class QueueView extends ConsumerWidget {
  const QueueView({super.key});

  /// Anchor for [CustomScrollView.center]: the active track section.
  static const Key _centerKey = Key('queue-center');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Ponytail: hanya rebuild saat queue/index berubah, tidak saat
    // position/duration (lag local)
    final queue =
        ref.watch(playerControllerProvider.select((s) => s.currentQueue));
    final currentIndex =
        ref.watch(playerControllerProvider.select((s) => s.currentIndex));
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);

    if (queue.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              0,
            ),
            child: _QueueHeader(
              count: 0,
              total: Duration.zero,
              onClear: null,
            ),
          ),
          Expanded(
            child: AppEmptyState(
              icon: Icons.queue_music_rounded,
              title: l10n.queueEmpty,
            ),
          ),
        ],
      );
    }

    final hasCurrent = currentIndex >= 0 && currentIndex < queue.length;
    final current = hasCurrent ? queue[currentIndex] : null;
    // Play-order prefix, not a played-history log: PlayQueue keeps no history
    // identity, so entries jumped over still sit before the current one
    // (TASK-058 B2). It is limited to the active queue, never global history.
    final previous =
        hasCurrent ? queue.sublist(0, currentIndex) : const <Track>[];
    final upNextStart = hasCurrent ? currentIndex + 1 : 0;
    final upNext = queue.sublist(upNextStart);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            0,
          ),
          child: _QueueHeader(
            count: queue.length,
            total: queue.fold<Duration>(
              Duration.zero,
              (sum, track) => sum + Duration(milliseconds: track.durationMs),
            ),
            onClear: current != null && upNext.isNotEmpty
                ? () => _confirmClearUpNext(context, ref)
                : null,
          ),
        ),
        Expanded(
          child: CustomScrollView(
            // The active track is the anchor: history sits at negative
            // offsets and is built only when the user scrolls up.
            center: hasCurrent ? _centerKey : null,
            // No off-screen prefetch, so a long history costs nothing until
            // it is revealed.
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              if (hasCurrent && previous.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _previousEntry(
                        context,
                        l10n,
                        previous,
                        index,
                      ),
                      childCount: previous.length + 1,
                    ),
                  ),
                ),
              SliverPadding(
                key: hasCurrent ? _centerKey : null,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                  0,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (current != null) ...[
                      _nowPlayingSectionLabel(context, l10n),
                      const SizedBox(height: AppSpacing.sm),
                      _NowPlayingRow(
                        track: current,
                        queueIndex: currentIndex,
                      ),
                    ],
                    if (upNext.isNotEmpty) ...[
                      if (current != null)
                        const SizedBox(height: AppSpacing.lg),
                      Row(
                        children: [
                          Expanded(
                            child: _sectionLabel(context, l10n.queueUpNext),
                          ),
                          Text(
                            l10n.commonSongCount(upNext.length),
                            style: theme.textTheme.labelMedium,
                          ),
                        ],
                      ),
                    ],
                  ]),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                ),
                sliver: SliverReorderableList(
                  itemCount: upNext.length,
                  onReorderItem: (oldIndex, newIndex) {
                    ref.read(playerControllerProvider.notifier).reorderQueue(
                          upNextStart + oldIndex,
                          upNextStart + newIndex,
                        );
                  },
                  itemBuilder: (context, index) {
                    final queueIndex = upNextStart + index;
                    return Dismissible(
                      key: ValueKey(
                        '${upNext[index].sourceId}_$queueIndex',
                      ),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(
                          right: AppSpacing.lg,
                        ),
                        color: t.raised,
                        child: Icon(Icons.delete, color: t.textPrimary),
                      ),
                      confirmDismiss: (direction) async {
                        final confirmed = await _showQueueConfirmDialog(
                          context,
                          l10n.queueClearBody(1),
                        );
                        return confirmed == true;
                      },
                      onDismissed: (_) {
                        ref
                            .read(playerControllerProvider.notifier)
                            .removeFromQueue(queueIndex);
                      },
                      child: _UpNextRow(
                        track: upNext[index],
                        queueIndex: queueIndex,
                        localIndex: index,
                      ),
                    );
                  },
                ),
              ),
              if (upNext.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xl,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: Text(
                      l10n.queueDragHint,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// One child of the history sliver.
  ///
  /// Slivers before [CustomScrollView.center] grow upwards, so child 0 is
  /// the entry closest to the active track and the section label is last.
  Widget _previousEntry(
    BuildContext context,
    AppLocalizations l10n,
    List<Track> previous,
    int index,
  ) {
    if (index == previous.length) {
      return Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.sm,
          bottom: AppSpacing.xs,
        ),
        child: KeyedSubtree(
          key: const Key('queue-previously-played-label'),
          child: _sectionLabel(context, l10n.queuePreviouslyPlayed),
        ),
      );
    }
    final queueIndex = previous.length - 1 - index;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: _PreviouslyPlayedRow(
        track: previous[queueIndex],
        queueIndex: queueIndex,
      ),
    );
  }

  Future<void> _confirmClearUpNext(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final state = ref.read(playerControllerProvider);
    final currentIndex = state.currentIndex;
    if (currentIndex < 0 || currentIndex >= state.currentQueue.length - 1) {
      return;
    }
    final upNext = state.currentQueue.sublist(currentIndex + 1);
    final l10n = AppLocalizations.of(context);
    final count = upNext.length;
    final confirmed = await _showQueueConfirmDialog(
      context,
      l10n.queueClearBody(count),
    );

    if (confirmed != true || !context.mounted) return;

    final live = ref.read(playerControllerProvider);
    if (live.currentIndex != currentIndex) return;
    final snapshot = List<Track>.of(upNext);
    final controller = ref.read(playerControllerProvider.notifier);
    final length = live.currentQueue.length;
    for (var index = length - 1; index > currentIndex; index--) {
      await controller.removeFromQueue(index);
    }

    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.queueCleared(count)),
        action: SnackBarAction(
          label: l10n.queueUndo,
          onPressed: () {
            // Re-appends the exact up-next snapshot. Playback is untouched:
            // no play/seek/restart path runs when the queue is non-empty.
            controller.addAllToQueue(snapshot);
          },
        ),
      ),
    );
  }

  /// Shared confirmation for destructive queue actions (clear up-next and
  /// swipe-to-remove), so both ask with the same localized copy and tokens.
  Future<bool?> _showQueueConfirmDialog(BuildContext context, String body) {
    final tokens = AppColors.of(context);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.raised,
        title: Text(
          l10n.queueClearTitle,
          style:
              theme.textTheme.titleMedium?.copyWith(color: tokens.textPrimary),
        ),
        content: Text(
          body,
          style:
              theme.textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              l10n.commonCancelAction,
              style: TextStyle(color: tokens.textSecondary),
            ),
          ),
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: Text(
              l10n.queueClear,
              style: TextStyle(color: tokens.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Text(
      text,
      style:
          Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 1.1),
    );
  }

  /// Icon + label so "now playing" is never conveyed by colour alone.
  Widget _nowPlayingSectionLabel(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Icon(
            Icons.equalizer,
            size: 14,
            color: Theme.of(context).textTheme.labelSmall?.color,
          ),
        ),
        const SizedBox(width: AppSpacing.xxs),
        _sectionLabel(context, l10n.queueNowPlaying),
      ],
    );
  }

  static String _formatTotal(
    AppLocalizations l10n,
    Duration total,
  ) {
    final hours = total.inHours;
    final minutes = total.inMinutes.remainder(60);
    if (hours > 0 && minutes > 0) {
      return l10n.playlistsDurationHoursMinutes(hours, minutes);
    }
    if (hours > 0) return l10n.commonDurationHours(hours);
    return l10n.playlistsDurationMinutes(total.inMinutes);
  }
}

class _QueueHeader extends StatelessWidget {
  const _QueueHeader({
    required this.count,
    required this.total,
    required this.onClear,
  });

  final int count;
  final Duration total;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.queueTitle,
                style: theme.textTheme.headlineSmall,
              ),
            ),
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                foregroundColor: t.textPrimary,
                disabledForegroundColor: t.textMuted,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                ),
                textStyle: theme.textTheme.labelMedium,
              ),
              child: Text(l10n.queueClear),
            ),
          ],
        ),
        Text(
          l10n.queueSummary(
            count,
            QueueView._formatTotal(l10n, total),
          ),
          style: theme.textTheme.labelMedium,
        ),
      ],
    );
  }
}

class _NowPlayingRow extends ConsumerWidget {
  const _NowPlayingRow({
    required this.track,
    required this.queueIndex,
  });

  final Track track;
  final int queueIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final row = GlassSurface.chrome(
      key: const Key('queue-now-playing'),
      // Rows stay frosted: the queue scrolls, so it adds no blur layer.
      quality: GlassQuality.frosted,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: AppTrackTile(
        title: track.title,
        subtitle: track.artist,
        localThumbnailPath: track.localThumbnailPath,
        thumbnailUrl: track.thumbnailUrl,
        isPlaying: true,
        isCached: track.isCached,
        showNowPlaying: false,
        artworkKey: const Key('queue-now-playing-artwork'),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatClockDuration(
                Duration(milliseconds: track.durationMs),
              ),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            _TrackOptions(track: track, queueIndex: queueIndex),
          ],
        ),
      ),
    );

    return Semantics(
      container: true,
      label: l10n.browseNowPlaying,
      child: row,
    );
  }
}

class _PreviouslyPlayedRow extends ConsumerWidget {
  const _PreviouslyPlayedRow({
    required this.track,
    required this.queueIndex,
  });

  final Track track;
  final int queueIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GlassSurface.card(
      key: Key('queue-previously-played-$queueIndex'),
      // History rows scroll; frosted material keeps them blur-free.
      quality: GlassQuality.frosted,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: AppTrackTile(
        title: track.title,
        subtitle: track.artist,
        localThumbnailPath: track.localThumbnailPath,
        thumbnailUrl: track.thumbnailUrl,
        isCached: track.isCached,
        artworkKey: Key('queue-previously-played-artwork-$queueIndex'),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatClockDuration(
                Duration(milliseconds: track.durationMs),
              ),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            _TrackOptions(track: track, queueIndex: queueIndex),
          ],
        ),
        onTap: () {
          ref
              .read(playerControllerProvider.notifier)
              .skipToQueueItem(queueIndex);
        },
      ),
    );
  }
}

class _UpNextRow extends ConsumerWidget {
  const _UpNextRow({
    required this.track,
    required this.queueIndex,
    required this.localIndex,
  });

  final Track track;
  final int queueIndex;
  final int localIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);

    return GlassSurface.card(
      key: Key('queue-up-next-glass-$queueIndex'),
      // Up-next rows scroll; frosted material keeps them blur-free.
      quality: GlassQuality.frosted,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: AppTrackTile(
        title: track.title,
        subtitle: track.artist,
        localThumbnailPath: track.localThumbnailPath,
        thumbnailUrl: track.thumbnailUrl,
        isCached: track.isCached,
        artworkKey: Key('queue-up-next-artwork-$queueIndex'),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatClockDuration(
                Duration(milliseconds: track.durationMs),
              ),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            _TrackOptions(track: track, queueIndex: queueIndex),
            // Genuine drag handle: this row lives in the reorderable list and
            // the listener starts the reorder gesture from the icon itself.
            ReorderableDragStartListener(
              index: localIndex,
              child: Semantics(
                label: l10n.queueDragToReorder,
                container: true,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.drag_handle, color: t.textMuted),
                ),
              ),
            ),
          ],
        ),
        onTap: () {
          ref
              .read(playerControllerProvider.notifier)
              .skipToQueueItem(queueIndex);
        },
      ),
    );
  }
}

class _TrackOptions extends ConsumerWidget {
  const _TrackOptions({
    required this.track,
    required this.queueIndex,
  });

  final Track track;
  final int queueIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isPlaying =
        ref.read(playerControllerProvider).currentIndex == queueIndex;

    final launcher = ref.read(addToPlaylistLauncherProvider);
    return AppTrackOptionsMenu(
      onAddToPlaylist:
          launcher == null ? null : () => launcher(context, track: track),
      tooltip: l10n.commonTrackOptions,
      likeLabel: track.isLiked ? l10n.playerUnlike : l10n.playerLike,
      onLike: () {
        if (isPlaying) {
          ref.read(playerControllerProvider.notifier).toggleLike();
        } else {
          final trackRepo = ref.read(trackRepositoryProvider);
          final updatedTrack = track.copyWith(isLiked: !track.isLiked);
          trackRepo.updateTrack(updatedTrack);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                updatedTrack.isLiked
                    ? l10n.playlistAddedTo(l10n.libraryLikedSongs)
                    : l10n.queueRemovedFromPlaylist(
                        l10n.libraryLikedSongs,
                      ),
              ),
            ),
          );
        }
      },
      onRemove: () => ref
          .read(playerControllerProvider.notifier)
          .removeFromQueue(queueIndex),
      removeLabel: l10n.queueRemoveTrack,
    );
  }
}
