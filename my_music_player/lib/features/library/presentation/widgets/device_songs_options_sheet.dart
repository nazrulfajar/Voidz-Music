import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/widgets/app_snackbar.dart';
import '../../../../shared/widgets/app_track_options_sheet.dart';
import '../../../player/presentation/providers/player_controller.dart';
import 'device_songs_helpers.dart';

/// Track actions for a device song — play, add to queue, play next — shown
/// through the shared options sheet (design spec #6), with the technical
/// metadata (format/bitrate/size/duration and the local path) as its footer.
///
/// Queue confirmations go through [AppSnackbar] with the screen context, so
/// they keep floating above the measured app chrome after the sheet pops.
void showDeviceSongsOptions(
  BuildContext context,
  WidgetRef ref,
  Track track,
  List<Track> queue,
) {
  final l10n = AppLocalizations.of(context);
  final controller = ref.read(playerControllerProvider.notifier);
  showAppTrackOptionsSheet(
    context,
    actions: [
      AppTrackOptionAction(
        icon: Icons.play_arrow,
        label: l10n.commonPlay,
        onTap: () => controller.playTrack(track, queue: queue),
      ),
      AppTrackOptionAction(
        icon: Icons.queue_music,
        label: l10n.deviceSongsAddToQueue,
        onTap: () {
          controller.addToQueue(track);
          AppSnackbar.showSuccess(context, l10n.deviceSongsAddedToQueue);
        },
      ),
      AppTrackOptionAction(
        icon: Icons.skip_next,
        label: l10n.deviceSongsPlayNext,
        onTap: () {
          controller.addToQueue(track, playNext: true);
          AppSnackbar.showSuccess(context, l10n.deviceSongsWillPlayNext);
        },
      ),
    ],
    footer: _DeviceSongMetadataFooter(track: track),
  );
}

class _DeviceSongMetadataFooter extends StatelessWidget {
  const _DeviceSongMetadataFooter({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    final hasMetadata = track.bitrateKbps != null ||
        track.audioFormat != null ||
        track.fileSizeBytes != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasMetadata)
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
                color: tokens.raised,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.high_quality,
                    size: 14,
                    color: tokens.textMuted,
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
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: tokens.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ListTile(
          leading: Icon(Icons.folder_open, color: tokens.textMuted),
          title: Text(
            track.localAudioPath ?? '',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: tokens.textSecondary),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
