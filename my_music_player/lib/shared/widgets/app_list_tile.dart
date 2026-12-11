import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_sizes.dart';
import '../../core/theme/app_spacing.dart';
import '../../l10n/app_localizations.dart';
import 'app_artwork.dart';

/// Single source of truth for track rows across the app.
///
/// The row uses [AppArtwork], keeps the design-system minimum height, and grows
/// when text scaling needs more space. Callers own the surrounding surface so
/// glass/material recipes stay explicit at the screen boundary.
class AppTrackTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? thumbnailUrl;
  final String? localThumbnailPath;
  final bool isPlaying;
  final bool isCached;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Widget? leadingCustom;
  final double artworkSize;
  final double minHeight;
  final EdgeInsetsGeometry contentPadding;
  final BorderRadius borderRadius;
  final Key? artworkKey;
  final String? semanticLabel;
  final bool showNowPlaying;

  /// Opt-in for device-song rows: at large text scale (>1.4, the codebase
  /// large-text threshold) the title may wrap instead of ellipsizing on
  /// one line. Normal scale and the default keep the one-line layout.
  final bool wrapTitleAtLargeTextScale;

  /// Opt-in for device-song rows: render the now-playing badge beneath
  /// the title instead of in the trailing slot, so the visible label
  /// never starves the title at large text scale. Default keeps the
  /// trailing badge used by every other row.
  final bool nowPlayingBelowTitle;

  const AppTrackTile({
    super.key,
    required this.title,
    required this.subtitle,
    this.thumbnailUrl,
    this.localThumbnailPath,
    this.isPlaying = false,
    this.isCached = false,
    this.trailing,
    this.onTap,
    this.leadingCustom,
    this.artworkSize = 48,
    this.minHeight = AppSizes.trackRowHeight,
    this.contentPadding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.space3,
    ),
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadius.md)),
    this.artworkKey,
    this.semanticLabel,
    this.showNowPlaying = true,
    this.wrapTitleAtLargeTextScale = false,
    this.nowPlayingBelowTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final leading = leadingCustom ??
        AppArtwork(
          key: artworkKey,
          localPath: localThumbnailPath,
          imageUrl: thumbnailUrl,
          size: artworkSize,
          radius: AppRadius.md,
        );
    final placeBadgeBelowTitle =
        nowPlayingBelowTitle && isPlaying && showNowPlaying;
    final hasStatusTrailing = trailing != null ||
        (isPlaying && showNowPlaying && !placeBadgeBelowTitle);
    final statusTrailing = hasStatusTrailing
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isPlaying && showNowPlaying && !placeBadgeBelowTitle) ...[
                const NowPlayingBadge(),
                const SizedBox(width: AppSpacing.space2),
              ],
              if (trailing != null) trailing!,
            ],
          )
        : null;
    final excludeTextSemantics = semanticLabel != null;
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    // Wrapped cap still ellipsizes very long titles; three lines give
    // word-break headroom in the narrowest (options-button) row.
    final titleMaxLines = wrapTitleAtLargeTextScale && largeText ? 3 : 1;

    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            contentPadding: contentPadding,
            minVerticalPadding: 0,
            minLeadingWidth: artworkSize,
            shape: RoundedRectangleBorder(borderRadius: borderRadius),
            tileColor: isPlaying ? t.raised : null,
            hoverColor: t.well,
            leading: SizedBox(
              width: artworkSize,
              height: artworkSize,
              child: leading,
            ),
            title: Row(
              children: [
                Expanded(
                  child: ExcludeSemantics(
                    excluding: excludeTextSemantics,
                    child: Text(
                      title,
                      maxLines: titleMaxLines,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight:
                            isPlaying ? FontWeight.w600 : FontWeight.w500,
                        color: isPlaying ? t.accent : t.textPrimary,
                      ),
                    ),
                  ),
                ),
                if (isCached) ...[
                  const SizedBox(width: AppSpacing.xxs),
                  Semantics(
                    container: true,
                    label: l10n.commonDownloaded,
                    child: ExcludeSemantics(
                      child: Icon(
                        Icons.offline_pin,
                        color: t.textSecondary,
                        size: 14,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: ExcludeSemantics(
              excluding: excludeTextSemantics,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (placeBadgeBelowTitle) ...[
                    const NowPlayingBadge(shrinkText: true),
                    const SizedBox(height: AppSpacing.xxs),
                  ],
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: t.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            trailing: statusTrailing,
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}

/// Equalizer icon plus a visible "Now playing" label.
///
/// The icon is decorative and carries no semantics of its own; the badge is
/// announced once as a status. The icon is static, so reduced-motion users see
/// the same non-animated affordance (`DESIGN_SYSTEM.md` §10).
class NowPlayingBadge extends StatelessWidget {
  const NowPlayingBadge({super.key, this.shrinkText = false});

  /// Allow the label to ellipsize to the available width (bounded-column
  /// placement beneath a title). Trailing placement lays the badge out
  /// unbounded, where a flexible label would be an unbounded-flex error.
  final bool shrinkText;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final labelText = Text(
      l10n.commonNowPlaying,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: t.textSecondary,
          ),
    );
    return Semantics(
      container: true,
      label: l10n.commonNowPlaying,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.equalizer,
              size: 14,
              color: t.textPrimary,
            ),
          ),
          const SizedBox(width: AppSpacing.xxs),
          if (shrinkText) Flexible(child: labelText) else labelText,
        ],
      ),
    );
  }
}

/// Horizontal card 140×140 dipakai di artist albums/playlists — juga single
/// source.
class AppHorizontalCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? thumbnailUrl;
  final IconData fallbackIcon;
  final VoidCallback onTap;

  const AppHorizontalCard({
    super.key,
    required this.title,
    this.subtitle,
    this.thumbnailUrl,
    this.fallbackIcon = Icons.album,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 140,
        margin: const EdgeInsets.only(right: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                color: t.raised,
                borderRadius: BorderRadius.circular(AppRadius.md),
                image: thumbnailUrl != null
                    ? DecorationImage(
                        image: CachedNetworkImageProvider(thumbnailUrl!),
                        fit: BoxFit.cover,
                      )
                    : null,
              ),
              child: thumbnailUrl == null
                  ? Icon(fallbackIcon, size: 40, color: t.textSecondary)
                  : null,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    theme.textTheme.bodySmall?.copyWith(color: t.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}
