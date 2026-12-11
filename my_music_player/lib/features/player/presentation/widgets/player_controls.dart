import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_icon_button.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/playback/player_state.dart';
import '../providers/player_controller.dart';
import 'player_layout.dart';

/// Transport controls: shuffle, previous, play/pause, next, repeat.
class PlayerControls extends ConsumerWidget {
  const PlayerControls({
    super.key,
    required this.playerState,
    required this.tokens,
    required this.glassQuality,
    this.horizontalPadding = 0,
  });

  final PlayerState playerState;
  final AppColorTokens tokens;
  final GlassQuality glassQuality;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final canShuffle = playerState.currentQueue.length > 1;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: Icon(
              Icons.shuffle,
              size: 21,
              semanticLabel: l10n.commonShuffle,
              color: playerState.isShuffleEnabled
                  ? tokens.textPrimary
                  : tokens.textInactive,
            ),
            onPressed: canShuffle
                ? () {
                    ref.read(playerControllerProvider.notifier).toggleShuffle();
                  }
                : null,
          ),
          AppIconButton(
            icon: Icons.skip_previous_rounded,
            semanticLabel: l10n.playerPrevious,
            iconSize: 28,
            filled: false,
            onPressed: () {
              ref.read(playerControllerProvider.notifier).playPrevious();
            },
          ),
          _PlayerPlayButton(
            playerState: playerState,
            tokens: tokens,
            glassQuality: glassQuality,
          ),
          AppIconButton(
            icon: Icons.skip_next_rounded,
            semanticLabel: l10n.playerNext,
            iconSize: 28,
            filled: false,
            onPressed: () {
              ref.read(playerControllerProvider.notifier).playNext();
            },
          ),
          IconButton(
            icon: Icon(
              playerState.loopMode == RepeatMode.one
                  ? Icons.repeat_one
                  : Icons.repeat,
              size: 21,
              semanticLabel: playerState.loopMode == RepeatMode.one
                  ? l10n.playerRepeatOne
                  : l10n.playerRepeat,
              color: playerState.loopMode != RepeatMode.off
                  ? tokens.textPrimary
                  : tokens.textInactive,
            ),
            onPressed: () {
              ref.read(playerControllerProvider.notifier).toggleRepeat();
            },
          ),
        ],
      ),
    );
  }
}

/// Accent play/pause button with a decorative glass halo.
///
/// The halo is 84dp and paints 4dp outside the 76dp semantics box through
/// [OverflowBox], so geometry and the 48dp target stay unchanged.
class _PlayerPlayButton extends ConsumerWidget {
  const _PlayerPlayButton({
    required this.playerState,
    required this.tokens,
    required this.glassQuality,
  });

  final PlayerState playerState;
  final AppColorTokens tokens;
  final GlassQuality glassQuality;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isPlaying = playerState.isPlaying;
    final label = isPlaying ? l10n.playerPause : l10n.commonPlay;

    void toggle() =>
        ref.read(playerControllerProvider.notifier).togglePlayPause();

    return Semantics(
      button: true,
      label: label,
      onTap: toggle,
      child: ExcludeSemantics(
        child: SizedBox(
          width: PlayerLayout.playButtonSize,
          height: PlayerLayout.playButtonSize,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              OverflowBox(
                minWidth: PlayerLayout.playHaloSize,
                maxWidth: PlayerLayout.playHaloSize,
                minHeight: PlayerLayout.playHaloSize,
                maxHeight: PlayerLayout.playHaloSize,
                child: AnimatedScale(
                  scale: isPlaying ? 1 : 0.94,
                  duration: playerMotion(context, 300),
                  curve: Curves.easeOut,
                  child: GlassSurface.chrome(
                    key: const Key('player-play-halo'),
                    quality: glassQuality,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                ),
              ),
              SizedBox(
                width: PlayerLayout.playButtonSize,
                height: PlayerLayout.playButtonSize,
                child: IconButton(
                  icon: AnimatedSwitcher(
                    duration: playerMotion(context, 200),
                    transitionBuilder: (child, animation) {
                      return ScaleTransition(
                        scale: animation,
                        child: FadeTransition(
                          opacity: animation,
                          child: child,
                        ),
                      );
                    },
                    child: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      key: ValueKey(isPlaying),
                      size: 36,
                      color: tokens.onAccent,
                    ),
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: tokens.accent,
                    foregroundColor: tokens.onAccent,
                    fixedSize: const Size.square(
                      PlayerLayout.playButtonSize,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppRadius.playButton,
                      ),
                    ),
                  ),
                  onPressed: toggle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
