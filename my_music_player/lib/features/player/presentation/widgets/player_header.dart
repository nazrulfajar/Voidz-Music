import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/providers/add_to_playlist_provider.dart';
import '../../../../shared/widgets/app_back_button.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/domain/entities/track.dart';
import 'player_layout.dart';
import 'sleep_timer_sheet.dart';

/// 48dp chrome button for the player header / title row.
class PlayerGlassIconButton extends StatelessWidget {
  const PlayerGlassIconButton({
    super.key,
    required this.iconKey,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    required this.quality,
    this.iconSize = 20,
  });

  final Key iconKey;
  final IconData icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final GlassQuality quality;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    const size = PlayerLayout.secondaryControlSize;
    return SizedBox(
      key: iconKey,
      width: size,
      height: size,
      child: GlassSurface.chrome(
        quality: quality,
        borderRadius: BorderRadius.circular(AppRadius.full),
        child: AppIconButton(
          icon: icon,
          semanticLabel: semanticLabel,
          onPressed: onPressed,
          iconSize: iconSize,
          size: size,
          filled: false,
        ),
      ),
    );
  }
}

/// Player header: close button, playing-from label, and overflow menu.
class PlayerHeader extends ConsumerWidget {
  const PlayerHeader({
    super.key,
    required this.track,
    required this.tokens,
    required this.headerQuality,
    required this.onAlbumTap,
  });

  final Track track;
  final AppColorTokens tokens;
  final GlassQuality headerQuality;
  final VoidCallback? onAlbumTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        SizedBox.square(
          key: const Key('player-back-glass'),
          dimension: PlayerLayout.secondaryControlSize,
          child: GlassSurface.chrome(
            quality: headerQuality,
            borderRadius: BorderRadius.circular(AppRadius.full),
            child: AppBackButton(
              variant: AppBackVariant.plain,
              semanticLabel: l10n.playerClose,
              fallbackLocation: '/',
              icon: Icons.keyboard_arrow_down_rounded,
              iconSize: 22,
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.playerPlayingFrom,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: tokens.textSecondary,
                      letterSpacing: 1.2,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                track.source.name.toUpperCase(),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ],
          ),
        ),
        MenuAnchor(
          style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(tokens.panel),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
            ),
          ),
          menuChildren: [
            MenuItemButton(
              onPressed: () => showSleepTimerSheet(context),
              child: Text(
                l10n.playerSleepTimer,
                style: TextStyle(color: tokens.textPrimary),
              ),
            ),
            MenuItemButton(
              onPressed: () => ref
                  .read(addToPlaylistLauncherProvider)
                  ?.call(context, track: track),
              child: Text(
                l10n.playlistAddSheetTitle,
                style: TextStyle(color: tokens.textPrimary),
              ),
            ),
            if (track.album?.isNotEmpty ?? false)
              MenuItemButton(
                onPressed: onAlbumTap,
                child: Text(
                  track.album!,
                  style: TextStyle(color: tokens.textPrimary),
                ),
              ),
          ],
          builder: (context, controller, child) {
            return PlayerGlassIconButton(
              iconKey: const Key('player-more-glass'),
              icon: Icons.more_horiz,
              semanticLabel: l10n.commonMoreOptions,
              iconSize: 20,
              quality: headerQuality,
              onPressed: () {
                if (controller.isOpen) {
                  controller.close();
                } else {
                  controller.open();
                }
              },
            );
          },
        ),
      ],
    );
  }
}
