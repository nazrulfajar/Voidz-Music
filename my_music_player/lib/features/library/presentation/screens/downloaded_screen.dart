import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/app_settings.dart';
import '../../../../shared/providers/app_settings_provider.dart';
import '../../../../shared/providers/cache_maintenance_provider.dart';
import '../../../../shared/widgets/app_back_button.dart';
import '../../../../shared/widgets/app_chrome_insets.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_list_tile.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../../../../shared/playback/playback_providers.dart';
import '../providers/downloaded_provider.dart';

class DownloadedScreen extends ConsumerWidget {
  const DownloadedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloadedTracks = ref.watch(downloadedTracksProvider);
    final maxCacheSizeBytes =
        ref.watch(appSettingsProvider).value?.maxCacheSizeBytes ??
            const AppSettings().maxCacheSizeBytes;
    final cacheMaintenance = ref.watch(cacheMaintenanceProvider);
    final playerState = ref.watch(playbackStateProvider);
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: AppBackButton(
          semanticLabel: l10n.commonBack,
          variant: AppBackVariant.plain,
          fallbackLocation: '/library',
        ),
        title: Text(
          l10n.downloadedTitle,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: t.textPrimary,
          ),
        ),
      ),
      body: Column(
        children: [
          // Storage Indicator and List of tracks
          Expanded(
            child: downloadedTracks.when(
              data: (tracks) {
                int bytes = 0;
                for (var track in tracks) {
                  bytes += (track.fileSizeBytes ?? 0);
                }

                final double progress = maxCacheSizeBytes > 0
                    ? (bytes / maxCacheSizeBytes).clamp(0.0, 1.0)
                    : 0;
                final storageLabel = '${_formatBytes(bytes)} / '
                    '${_formatBytes(maxCacheSizeBytes)}';

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      child: GlassSurface.card(
                        key: const Key('downloaded-storage-glass'),
                        quality: GlassQuality.blurred,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    l10n.downloadedStorageUsed,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: t.textSecondary,
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    storageLabel,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: t.textPrimary,
                                    ),
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            LinearProgressIndicator(
                              value: progress,
                              backgroundColor: t.track,
                              color: t.accent,
                              minHeight: 8,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.full),
                            ),
                            if (progress > 0.9) ...[
                              const SizedBox(height: AppSpacing.xs),
                              Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 16,
                                    color: t.textPrimary,
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: Text(
                                      l10n.downloadedStorageWarning,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: t.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: tracks.isEmpty
                          ? AppEmptyState(
                              icon: Icons.offline_pin_outlined,
                              title: l10n.downloadedEmptyTitle,
                            )
                          : ListView.builder(
                              padding: EdgeInsets.only(
                                left: AppSpacing.md,
                                right: AppSpacing.md,
                                top: AppSpacing.md,
                                bottom:
                                    AppChromeInsets.scrollBottomOf(context) +
                                        AppSpacing.space2,
                              ),
                              itemCount: tracks.length,
                              itemBuilder: (context, index) {
                                final track = tracks[index];
                                final isPlaying = track.sourceId ==
                                    playerState.currentTrack?.sourceId;
                                final sizeMb =
                                    ((track.fileSizeBytes ?? 0) / (1024 * 1024))
                                        .toStringAsFixed(1);
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.sm,
                                  ),
                                  child: GlassSurface.card(
                                    key: ValueKey(
                                      'downloaded-row-glass-${track.sourceId}',
                                    ),
                                    quality: GlassQuality.frosted,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.md,
                                    ),
                                    child: AppTrackTile(
                                      title: track.title,
                                      subtitle: '${track.artist} • $sizeMb MB',
                                      localThumbnailPath:
                                          track.localThumbnailPath,
                                      thumbnailUrl: track.thumbnailUrl,
                                      isPlaying: isPlaying,
                                      isCached: true,
                                      semanticLabel: l10n.downloadedSemantics,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.space2,
                                      ),
                                      onTap: () {
                                        ref
                                            .read(playbackCommandsProvider)
                                            .playTrack(track, queue: tracks);
                                      },
                                      trailing: IconButton(
                                        tooltip: l10n.downloadedRemove,
                                        icon: Icon(
                                          Icons.delete_outline,
                                          color: t.textSecondary,
                                        ),
                                        onPressed: () async {
                                          final result = await cacheMaintenance
                                              .removeCachedTrack(track);
                                          if (!context.mounted) return;
                                          result.fold(
                                            (failure) => ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  l10n.libraryActionError,
                                                ),
                                              ),
                                            ),
                                            (removed) {
                                              if (removed) {
                                                ref.invalidate(
                                                  downloadedTracksProvider,
                                                );
                                              }
                                            },
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
              loading: () => const SafeArea(
                child: ShimmerSection(itemCount: 6),
              ),
              error: (err, stack) => AppErrorState(
                error: l10n.downloadedLoadError,
                onRetry: () => ref.invalidate(downloadedTracksProvider),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    const gb = 1024 * 1024 * 1024;
    if (bytes >= gb) {
      final value = (bytes / gb).toStringAsFixed(1);
      final trimmed =
          value.endsWith('.0') ? value.substring(0, value.length - 2) : value;
      return '$trimmed GB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
