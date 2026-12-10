import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/glass_surface.dart';

/// Blurred search field of the device songs screen.
class DeviceSongsSearchBar extends StatelessWidget {
  const DeviceSongsSearchBar({
    super.key,
    required this.hasDrill,
    required this.onChanged,
  });

  final bool hasDrill;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: GlassSurface.card(
          key: const Key('device-songs-search-glass'),
          quality: GlassQuality.blurred,
          borderRadius: BorderRadius.circular(AppRadius.full),
          child: TextField(
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hasDrill
                  ? l10n.deviceSongsSearchInList
                  : l10n.deviceSongsSearchHint,
              hintStyle: TextStyle(color: t.textMuted),
              prefixIcon: Icon(Icons.search, color: t.textMuted),
              filled: false,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.full),
                borderSide: BorderSide.none,
              ),
            ),
            style: TextStyle(color: t.textPrimary),
          ),
        ),
      ),
    );
  }
}

/// Frosted banner shown when the last device scan failed.
class DeviceSongsScanErrorBanner extends StatelessWidget {
  const DeviceSongsScanErrorBanner({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: GlassSurface.card(
          key: const Key('device-songs-scan-error-glass'),
          quality: GlassQuality.frosted,
          borderRadius: BorderRadius.circular(AppRadius.md),
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              Icon(
                Icons.error_outline,
                color: t.textPrimary,
                size: 20,
                semanticLabel: l10n.commonError,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  l10n.deviceSongsScanFailed,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: t.textPrimary),
                ),
              ),
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  foregroundColor: t.textPrimary,
                  minimumSize: const Size(48, 48),
                ),
                child: Text(l10n.commonTryAgain),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
