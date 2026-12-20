import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_back_button.dart';
import '../../../../shared/widgets/app_chrome_insets.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import '../../../../shared/widgets/app_list_tile.dart';
import '../../../../shared/providers/add_to_playlist_provider.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../../../../shared/playback/playback_providers.dart';
import '../../domain/entities/daily_mix.dart';
import '../providers/mood_mix_provider.dart';
import '../widgets/mix_card.dart';

/// Detail screen for one Daily Mix mood (`/daily-mix/:mood`).
class DailyMixScreen extends ConsumerWidget {
  const DailyMixScreen({super.key, required this.mood});

  final DailyMixMood mood;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AppColors.of(context);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final mixAsync = ref.watch(moodMixProvider(mood));
    final playerState = ref.watch(playbackStateProvider);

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
          fallbackLocation: '/',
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
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.space3,
                  runSpacing: AppSpacing.space2,
                  children: [
                    FilledButton.icon(
                      onPressed: () => ref
                          .read(playbackCommandsProvider)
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
                    AppIconButton(
                      icon: Icons.playlist_add,
                      semanticLabel: l10n.browseAddToPlaylist,
                      onPressed: mix.tracks.isEmpty
                          ? null
                          : () => ref
                              .read(addToPlaylistLauncherProvider)
                              ?.call(context, tracks: mix.tracks),
                    ),
                  ],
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
                        formatClockDuration(
                          Duration(milliseconds: track.durationMs),
                        ),
                        style: theme.textTheme.labelSmall,
                      ),
                      onTap: () => ref
                          .read(playbackCommandsProvider)
                          .playTrack(track, queue: mix.tracks),
                    ),
                  ),
                ),
            ],
          );
        },
        loading: () => const SafeArea(
          child: ShimmerSection(itemCount: 6),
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
