import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_artwork.dart';
import '../../../../shared/domain/entities/track.dart';
import 'player_layout.dart';

/// Artwork with its decorative glass halo ring and double-tap-to-like.
class PlayerArtwork extends StatelessWidget {
  const PlayerArtwork({
    super.key,
    required this.track,
    required this.size,
    required this.onDoubleTap,
  });

  final Track track;
  final double size;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: OverflowBox(
              minWidth: size + AppSpacing.space12,
              maxWidth: size + AppSpacing.space12,
              minHeight: size + AppSpacing.space12,
              maxHeight: size + AppSpacing.space12,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.space2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppGlass.of(context).chrome.border),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppGlass.of(context).chrome.border,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: playerMotion(context, 300),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
                child: child,
              ),
            );
          },
          child: DoubleTapArtwork(
            key: ValueKey('player-artwork-${track.sourceId}'),
            track: track,
            size: size,
            onDoubleTap: onDoubleTap,
          ),
        ),
      ],
    );
  }
}

/// Audio-format / bitrate badge shown under the artwork in portrait.
class PlayerQualityBadge extends StatelessWidget {
  const PlayerQualityBadge(
      {super.key, required this.track, required this.tokens});

  final Track track;
  final AppColorTokens tokens;

  static bool hasQuality(Track track) =>
      (track.audioFormat?.trim().isNotEmpty ?? false) ||
      (track.bitrateKbps ?? 0) > 0;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 27),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.space4,
        vertical: AppSpacing.space1,
      ),
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: tokens.qualityOutline),
      ),
      child: Text(
        [
          if ((track.bitrateKbps ?? 0) > 0) '${track.bitrateKbps} kbps',
          if (track.audioFormat?.trim().isNotEmpty ?? false)
            track.audioFormat!.trim().toUpperCase(),
        ].join(' · '),
        style: Theme.of(context).textTheme.labelSmall,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class DoubleTapArtwork extends StatefulWidget {
  const DoubleTapArtwork({
    super.key,
    required this.track,
    required this.size,
    required this.onDoubleTap,
  });

  final Track track;
  final double size;
  final VoidCallback onDoubleTap;

  @override
  State<DoubleTapArtwork> createState() => _DoubleTapArtworkState();
}

class _DoubleTapArtworkState extends State<DoubleTapArtwork>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.2)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 50,
      ),
      TweenSequenceItem(
        tween:
            Tween(begin: 1.2, end: 1.0).chain(CurveTween(curve: Curves.easeIn)),
        weight: 20,
      ),
      TweenSequenceItem(
        tween:
            Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeIn)),
        weight: 30,
      ),
    ]).animate(_controller);

    _opacityAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween:
            Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeIn)),
        weight: 20,
      ),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 50),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 30,
      ),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    widget.onDoubleTap();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0;
      return;
    }
    _controller.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    return Semantics(
      image: true,
      label: l10n.playerArtworkSemantics(widget.track.title),
      child: ExcludeSemantics(
        child: GestureDetector(
          onDoubleTap: _handleDoubleTap,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AppArtwork(
                localPath: widget.track.localThumbnailPath,
                imageUrl: widget.track.thumbnailUrl,
                size: widget.size,
                radius: AppRadius.x4xl,
                border: true,
              ),
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  if (_controller.isDismissed) return const SizedBox.shrink();
                  return Transform.scale(
                    scale: _scaleAnimation.value,
                    child: Opacity(
                      opacity: _opacityAnimation.value,
                      child: Icon(
                        Icons.favorite,
                        color: t.textPrimary,
                        size: 120,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
