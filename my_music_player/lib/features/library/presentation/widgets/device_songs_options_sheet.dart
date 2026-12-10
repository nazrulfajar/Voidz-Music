import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../player/presentation/providers/player_controller.dart';
import 'device_songs_helpers.dart';

/// Track actions sheet for a device song: play, enqueue, play next, metadata.
void showDeviceSongsOptions(
  BuildContext context,
  WidgetRef ref,
  Track track,
  List<Track> queue,
) {
  final t = AppColors.of(context);
  final l10n = AppLocalizations.of(context);
  showModalBottomSheet(
    context: context,
    backgroundColor: t.panel,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
    ),
    builder: (ctx) {
      final tt = AppColors.of(ctx);
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: AppSpacing.sm),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: tt.raised,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              ListTile(
                leading: Icon(Icons.play_arrow, color: tt.textPrimary),
                title: Text(
                  l10n.commonPlay,
                  style: TextStyle(color: tt.textPrimary),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  ref
                      .read(playerControllerProvider.notifier)
                      .playTrack(track, queue: queue);
                },
              ),
              ListTile(
                leading: Icon(Icons.queue_music, color: tt.textPrimary),
                title: Text(
                  l10n.deviceSongsAddToQueue,
                  style: TextStyle(color: tt.textPrimary),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  ref.read(playerControllerProvider.notifier).addToQueue(track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.deviceSongsAddedToQueue)),
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.skip_next, color: tt.textPrimary),
                title: Text(
                  l10n.deviceSongsPlayNext,
                  style: TextStyle(color: tt.textPrimary),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  ref
                      .read(playerControllerProvider.notifier)
                      .addToQueue(track, playNext: true);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n.deviceSongsWillPlayNext),
                    ),
                  );
                },
              ),
              if (track.bitrateKbps != null ||
                  track.audioFormat != null ||
                  track.fileSizeBytes != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 4,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: tt.raised,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.high_quality,
                          size: 14,
                          color: tt.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            [
                              if (track.audioFormat != null)
                                track.audioFormat!.toUpperCase(),
                              if (track.bitrateKbps != null)
                                '${track.bitrateKbps} kbps',
                              if (track.fileSizeBytes != null)
                                formatFileSize(track.fileSizeBytes),
                              formatTrackDuration(track.durationMs),
                            ].join(' • '),
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: tt.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ListTile(
                leading: Icon(Icons.folder_open, color: tt.textMuted),
                title: Text(
                  track.localAudioPath ?? '',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: tt.textSecondary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
      );
    },
  );
}
