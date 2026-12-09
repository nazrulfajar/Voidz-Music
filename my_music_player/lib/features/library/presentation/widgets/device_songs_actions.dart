import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import 'device_songs_helpers.dart';

/// Play/shuffle actions shown while drilling into an artist or album.
class DeviceSongsDrillActions extends StatelessWidget {
  const DeviceSongsDrillActions({
    super.key,
    required this.deviceAsync,
    required this.isAlbumDetail,
    required this.selectedAlbumKey,
    required this.selectedArtist,
    required this.query,
    required this.onPlayQueue,
  });

  final AsyncValue<List<Track>> deviceAsync;
  final bool isAlbumDetail;
  final String? selectedAlbumKey;
  final String? selectedArtist;
  final String query;
  final void Function(List<Track> queue) onPlayQueue;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: deviceAsync.when(
          data: (tracks) {
            final List<Track> groupTracks;
            if (isAlbumDetail) {
              groupTracks = sortedAlbumTracks(
                groupTracksByAlbum(tracks, l10n)[selectedAlbumKey] ?? [],
              );
            } else {
              groupTracks =
                  tracks.where((t) => t.artist == selectedArtist).toList();
            }
            final filtered = filterTracksByQuery(groupTracks, query);
            if (filtered.isEmpty) {
              return const SizedBox.shrink();
            }
            final playQueue =
                isAlbumDetail ? sortedAlbumTracks(filtered) : filtered;
            return Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                ElevatedButton.icon(
                  icon: const Icon(Icons.play_arrow, size: 20),
                  label: Text(
                    '${l10n.commonPlay} '
                    '${l10n.commonSongCount(playQueue.length)}',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: t.accent,
                    foregroundColor: t.onAccent,
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                  ),
                  onPressed: () => onPlayQueue(playQueue),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.shuffle, size: 18),
                  label: Text(l10n.commonShuffle),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.textPrimary,
                    side: BorderSide(color: t.border),
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                  ),
                  onPressed: () {
                    final shuffled = List<Track>.of(playQueue)..shuffle();
                    onPlayQueue(shuffled);
                  },
                ),
              ],
            );
          },
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Songs/artists/albums filter chips. Token fill, never blur.
class DeviceSongsFilterChips extends StatelessWidget {
  const DeviceSongsFilterChips({
    super.key,
    required this.deviceAsync,
    required this.filter,
    required this.onFilterChanged,
  });

  final AsyncValue<List<Track>> deviceAsync;
  final DeviceFilter filter;
  final ValueChanged<DeviceFilter> onFilterChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 4,
        ),
        child: deviceAsync.when(
          data: (tracks) {
            if (tracks.isEmpty) {
              return const SizedBox.shrink();
            }
            final artists = groupTracksByArtist(tracks, l10n);
            final albums = groupTracksByAlbum(tracks, l10n);
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _GlassFilterChip(
                    label: '${l10n.searchFilterSongs} • ${tracks.length}',
                    selected: filter == DeviceFilter.songs,
                    onSelected: () => onFilterChanged(DeviceFilter.songs),
                  ),
                  _GlassFilterChip(
                    label: '${l10n.searchFilterArtists} • ${artists.length}',
                    selected: filter == DeviceFilter.artists,
                    onSelected: () => onFilterChanged(DeviceFilter.artists),
                  ),
                  _GlassFilterChip(
                    label: '${l10n.searchFilterAlbums} • ${albums.length}',
                    selected: filter == DeviceFilter.albums,
                    onSelected: () => onFilterChanged(DeviceFilter.albums),
                  ),
                ],
              ),
            );
          },
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Play all/shuffle bar for the songs tab.
class DeviceSongsPlayAllBar extends StatelessWidget {
  const DeviceSongsPlayAllBar({
    super.key,
    required this.deviceAsync,
    required this.query,
    required this.onPlayQueue,
  });

  final AsyncValue<List<Track>> deviceAsync;
  final String query;
  final void Function(List<Track> queue) onPlayQueue;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: deviceAsync.when(
          data: (tracks) {
            if (tracks.isEmpty) {
              return const SizedBox.shrink();
            }
            final filtered = filterTracksByQuery(tracks, query);
            if (filtered.isEmpty) {
              return const SizedBox.shrink();
            }
            return Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                ElevatedButton.icon(
                  icon: const Icon(Icons.play_arrow, size: 20),
                  label: Text(l10n.commonPlayAll),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: t.accent,
                    foregroundColor: t.onAccent,
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                  ),
                  onPressed: () => onPlayQueue(filtered),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.shuffle, size: 18),
                  label: Text(l10n.commonShuffle),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.textPrimary,
                    side: BorderSide(color: t.border),
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                  ),
                  onPressed: () {
                    final shuffled = List<Track>.of(filtered)..shuffle();
                    onPlayQueue(shuffled);
                  },
                ),
              ],
            );
          },
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Device filter chip on the v3 chip tokens. Chips never blur (§0.2).
class _GlassFilterChip extends StatelessWidget {
  const _GlassFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final glass = AppGlass.of(context);
    final t = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onSelected(),
        backgroundColor: glass.chipSubtleFill,
        selectedColor: glass.chipSelectedFill,
        labelStyle: TextStyle(
          color: selected ? t.textPrimary : t.textSecondary,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        ),
        side: BorderSide(
          color: selected ? glass.chipSelectedBorder : glass.chipSubtleBorder,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.full),
        ),
      ),
    );
  }
}
