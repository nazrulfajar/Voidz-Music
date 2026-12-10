import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_chrome_insets.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_list_tile.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../player/presentation/providers/player_controller.dart';
import '../../domain/entities/daily_mix.dart';
import '../providers/mood_mix_provider.dart';
import '../widgets/mix_card.dart';

/// Detail screen for one Daily Mix mood (`/daily-mix/:mood`).
class DailyMixScreen extends ConsumerWidget {
  const DailyMixScreen({super.key, required this.mood});

  final DailyMixMood mood;

  String _formatDuration(int ms) {
    final duration = Duration(milliseconds: ms);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AppColors.of(context);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final mixAsync = ref.watch(moodMixProvider(mood));
    final playerState = ref.watch(playerControllerProvider);

    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        backgroundColor: tokens.background,
        surfaceTintColor: tokens.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: tokens.textPrimary),
          tooltip: l10n.commonBack,
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/');
            }
          },
        ),
      ),
      body: mixAsync.when(
        data: (mix) {
          if (mix.isEmpty) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenInset,
                vertical: AppSpacing.space6,
              ),
              child: AppEmptyState(
                icon: Icons.queue_music_rounded,
                title: l10n.dailyMixEmptyTitle(mood.label),
                subtitle: l10n.dailyMixEmptySubtitle,
                actionLabel: l10n.dailyMixSearch,
                onAction: () => context.go('/search'),
                secondaryLabel: l10n.dailyMixScanDevice,
                onSecondaryAction: () => context.push('/device-songs'),
              ),
            );
          }

          return ListView(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.screenInset,
              AppSpacing.space2,
              AppSpacing.screenInset,
              AppChromeInsets.bottomOf(context),
            ),
            children: [
              Center(
                child: MixArtwork(
                  mood: mood,
                  artworkUrls: mix.artworkUrls,
                  width: 160,
                  height: 160,
                ),
              ),
              const SizedBox(height: AppSpacing.space4),
              Center(
                child: Text(
                  mood.label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.space1),
              Center(
                child: Text(
                  l10n.dailyMixTrackCount(mix.tracks.length),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.space5),
              Center(
                child: FilledButton.icon(
                  onPressed: () => ref
                      .read(playerControllerProvider.notifier)
                      .playTrack(mix.tracks.first, queue: mix.tracks),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.accent,
                    foregroundColor: tokens.onAccent,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.space6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.xxxl),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(l10n.dailyMixPlayAll),
                ),
              ),
              const SizedBox(height: AppSpacing.space6),
              for (final track in mix.tracks)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.space2),
                  child: GlassSurface.card(
                    key: ValueKey('daily-mix-track-${track.sourceId}'),
                    quality: GlassQuality.frosted,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    child: AppTrackTile(
                      title: track.title,
                      subtitle: track.artist,
                      thumbnailUrl: track.thumbnailUrl,
                      localThumbnailPath: track.localThumbnailPath,
                      isPlaying:
                          playerState.currentTrack?.sourceId == track.sourceId,
                      isCached: track.isCached,
                      semanticLabel: l10n.browsePlayTrackSemantics(
                        track.title,
                        track.artist,
                      ),
                      trailing: Text(
                        _formatDuration(track.durationMs),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: tokens.textSecondary,
                          fontSize: 11,
                          letterSpacing: 0,
                        ),
                      ),
                      onTap: () => ref
                          .read(playerControllerProvider.notifier)
                          .playTrack(track, queue: mix.tracks),
                    ),
                  ),
                ),
            ],
          );
        },
        loading: () => Center(
          child: CircularProgressIndicator(color: tokens.accent),
        ),
        error: (error, stackTrace) => AppErrorState(
          error: l10n.dailyMixLoadError,
          cause: error,
          onRetry: () => ref.invalidate(moodMixProvider(mood)),
        ),
      ),
    );
  }
}
