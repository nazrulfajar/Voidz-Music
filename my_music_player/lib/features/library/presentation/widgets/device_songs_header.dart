import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/widgets/app_back_button.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import 'device_songs_helpers.dart';

/// App bar of the device songs screen: drill-down title and summary, the
/// back control, and the rescan action.
class DeviceSongsHeader extends StatelessWidget {
  const DeviceSongsHeader({
    super.key,
    required this.deviceAsync,
    required this.hasDrill,
    required this.isAlbumDetail,
    required this.isArtistAlbums,
    required this.selectedArtist,
    required this.selectedAlbumKey,
    required this.isScanning,
    required this.onBack,
    required this.onRescan,
  });

  final AsyncValue<List<Track>> deviceAsync;
  final bool hasDrill;
  final bool isAlbumDetail;
  final bool isArtistAlbums;
  final String? selectedArtist;
  final String? selectedAlbumKey;
  final bool isScanning;
  final VoidCallback onBack;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: textScaler.scale(56),
      // Always explicit: drill-down pops inline via [onBack]; at root the
      // button pops or falls back to /library on cold deep links.
      leading: Center(
        child: AppBackButton(
          semanticLabel: l10n.commonBack,
          fallbackLocation: '/library',
          variant: AppBackVariant.plain,
          onPressed: hasDrill ? onBack : null,
        ),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAlbumDetail
                ? selectedAlbumKey!.split('|||').first
                : (selectedArtist ?? l10n.libraryDeviceSongs),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: t.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          deviceAsync.when(
            data: (tracks) {
              if (isAlbumDetail) {
                final list =
                    groupTracksByAlbum(tracks, l10n)[selectedAlbumKey] ?? [];
                if (list.isEmpty) return const SizedBox.shrink();
                final totalMs = list.fold<int>(0, (s, t) => s + t.durationMs);
                return Text(
                  '${l10n.commonSongCount(list.length)} • '
                  '${formatTotalDuration(totalMs, l10n)} • '
                  '${list.first.artist}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: t.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                );
              }
              if (isArtistAlbums) {
                final albumCount = groupTracksByAlbum(tracks, l10n)
                    .keys
                    .where((k) => k.split('|||').last == selectedArtist)
                    .length;
                final songCount =
                    tracks.where((t) => t.artist == selectedArtist).length;
                return Text(
                  '${l10n.commonAlbumCount(albumCount)} • '
                  '${l10n.commonSongCount(songCount)}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: t.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                );
              }
              int bytes = 0;
              for (final t in tracks) {
                bytes += t.fileSizeBytes ?? 0;
              }
              final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
              return Text(
                '${l10n.commonSongCount(tracks.length)} • $mb MB',
                style:
                    theme.textTheme.bodySmall?.copyWith(color: t.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
            },
            loading: () => Text(
              l10n.commonLoading,
              style:
                  theme.textTheme.bodySmall?.copyWith(color: t.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            error: (_, __) => const SizedBox.shrink(),
          ),
        ],
      ),
      actions: [
        if (isScanning)
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: t.accent,
              ),
            ),
          )
        else
          AppIconButton(
            icon: Icons.refresh,
            semanticLabel: l10n.deviceSongsRescan,
            filled: false,
            onPressed: () => onRescan,
          ),
      ],
    );
  }
}
