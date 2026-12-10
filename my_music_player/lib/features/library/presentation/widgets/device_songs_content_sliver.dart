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
import '../../../player/presentation/providers/player_state.dart';
import 'device_songs_helpers.dart';

/// Content sliver of the device songs screen: empty state, artist albums,
/// album detail, artists, albums, and the filtered song list.
///
/// All screen state arrives through parameters; the widget never touches a
/// ProviderContainer or setState of its parent. [build] only dispatches to one
/// section builder so no method grows into a god-build.
class DeviceSongsContentSliver extends StatelessWidget {
  const DeviceSongsContentSliver({
    super.key,
    required this.tracks,
    required this.scanCompleted,
    required this.playerState,
    required this.isArtistAlbums,
    required this.isAlbumDetail,
    required this.filter,
    required this.query,
    required this.selectedArtist,
    required this.selectedAlbumKey,
    required this.onScanNow,
    required this.onSearchMusic,
    required this.onSelectArtist,
    required this.onSelectAlbum,
    required this.onShowOptions,
    required this.onPlayTrack,
  });

  final List<Track> tracks;
  final bool scanCompleted;
  final PlayerState playerState;
  final bool isArtistAlbums;
  final bool isAlbumDetail;
  final DeviceFilter filter;
  final String query;
  final String? selectedArtist;
  final String? selectedAlbumKey;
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
    if (tracks.isEmpty) return _emptyState(context);
    if (isArtistAlbums) return _artistAlbums(context);
    if (isAlbumDetail) return _albumDetail(context);
    if (filter == DeviceFilter.artists) return _artists(context);
    if (filter == DeviceFilter.albums) return _albums(context);
    return _songs(context);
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
    final map = groupTracksByAlbum(tracks, l10n);
    var entries = map.entries
        .where((e) => e.key.split('|||').last == selectedArtist)
        .toList();
    if (query.isNotEmpty) {
      final q = query.toLowerCase();
      entries = entries
          .where((e) => e.key.split('|||').first.toLowerCase().contains(q))
          .toList();
    }
    entries.sort((a, b) {
      final ya = a.value.first.year ?? 0;
      final yb = b.value.first.year ?? 0;
      if (ya != 0 && yb != 0 && ya != yb) return ya.compareTo(yb);
      return a.key.split('|||').first.toLowerCase().compareTo(
            b.key.split('|||').first.toLowerCase(),
          );
    });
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
          final list = sortedAlbumTracks(e.value);
          final thumb = list
              .firstWhere(
                (t) => t.localThumbnailPath != null,
                orElse: () => list.first,
              )
              .localThumbnailPath;
          final isPlayingAlbum = list.any(
            (t) => t.sourceId == playerState.currentTrack?.sourceId,
          );
          final totalMs = list.fold<int>(0, (s, t) => s + t.durationMs);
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
    final rawList = groupTracksByAlbum(tracks, l10n)[selectedAlbumKey] ?? [];
    final sorted = sortedAlbumTracks(rawList);
    final filtered = filterTracksByQuery(sorted, query);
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
          final isPlaying =
              track.sourceId == playerState.currentTrack?.sourceId;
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
    final map = groupTracksByArtist(tracks, l10n);
    var entries = map.entries.toList();
    if (query.isNotEmpty) {
      final q = query.toLowerCase();
      entries = entries.where((e) => e.key.toLowerCase().contains(q)).toList();
    }
    entries.sort(
      (a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()),
    );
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
          final list = e.value;
          final totalMs = list.fold<int>(0, (s, t) => s + t.durationMs);
          final thumb = list
              .firstWhere(
                (t) => t.localThumbnailPath != null,
                orElse: () => list.first,
              )
              .localThumbnailPath;
          final isPlayingArtist = list.any(
            (t) => t.sourceId == playerState.currentTrack?.sourceId,
          );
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
    final map = groupTracksByAlbum(tracks, l10n);
    var entries = map.entries.toList();
    if (query.isNotEmpty) {
      final q = query.toLowerCase();
      entries = entries.where((e) {
        final album = e.key.split('|||').first.toLowerCase();
        final artist = e.key.split('|||').last.toLowerCase();
        return album.contains(q) || artist.contains(q);
      }).toList();
    }
    entries.sort(
      (a, b) => a.key
          .split('|||')
          .first
          .toLowerCase()
          .compareTo(b.key.split('|||').first.toLowerCase()),
    );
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
          final list = e.value;
          final thumb = list
              .firstWhere(
                (t) => t.localThumbnailPath != null,
                orElse: () => list.first,
              )
              .localThumbnailPath;
          final isPlayingAlbum = list.any(
            (t) => t.sourceId == playerState.currentTrack?.sourceId,
          );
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
    final filtered = filterTracksByQuery(tracks, query);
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
          final isPlaying =
              track.sourceId == playerState.currentTrack?.sourceId;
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
