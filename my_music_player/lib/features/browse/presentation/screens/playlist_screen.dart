import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_back_button.dart';
import '../../../../shared/widgets/app_chrome_insets.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import '../../../../shared/widgets/app_track_options_menu.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../../../../shared/playback/playback_providers.dart';
import '../../../../shared/providers/add_to_playlist_provider.dart';
import '../../domain/entities/browse_models.dart';
import '../providers/browse_provider.dart';

class PlaylistScreen extends ConsumerWidget {
  final String playlistId;

  const PlaylistScreen({super.key, required this.playlistId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlistAsync = ref.watch(playlistDetailsProvider(playlistId));
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: playlistAsync.when(
        data: (playlist) => _buildBody(context, ref, playlist, theme),
        loading: () => const SafeArea(
          child: ShimmerSection(itemCount: 8),
        ),
        error: (err, stack) => SafeArea(
          child: AppErrorState(
            error: l10n.browsePlaylistLoadError,
            cause: err,
            onRetry: () => ref.invalidate(playlistDetailsProvider(playlistId)),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    PlaylistDetails playlist,
    ThemeData theme,
  ) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final heroHeight = (MediaQuery.sizeOf(context).height * 0.45)
        .clamp(220.0, 350.0)
        .toDouble();
    final metaLabel = [
      l10n.commonPlaylist,
      l10n.commonSongCount(playlist.trackCount ?? 0),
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
                if (playlist.thumbnailUrl != null)
                  CachedNetworkImage(
                    imageUrl: playlist.thumbnailUrl!,
                    fit: BoxFit.cover,
                  )
                else
                  ColoredBox(
                    color: t.surface,
                    child: Icon(
                      Icons.playlist_play,
                      size: 80,
                      color: t.textSecondary,
                    ),
                  ),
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
                        playlist.title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: t.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        playlist.author ?? l10n.browseUnknownAuthor,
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
                              if (playlist.tracks.isNotEmpty) {
                                ref.read(playbackCommandsProvider).playTrack(
                                      playlist.tracks.first,
                                      queue: playlist.tracks,
                                    );
                              }
                            },
                            icon: Icon(Icons.play_arrow, color: t.onAccent),
                            label: Text(
                              l10n.commonPlayAll,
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
                              if (playlist.tracks.isNotEmpty) {
                                final shuffled = List.of(playlist.tracks)
                                  ..shuffle();
                                ref.read(playbackCommandsProvider).playTrack(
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
                            onPressed: playlist.tracks.isEmpty
                                ? null
                                : () => ref
                                    .read(addToPlaylistLauncherProvider)
                                    ?.call(context, tracks: playlist.tracks),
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
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final track = playlist.tracks[index];
              final launcher = ref.read(addToPlaylistLauncherProvider);
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.space2,
                ),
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
                        vertical: AppSpacing.xs,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        child: CachedNetworkImage(
                          imageUrl: track.thumbnailUrl ?? '',
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) => ColoredBox(
                            color: t.surface,
                            child: Icon(
                              Icons.music_note,
                              color: t.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: t.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.textSecondary),
                      ),
                      trailing: AppTrackOptionsMenu(
                        key: ValueKey(
                          'playlist-track-options-${track.sourceId}',
                        ),
                        onAddToPlaylist: launcher == null
                            ? null
                            : () => launcher(context, track: track),
                        tooltip: l10n.browseTrackOptions,
                      ),
                      onTap: () {
                        ref
                            .read(playbackCommandsProvider)
                            .playTrack(track, queue: playlist.tracks);
                      },
                    ),
                  ),
                ),
              );
            },
            childCount: playlist.tracks.length,
          ),
        ),
        const ChromeBottomSliver(),
      ],
    );
  }
}
