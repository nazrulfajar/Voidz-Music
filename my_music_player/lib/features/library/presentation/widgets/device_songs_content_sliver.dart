import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/widgets/app_artwork.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import '../../../../shared/widgets/app_list_tile.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../providers/device_songs_sections_provider.dart';
import 'device_songs_helpers.dart';

/// Content sliver of the device songs screen: empty state, artist albums,
/// album detail, artists, albums, and the filtered song list.
///
/// Grouping, filtering and sorting arrive precomputed in [sections] (see
/// deviceSongsSectionsProvider); this widget only renders rows and marks
/// the currently playing track via [currentSourceId].
class DeviceSongsContentSliver extends StatelessWidget {
  const DeviceSongsContentSliver({
    super.key,
    required this.sections,
    required this.scanCompleted,
    required this.currentSourceId,
    required this.onScanNow,
    required this.onSearchMusic,
    required this.onSelectArtist,
    required this.onSelectAlbum,
    required this.onShowOptions,
    required this.onPlayTrack,
  });

  final DeviceSongsSections sections;
  final bool scanCompleted;
  final String? currentSourceId;
  final VoidCallback onScanNow;
  final VoidCallback onSearchMusic;
  final ValueChanged<String> onSelectArtist;
  final ValueChanged<String> onSelectAlbum;
  final void Function(Track track, List<Track> queue) onShowOptions;
  final void Function(Track track, List<Track> queue) onPlayTrack;

