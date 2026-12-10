import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../l10n/app_localizations.dart';
import '../domain/entities/track.dart';
import '../../features/library/presentation/widgets/add_to_playlist_sheet.dart';

enum _TrackOption { addToPlaylist, remove }

/// Shared track options menu used by every track list (design spec #6, M4).
///
/// The add-to-playlist action is always present; a caller that owns a removal
/// action passes [onRemove]. The menu keeps the established 48dp target, the
/// per-screen tooltip, and the raised token surface.
class AppTrackOptionsMenu extends StatelessWidget {
  const AppTrackOptionsMenu({
    super.key,
    required this.track,
    this.onRemove,
    this.removeLabel,
    this.tooltip,
    this.icon = Icons.more_vert,
    this.iconSize = 20,
  });

  final Track track;
  final VoidCallback? onRemove;
  final String? removeLabel;
  final String? tooltip;
  final IconData icon;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      width: 48,
      height: 48,
      child: PopupMenuButton<_TrackOption>(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: iconSize, color: tokens.textSecondary),
        color: tokens.raised,
        position: PopupMenuPosition.under,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        onSelected: (value) {
          switch (value) {
            case _TrackOption.addToPlaylist:
              showAddToPlaylistSheet(context, track: track);
            case _TrackOption.remove:
              onRemove?.call();
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem<_TrackOption>(
            value: _TrackOption.addToPlaylist,
            child: Text(
              l10n.browseAddToPlaylist,
              style: TextStyle(color: tokens.textPrimary),
            ),
          ),
          if (onRemove != null)
            PopupMenuItem<_TrackOption>(
              value: _TrackOption.remove,
              child: Text(
                removeLabel ?? l10n.playlistDetailRemoveTrack,
                style: TextStyle(color: tokens.textPrimary),
              ),
            ),
        ],
      ),
    );
  }
}
