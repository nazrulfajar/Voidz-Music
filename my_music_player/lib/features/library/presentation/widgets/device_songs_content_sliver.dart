import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import '../../../../shared/widgets/app_list_tile.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../player/presentation/providers/device_songs_provider.dart';
import '../../../player/presentation/providers/player_state.dart';
import 'device_songs_helpers.dart';

/// Content sliver of the device songs screen: empty state, artist albums,
/// album detail, artists, albums, and the filtered song list.
///
/// All screen state arrives through parameters; the widget never touches a
/// ProviderContainer or setState of its parent.
class DeviceSongsContentSliver extends StatelessWidget {
  const DeviceSongsContentSliver({
    super.key,
    required this.tracks,
    required this.scanState,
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
  final DeviceScanState scanState;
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
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    if (tracks.isEmpty) {
      final scannedEmpty = scanState.scanCompleted;
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 80),
          child: AppEmptyState(
            compact: true,
            icon:
                scannedEmpty ? Icons.search_off : Icons.folder_special_outlined,
            title: scannedEmpty
                ? l10n.deviceSongsEmptyScannedTitle
                : l10n.deviceSongsEmptyTitle,
            subtitle: scannedEmpty
                ? l10n.deviceSongsEmptyScannedSubtitle
                : l10n.deviceSongsEmptySubtitle,
            actionLabel: scannedEmpty
                ? l10n.librarySearchMusic
                : l10n.deviceSongsScanNow,
            onAction: scannedEmpty ? () => onSearchMusic() : () => onScanNow(),
            secondaryLabel:
                scannedEmpty ? l10n.deviceSongsRescan : l10n.librarySearchMusic,
            onSecondaryAction:
                scannedEmpty ? () => onScanNow() : () => onSearchMusic(),
          ),
        ),
      );
    }
    if (isArtistAlbums) {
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
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: _glassRow(
                key: ValueKey('device-album-glass-$album'),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  tileColor: isPlayingAlbum ? t.well : null,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: thumb != null
                        ? Image.file(
                            File(thumb),
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            cacheWidth: 120,
                            errorBuilder: (_, __, ___) => Container(
                              width: 56,
                              height: 56,
                              color: t.raised,
                              child: Icon(Icons.album, color: t.textMuted),
                            ),
                          )
                        : Container(
                            width: 56,
                            height: 56,
                            color: t.raised,
                            child: Icon(Icons.album, color: t.textMuted),
                          ),
                  ),
                  title: Text(
                    album,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isPlayingAlbum ? t.accent : t.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${l10n.commonSongCount(list.length)} • '
                    '${formatTotalDuration(totalMs, l10n)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: t.textSecondary),
                  ),
                  trailing: ExcludeSemantics(
                    child: Icon(Icons.chevron_right, color: t.textInactive),
                  ),
                  onTap: () => onSelectAlbum(e.key),
                ),
              ),
            );
          },
        ),
      );
    }
    if (isAlbumDetail) {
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
                          style: TextStyle(
                            color: isPlaying ? t.accent : t.textSecondary,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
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
    if (filter == DeviceFilter.artists) {
      final map = groupTracksByArtist(tracks, l10n);
      var entries = map.entries.toList();
      if (query.isNotEmpty) {
        final q = query.toLowerCase();
        entries =
            entries.where((e) => e.key.toLowerCase().contains(q)).toList();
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
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: _glassRow(
                key: ValueKey('device-artist-glass-$artist'),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  tileColor: isPlayingArtist ? t.well : null,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.full),
                    child: thumb != null
                        ? Image.file(
                            File(thumb),
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            cacheWidth: 120,
                            errorBuilder: (_, __, ___) => Container(
                              width: 56,
                              height: 56,
                              color: t.raised,
                              child: Icon(Icons.person, color: t.textMuted),
                            ),
                          )
                        : Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: t.raised,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.full),
                            ),
                            child: Icon(Icons.person, color: t.textMuted),
                          ),
                  ),
                  title: Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isPlayingArtist ? t.accent : t.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${l10n.commonSongCount(list.length)} • '
                    '${formatTotalDuration(totalMs, l10n)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: t.textSecondary),
                  ),
                  trailing: ExcludeSemantics(
                    child: Icon(Icons.chevron_right, color: t.textInactive),
                  ),
                  onTap: () => onSelectArtist(artist),
                ),
              ),
            );
          },
        ),
      );
    }
    if (filter == DeviceFilter.albums) {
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
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: _glassRow(
                key: ValueKey('device-album-glass-$album'),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  tileColor: isPlayingAlbum ? t.well : null,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: thumb != null
                        ? Image.file(
                            File(thumb),
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            cacheWidth: 120,
                            errorBuilder: (_, __, ___) => Container(
                              width: 56,
                              height: 56,
                              color: t.raised,
                              child: Icon(Icons.album, color: t.textMuted),
                            ),
                          )
                        : Container(
                            width: 56,
                            height: 56,
                            color: t.raised,
                            child: Icon(Icons.album, color: t.textMuted),
                          ),
                  ),
                  title: Text(
                    album,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isPlayingAlbum ? t.accent : t.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '$artist • ${l10n.commonSongCount(list.length)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: t.textSecondary),
                  ),
                  trailing: ExcludeSemantics(
                    child: Icon(Icons.chevron_right, color: t.textInactive),
                  ),
                  onTap: () => onSelectAlbum(e.key),
                ),
              ),
            );
          },
        ),
      );
    }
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
