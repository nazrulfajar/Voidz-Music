import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/glass_surface.dart';
import 'sleep_timer_sheet.dart';

/// Bottom dock: lyrics, queue, and sleep timer actions.
class PlayerDock extends StatelessWidget {
  const PlayerDock({
    super.key,
    required this.tokens,
    required this.glassQuality,
    required this.queueLength,
    required this.onLyricsTap,
    required this.onQueueTap,
  });

  final AppColorTokens tokens;
  final GlassQuality glassQuality;
  final int queueLength;
  final VoidCallback onLyricsTap;
  final VoidCallback onQueueTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return GlassSurface.chrome(
      key: const Key('player-dock-glass'),
      quality: glassQuality,
      borderRadius: BorderRadius.circular(AppRadius.x4xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _DockItem(
                  icon: Icons.lyrics_outlined,
                  label: l10n.playerDockLyrics,
                  color: tokens.textSecondary,
                  onTap: onLyricsTap,
                ),
              ),
              Expanded(
                child: _DockItem(
                  icon: Icons.queue_music_rounded,
                  label: l10n.playerDockQueue(queueLength),
                  color: tokens.textSecondary,
                  onTap: onQueueTap,
                ),
              ),
              Expanded(
                child: _DockItem(
                  icon: Icons.timer_outlined,
                  label: l10n.playerDockTimer,
                  color: tokens.textSecondary,
                  onTap: () => showSleepTimerSheet(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: true,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.x4xl),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.space2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: AppSpacing.space2),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: color,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
