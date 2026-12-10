import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/providers/add_to_playlist_provider.dart';
import '../../../../shared/widgets/app_back_button.dart';
import '../../../../shared/widgets/app_chrome_insets.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import '../../../../shared/widgets/app_track_options_menu.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../../../player/presentation/providers/player_controller.dart';
import '../../domain/entities/browse_models.dart';
import '../providers/browse_provider.dart';

class AlbumScreen extends ConsumerWidget {
  final String albumId;

  const AlbumScreen({super.key, required this.albumId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumAsync = ref.watch(albumDetailsProvider(albumId));
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: albumAsync.when(
        data: (album) => _buildBody(context, ref, album, theme),
        loading: () => const SafeArea(
          child: ShimmerSection(itemCount: 8),
        ),
        error: (err, stack) => SafeArea(
          child: AppErrorState(
            error: l10n.browseAlbumLoadError,
            cause: err,
            onRetry: () => ref.invalidate(albumDetailsProvider(albumId)),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    AlbumDetails album,
    ThemeData theme,
  ) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final playerState = ref.watch(playerControllerProvider);
    final heroHeight = (MediaQuery.sizeOf(context).height * 0.45)
        .clamp(220.0, 350.0)
        .toDouble();
    final metaLabel = [
      l10n.commonAlbum,
      if (album.year != null && album.year!.isNotEmpty) album.year!,
      l10n.commonSongCount(album.trackCount ?? 0),
    ].join(' • ');

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          expandedHeight: heroHeight,
          pinned: true,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          leadingWidth: 64,
          leading: Padding(
            padding: const EdgeInsets.only(left: AppSpacing.md),
            child: Center(
              child: AppBackButton(
                semanticLabel: l10n.commonBack,
                variant: AppBackVariant.glass,
                fallbackLocation: '/',
              ),
            ),
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: Stack(
              fit: StackFit.expand,
              children: [
                if (album.thumbnailUrl != null)
                  CachedNetworkImage(
                    imageUrl: album.thumbnailUrl!,
                    fit: BoxFit.cover,
                  )
                else
                  ColoredBox(
                    color: t.surface,
                    child: Icon(
                      Icons.album,
                      size: 80,
                      color: t.textSecondary,
                    ),
                  ),
                // Local scrim over the artwork: text keeps the token
                // contrast instead of depending on the cover colour.
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      // Worst-case (white/black artwork) contrast: at
                      // >= 0.90 alpha textSecondary stays >= 4.5:1 and
                      // textPrimary >= 14:1 in both themes (§2.5).
                      colors: [
                        t.background.withValues(alpha: 0.30),
                        t.background.withValues(alpha: 0.92),
                        t.background.withValues(alpha: 0.98),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  bottom: AppSpacing.lg,
                  left: AppSpacing.lg,
                  right: AppSpacing.lg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        album.title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: t.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        album.artist ?? l10n.browseUnknownArtist,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: t.textSecondary,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        metaLabel,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: t.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.sm,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () {
                              if (album.tracks.isNotEmpty) {
                                ref
                                    .read(playerControllerProvider.notifier)
                                    .playTrack(
                                      album.tracks.first,
                                      queue: album.tracks,
                                    );
                              }
                            },
                            icon: Icon(Icons.play_arrow, color: t.onAccent),
                            label: Text(
                              l10n.commonPlay,
                              style: TextStyle(
                                color: t.onAccent,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: t.accent,
                              foregroundColor: t.onAccent,
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xl,
                                vertical: AppSpacing.md,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.full),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              if (album.tracks.isNotEmpty) {
                                final shuffled = List.of(album.tracks)
                                  ..shuffle();
                                ref
                                    .read(playerControllerProvider.notifier)
                                    .playTrack(
                                      shuffled.first,
                                      queue: shuffled,
                                    );
                              }
                            },
                            icon: Icon(Icons.shuffle, color: t.textPrimary),
                            label: Text(
                              l10n.commonShuffle,
                              style: TextStyle(
                                color: t.textPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: t.textPrimary,
                              side: BorderSide(color: t.border),
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xl,
                                vertical: AppSpacing.md,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.full),
                              ),
                            ),
                          ),
                          AppIconButton(
                            icon: Icons.playlist_add,
                            semanticLabel: l10n.browseAddToPlaylist,
                            onPressed: () {
                              if (album.tracks.isNotEmpty) {
                                ref
                                    .read(addToPlaylistLauncherProvider)
                                    ?.call(context, tracks: album.tracks);
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final track = album.tracks[index];
                final isPlaying =
                    playerState.currentTrack?.sourceId == track.sourceId;
                final launcher = ref.read(addToPlaylistLauncherProvider);

                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.space2),
                  child: GlassSurface.card(
                    quality: GlassQuality.frosted,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.xl),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        leading: isPlaying
                            ? Icon(
                                Icons.equalizer,
                                color: t.accent,
                                semanticLabel: l10n.browseNowPlaying,
                              )
                            : Text(
                                '${index + 1}',
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(color: t.textInactive),
                              ),
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isPlaying ? t.accent : t.textPrimary,
                            fontWeight:
                                isPlaying ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        subtitle: Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: t.textSecondary),
                        ),
                        trailing: AppTrackOptionsMenu(
                          key:
                              ValueKey('album-track-options-${track.sourceId}'),
                          onAddToPlaylist: launcher == null
                              ? null
                              : () => launcher(context, track: track),
                          tooltip: l10n.browseTrackOptions,
                        ),
                        onTap: () {
                          ref
                              .read(playerControllerProvider.notifier)
                              .playTrack(track, queue: album.tracks);
                        },
                      ),
                    ),
                  ),
                );
              },
              childCount: album.tracks.length,
            ),
          ),
        ),
        const ChromeBottomSliver(),
      ],
    );
  }
}
