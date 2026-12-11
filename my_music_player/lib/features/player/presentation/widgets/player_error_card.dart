import 'package:flutter/material.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';

/// Playback-failure card with a retry action.
class PlayerPlaybackErrorCard extends StatelessWidget {
  const PlayerPlaybackErrorCard(
      {super.key, required this.onRetry, this.failure});

  final VoidCallback onRetry;
  final Failure? failure;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 88),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.space4,
        vertical: AppSpacing.space3,
      ),
      decoration: BoxDecoration(
        color: t.raised,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.focusedBorder),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 20,
            color: t.textPrimary,
          ),
          const SizedBox(width: AppSpacing.space3),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.playerPlaybackFailed,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  failure is NetworkFailure
                      ? l10n.playerNetworkUnavailable
                      : l10n.playerStreamUnavailable,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: t.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.space2),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: t.accent,
              foregroundColor: t.onAccent,
              minimumSize: const Size(100, 48),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.space4,
                vertical: AppSpacing.space2,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
            child: Text(
              l10n.playerRetry,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: t.onAccent,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
