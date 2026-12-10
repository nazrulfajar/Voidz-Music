import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_glass.dart';
import '../../core/theme/app_radius.dart';
import 'app_icon_button.dart';
import 'glass_surface.dart';

/// Visual treatment of [AppBackButton].
enum AppBackVariant {
  /// 48dp raised circle, matching the default [AppIconButton].
  raised,

  /// Frosted glass chrome around a borderless icon (detail hero headers).
  glass,

  /// Borderless icon for surfaces that already paint their own chrome.
  plain,
}

/// Single back control for every detail surface (design spec #6, M3/M12).
///
/// Always 48dp, always labelled. Navigation is explicit: a caller override
/// wins, otherwise it pops when possible and falls back to [fallbackLocation]
/// for deep links that have no history to pop.
class AppBackButton extends StatelessWidget {
  const AppBackButton({
    super.key,
    required this.semanticLabel,
    this.fallbackLocation,
    this.onPressed,
    this.variant = AppBackVariant.raised,
    this.icon = Icons.arrow_back_rounded,
    this.iconSize = 20,
  }) : assert(
          onPressed != null || fallbackLocation != null,
          'Provide onPressed or a safe fallbackLocation',
        );

  final String semanticLabel;

  /// Safe destination when the route was opened directly (no history).
  final String? fallbackLocation;

  /// Explicit handler; takes precedence over pop/fallback.
  final VoidCallback? onPressed;

  final AppBackVariant variant;
  final IconData icon;
  final double iconSize;

  void _handle(BuildContext context) {
    final override = onPressed;
    if (override != null) {
      override();
      return;
    }
    if (context.canPop()) {
      context.pop();
      return;
    }
    final fallback = fallbackLocation;
    if (fallback != null) context.go(fallback);
  }

  @override
  Widget build(BuildContext context) {
    final button = AppIconButton(
      icon: icon,
      semanticLabel: semanticLabel,
      iconSize: iconSize,
      filled: variant == AppBackVariant.raised,
      onPressed: () => _handle(context),
    );

    if (variant != AppBackVariant.glass) return button;
    return GlassSurface.chrome(
      quality: GlassQuality.frosted,
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: button,
    );
  }
}