  /// Frosted glass row: the v3 material without a backdrop filter, so a long
  /// list never adds a blur layer (§0.7).
  Widget _glassRow({Key? key, required Widget child}) {
    return GlassSurface.card(
      key: key,
      quality: GlassQuality.frosted,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (sections.trackCount == 0) return _emptyState(context);
    return switch (sections.mode) {
      DeviceSongsSectionMode.artistAlbums => _artistAlbums(context),
      DeviceSongsSectionMode.albumDetail => _albumDetail(context),
      DeviceSongsSectionMode.artists => _artists(context),
      DeviceSongsSectionMode.albums => _albums(context),
      DeviceSongsSectionMode.songs => _songs(context),
    };
  }

  Widget _emptyState(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scannedEmpty = scanCompleted;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 80),
        child: AppEmptyState(
          compact: true,
          icon: scannedEmpty ? Icons.search_off : Icons.folder_special_outlined,
          title: scannedEmpty
              ? l10n.deviceSongsEmptyScannedTitle
              : l10n.deviceSongsEmptyTitle,
          subtitle: scannedEmpty
              ? l10n.deviceSongsEmptyScannedSubtitle
              : l10n.deviceSongsEmptySubtitle,
          actionLabel:
              scannedEmpty ? l10n.librarySearchMusic : l10n.deviceSongsScanNow,
          onAction: scannedEmpty ? () => onSearchMusic() : () => onScanNow(),
          secondaryLabel:
              scannedEmpty ? l10n.deviceSongsRescan : l10n.librarySearchMusic,
          onSecondaryAction:
              scannedEmpty ? () => onScanNow() : () => onSearchMusic(),
        ),
      ),
    );
  }

  Widget _artistAlbums(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final entries = sections.artistAlbumEntries;
    if (entries.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 60),
          child: AppEmptyState(
            icon: Icons.search_off,
            title: l10n.deviceSongsNoAlbums,
            subtitle: l10n.commonTryDifferentKeywords,
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.md,
        top: 4,
      ),
      sliver: SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, idx) {
          final e = entries[idx];
          final album = e.key.split('|||').first;
          final list = e.tracks;
          final thumb = e.thumbnailPath;
          final isPlayingAlbum = list.any((t) => t.sourceId == currentSourceId);
          final totalMs = e.totalMs;
          return _CollectionRow(
            key: ValueKey('device-album-glass-$album'),
            title: album,
            subtitle: '${l10n.commonSongCount(list.length)} • '
                '${formatTotalDuration(totalMs, l10n)}',
            thumbnailPath: thumb,
            isPlaying: isPlayingAlbum,
            circle: false,
            icon: Icons.album,
            onTap: () => onSelectAlbum(e.key),
          );
        },
      ),
    );
  }

  Widget _albumDetail(BuildContext context) {
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final filtered = sections.albumTracks;
    if (filtered.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 60),
          child: AppEmptyState(
            icon: Icons.search_off,
            title: l10n.searchNoResultsTitle,
            subtitle: l10n.commonTryDifferentKeywords,
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(
        left: AppSpacing.sm,
        right: AppSpacing.sm,
        top: 4,
      ),
      sliver: SliverList.builder(
        itemCount: filtered.length,
        itemBuilder: (context, index) {
          final track = filtered[index];
          final isPlaying = track.sourceId == currentSourceId;
          final bitrateLabel =
              formatBitrate(track.bitrateKbps, track.audioFormat);
          final subtitleParts = <String>[
            track.artist,
            formatTrackDuration(track.durationMs),
            if (bitrateLabel.isNotEmpty) bitrateLabel,
          ];
          final trackNo = track.trackNumber;
          return _glassRow(
            key: ValueKey('device-song-glass-${track.sourceId}'),
            child: AppTrackTile(
              title: track.title,
              subtitle: subtitleParts.join(' • '),
              localThumbnailPath: track.localThumbnailPath,
              isPlaying: isPlaying,
              isCached: true,
              // At 200% the badge text starves the title; the trailing
              // equalizer icon below keeps the now-playing semantics.
              showNowPlaying: false,
              wrapTitleAtLargeTextScale: true,
              leadingCustom: trackNo != null
                  ? Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isPlaying
                            ? t.accent.withValues(alpha: 0.15)
                            : t.raised,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        '$trackNo',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: isPlaying ? t.accent : t.textSecondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    )
                  : null,
              trailing: isPlaying
                  ? Icon(
                      Icons.equalizer,
                      color: t.accent,
                      semanticLabel: l10n.browseNowPlaying,
                    )
                  : AppIconButton(
                      icon: Icons.more_vert,
                      semanticLabel: l10n.commonTrackOptions,
                      iconSize: 20,
                      filled: false,
                      onPressed: () => onShowOptions(track, filtered),
                    ),
              onTap: () => onPlayTrack(track, filtered),
            ),
          );
        },
      ),
    );
  }

  Widget _artists(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final entries = sections.artistEntries;
    if (entries.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 60),
          child: AppEmptyState(
            icon: Icons.search_off,
            title: l10n.deviceSongsNoArtists,
            subtitle: l10n.commonTryDifferentKeywords,
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.md,
        top: 4,
      ),
      sliver: SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, idx) {
          final e = entries[idx];
          final artist = e.key;
          final list = e.tracks;
          final totalMs = e.totalMs;
          final thumb = e.thumbnailPath;
          final isPlayingArtist =
              list.any((t) => t.sourceId == currentSourceId);
          return _CollectionRow(
            key: ValueKey('device-artist-glass-$artist'),
            title: artist,
            subtitle: '${l10n.commonSongCount(list.length)} • '
                '${formatTotalDuration(totalMs, l10n)}',
            thumbnailPath: thumb,
            isPlaying: isPlayingArtist,
            circle: true,
            icon: Icons.person,
            onTap: () => onSelectArtist(artist),
          );
        },
      ),
    );
  }

  Widget _albums(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final entries = sections.albumEntries;
    if (entries.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 60),
          child: AppEmptyState(
            icon: Icons.search_off,
            title: l10n.deviceSongsNoAlbums,
            subtitle: l10n.commonTryDifferentKeywords,
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.md,
        top: 4,
      ),
      sliver: SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, idx) {
          final e = entries[idx];
          final album = e.key.split('|||').first;
          final artist = e.key.split('|||').length > 1
              ? e.key.split('|||')[1]
              : l10n.browseUnknownArtist;
          final list = e.tracks;
          final thumb = e.thumbnailPath;
          final isPlayingAlbum = list.any((t) => t.sourceId == currentSourceId);
          return _CollectionRow(
            key: ValueKey('device-album-glass-$album'),
            title: album,
            subtitle: '$artist • ${l10n.commonSongCount(list.length)}',
            thumbnailPath: thumb,
            isPlaying: isPlayingAlbum,
            circle: false,
            icon: Icons.album,
            onTap: () => onSelectAlbum(e.key),
          );
        },
      ),
    );
  }

  Widget _songs(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final filtered = sections.songs;
    if (filtered.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 60),
          child: AppEmptyState(
            icon: Icons.search_off,
            title: l10n.searchNoResultsTitle,
            subtitle: l10n.commonTryDifferentKeywords,
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(
        left: AppSpacing.sm,
        right: AppSpacing.sm,
        top: 4,
      ),
      sliver: SliverList.builder(
        itemCount: filtered.length,
        itemBuilder: (context, index) {
          final track = filtered[index];
          final isPlaying = track.sourceId == currentSourceId;
          final bitrateLabel =
              formatBitrate(track.bitrateKbps, track.audioFormat);
          final subtitleParts = <String>[
            track.artist,
            if (track.album != null) track.album!,
            formatTrackDuration(track.durationMs),
            if (bitrateLabel.isNotEmpty) bitrateLabel,
            formatFileSize(track.fileSizeBytes),
          ];
          return _glassRow(
            key: ValueKey('device-song-glass-${track.sourceId}'),
            child: AppTrackTile(
              title: track.title,
              subtitle: subtitleParts.join(' • '),
              localThumbnailPath: track.localThumbnailPath,
              isPlaying: isPlaying,
              isCached: true,
              // At 200% the badge text starves the title; the trailing
              // equalizer icon below keeps the now-playing semantics.
              showNowPlaying: false,
              wrapTitleAtLargeTextScale: true,
              trailing: isPlaying
                  ? Icon(
                      Icons.equalizer,
                      color: t.accent,
                      semanticLabel: l10n.browseNowPlaying,
                    )
                  : AppIconButton(
                      icon: Icons.more_vert,
                      semanticLabel: l10n.commonTrackOptions,
                      iconSize: 20,
                      filled: false,
                      onPressed: () => onShowOptions(track, filtered),
                    ),
              onTap: () => onPlayTrack(track, filtered),
            ),
          );
        },
      ),
    );
  }
}

/// Shared album/artist summary row: artwork, name, count line and a chevron.
///
/// The artist-albums, artists and albums sections previously carried three
/// near-identical [ListTile] copies; this is the single implementation.
class _CollectionRow extends StatelessWidget {
  const _CollectionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.thumbnailPath,
    required this.isPlaying,
    required this.circle,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String? thumbnailPath;
  final bool isPlaying;
  final bool circle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: GlassSurface.card(
        quality: GlassQuality.frosted,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 4,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            tileColor: isPlaying ? t.well : null,
            leading: AppArtwork(
              localPath: thumbnailPath,
              size: 56,
              radius: circle ? AppRadius.full : AppRadius.sm,
              icon: icon,
            ),
            title: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: isPlaying ? t.accent : t.textPrimary,
              ),
            ),
            subtitle: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: t.textSecondary,
              ),
            ),
            trailing: ExcludeSemantics(
              child: Icon(Icons.chevron_right, color: t.textInactive),
            ),
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}
