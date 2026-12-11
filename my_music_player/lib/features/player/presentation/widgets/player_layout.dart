import 'package:flutter/material.dart';

/// Responsive geometry for the player (docs/DESIGN_SYSTEM.md).
class PlayerLayout {
  const PlayerLayout._();

  /// Landscape width at which artwork and controls sit side by side.
  static const double twoPaneMinWidth = 600.0;

  static const double artworkMin = 160.0;
  static const double artworkMax = 312.0;
  static const double landscapeArtworkMax = 288.0;

  /// Vertical space reserved for header, metadata, seek and transport.
  static const double artworkReservedHeight = 450.0;

  static const double horizontalInset = 16.0;
  static const double metadataInset = 24.0;
  static const double twoPaneInset = 24.0;
  static const double playButtonSize = 76.0;

  /// Decorative glass halo painted outside the 76dp play target.
  static const double playHaloSize = playButtonSize + 8;
  static const double secondaryControlSize = 48.0;

  /// Five transport controls must fit without shrinking a touch target.
  static const double controlsMinWidth =
      playButtonSize + secondaryControlSize * 4;
}

/// Reduced-motion aware duration: zero when animations are disabled.
Duration playerMotion(BuildContext context, int milliseconds) {
  return MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : Duration(milliseconds: milliseconds);
}
