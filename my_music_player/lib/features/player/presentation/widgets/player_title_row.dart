import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../providers/player_controller.dart';
import 'player_header.dart';
import 'player_layout.dart';

/// Track title/artist row with the like button.
class PlayerTitleRow extends ConsumerWidget {
  const PlayerTitleRow({
    super.key,
    required this.track,
    required this.tokens,
    required this.headerQuality,
    required this.onArtistTap,
  });

  final Track track;
  final AppColorTokens tokens;
  final GlassQuality headerQuality;
  final VoidCallback onArtistTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: playerMotion(context, 300),
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.04),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: Column(
              key: ValueKey('player-meta-${track.sourceId}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 4),
                Semantics(
                  button: true,
                  label: l10n.playerArtistSemantics(track.artist),
                  onTap: onArtistTap,
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      onTap: onArtistTap,
                      child: Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(color: tokens.textSecondary),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        PlayerGlassIconButton(
          iconKey: const Key('player-like-glass'),
          icon: track.isLiked ? Icons.favorite : Icons.favorite_border,
          semanticLabel: track.isLiked ? l10n.playerUnlike : l10n.playerLike,
          iconSize: 21,
          quality: headerQuality,
          onPressed: () {
            ref.read(playerControllerProvider.notifier).toggleLike();
          },
        ),
      ],
    );
  }
}
