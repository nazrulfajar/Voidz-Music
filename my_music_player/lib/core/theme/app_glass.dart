import 'package:flutter/material.dart';

import 'app_shadows.dart';

/// Glass render quality ladder from `docs/DESIGN_SYSTEM.md` §0.7.
///
/// Escalate one step at a time when a screen misses its frame budget:
/// blurred chrome -> blurred cards -> frosted cards/rows -> opaque chrome.
enum GlassQuality {
  /// Translucent tint over a [BackdropFilter]. Production cap: 2-3 blurred
  /// layers per screen.
  blurred,

  /// No backdrop filter. The tint is composited over the opaque v2 panel so
  /// text keeps its contrast on low-end devices.
  frosted,

  /// Opaque v2 panel plus a glass border. Lowest-cost fallback.
  opaque;

  /// Whether this quality paints a backdrop blur.
  bool get blurEnabled => this == GlassQuality.blurred;
}

/// One glass recipe: its translucent fill, border and blur signature.
///
/// Values are copied verbatim from `docs/DESIGN_SYSTEM.md` §0.2. Do not round
/// the blur sigma or replace it with a "close enough" value.
@immutable
class GlassRecipe {
  const GlassRecipe({
    required this.fill,
    required this.border,
    required this.blurSigma,
    required this.shadow,
  });

  final Color fill;
  final Color border;

  /// `backgroundBlur` radius from the board.
  final double blurSigma;
  final List<BoxShadow> shadow;

  /// Opaque approximation used by [GlassQuality.frosted].
  ///
  /// Blending the tint over the v2 panel keeps the recipe recognisable while
  /// removing the backdrop filter, so the result stays readable over content.
  Color frostedFill(Color base) => Color.alphaBlend(fill, base);
}

/// Glass material tokens from `docs/DESIGN_SYSTEM.md` §0.2.
///
/// Dark values are verified against the `08 · Glass direction — Logo_White`
/// board. Light completed its device contrast audit (#6) on Vivo in
/// normal light: the final 90%/95% fills improved rendered separation
/// (shortcut 1.05->1.10:1, mini-player 1.19->1.25:1) and secondary
/// text held AA (Home 6.78:1, Search 6.72:1, mini-player 5.85:1);
/// at 9ca8422 the same device measured Recap album 4.4188->8.9392:1
/// and artist 7.4787->12.7649:1. Both palettes are certified.
@immutable
class AppGlassTokens {
  const AppGlassTokens({
    required this.backgroundBase,
    required this.gradientStops,
    required this.bloomWhite,
    required this.bloomCold,
    required this.card,
    required this.chrome,
    required this.chipSelectedFill,
    required this.chipSelectedBorder,
    required this.chipSubtleFill,
    required this.chipSubtleBorder,
    required this.statusSuccess,
    required this.statusWarning,
    required this.statusError,
    required this.statusInfo,
    required this.provisional,
  });

  /// Scaffold colour behind the gradient.
  final Color backgroundBase;

  /// Vertical gradient stops, top to bottom (§0.4).
  final List<Color> gradientStops;

  /// White radial bloom; render centre -> transparent.
  final Color bloomWhite;

  /// Cold-neutral radial bloom; render centre -> transparent.
  final Color bloomCold;

  /// Recipe for content cards.
  final GlassRecipe card;

  /// Recipe for floating chrome (mini-player, nav, dock, floating buttons).
  final GlassRecipe chrome;

  /// Selected filter chip fill. Chips never blur (§0.2 state & ornament).
  final Color chipSelectedFill;

  /// Selected filter chip 1px border.
  final Color chipSelectedBorder;

  /// Unselected / recent-search chip fill. No blur.
  final Color chipSubtleFill;

  /// Unselected / recent-search chip 1px border.
  final Color chipSubtleBorder;

  /// Semantic status colours. Use with icon + label, never as chrome/accent.
  final Color statusSuccess;
  final Color statusWarning;
  final Color statusError;
  final Color statusInfo;

  /// True when the token set has not completed its device contrast audit.
  final bool provisional;

  /// Background gradient resolved from [gradientStops].
  LinearGradient get backgroundGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: gradientStops,
      );
}

/// Resolves glass tokens for the active theme.
class AppGlass {
  const AppGlass._();

  /// Production cap from §0.7: count layers, not cards.
  static const int maxBlurLayersPerScreen = 3;

  /// Hard sigma ceiling from §0.7.
  static const double maxBlurSigma = 26;

  // -------------------------------------------------------------------------
  // Dark - verified on board 08.
  // -------------------------------------------------------------------------

  static const AppGlassTokens dark = AppGlassTokens(
    backgroundBase: Color(0xFF080808),
    gradientStops: <Color>[
      Color(0xFF151B24),
      Color(0xFF0A0D12),
      Color(0xFF050506),
    ],
    bloomWhite: Color(0x24FFFFFF),
    bloomCold: Color(0x2A9FB7C9),
    card: GlassRecipe(
      fill: Color(0x10FFFFFF),
      border: Color(0x1FFFFFFF),
      blurSigma: 16,
      shadow: AppShadows.none,
    ),
    chrome: GlassRecipe(
      fill: Color(0x14FFFFFF),
      border: Color(0x24FFFFFF),
      blurSigma: 26,
      shadow: AppShadows.glassChromeDark,
    ),
    chipSelectedFill: Color(0x26FFFFFF),
    chipSelectedBorder: Color(0x4DFFFFFF),
    chipSubtleFill: Color(0x0DFFFFFF),
    chipSubtleBorder: Color(0x14FFFFFF),
    statusSuccess: Color(0xFF63E6B0),
    statusWarning: Color(0xFFF4C46A),
    statusError: Color(0xFFFF6B7A),
    statusInfo: Color(0xFF77B7FF),
    provisional: false,
  );

  // -------------------------------------------------------------------------
  // Light - borders/text from §0.2 as audited on device (#6); blur sigmas
  // inherit the dark recipe. The borders are tinted with the cold shadow
  // ink so they stay visible on the #FFFFFF..#E6EBF1 gradient. Fills moved
  // toward opaque white in the #6 review fix (see below) and passed the
  // fresh normal-light Vivo audit, so [provisional] is false. Chips
  // are unchanged.
  // -------------------------------------------------------------------------

  static const AppGlassTokens light = AppGlassTokens(
    backgroundBase: Color(0xFFF4F6F8),
    gradientStops: <Color>[
      Color(0xFFFFFFFF),
      Color(0xFFEDF1F5),
      Color(0xFFE6EBF1),
    ],
    bloomWhite: Color(0x4DFFFFFF),
    bloomCold: Color(0xA6B7D6E8),
    // Device audit (#6, Vivo before/after + emulator matrix): secondary
    // text held AA over every composite (worst 5.88:1 opaque surface;
    // rendered 6.43:1 rows, 5.90:1 blurred mini-player), Recap/badges
    // passed in situ, and hairlines were raised from 1.48/1.29/1.24:1 to
    // 30%/25%/30%/20% ink (rendered card border 2.00:1).
    // Review fix (#6): rendered fill vs outside stayed ~1.14-1.16:1 at
    // 60%/80% white, so card/chrome fills rise to 90%/95% white — the
    // same neutral white material, no tint and no extra blur layer.
    // Composites separate more from the mid/bottom stops and the cold
    // bloom, and dark-text AA only improves; the white top stop remains
    // border-defined. Blooms/gradient/borders/chips unchanged.
    // Fresh Vivo audit at 9ca8422 (recap-contrast-samples.json) closes
    // the gate: album 4.4188->8.9392:1, artist 7.4787->12.7649:1 at the
    // formerly failing spot; fills/secondary per class doc above.
    card: GlassRecipe(
      fill: Color(0xE6FFFFFF),
      border: Color(0x4D0A1018),
      blurSigma: 16,
      shadow: AppShadows.none,
    ),
    chrome: GlassRecipe(
      fill: Color(0xF2FFFFFF),
      border: Color(0x400A1018),
      blurSigma: 26,
      shadow: AppShadows.glassChromeLight,
    ),
    // Chips do not blur. Tinted borders match the card/chrome hairline so
    // selected and subtle states stay visible on the light gradient.
    chipSelectedFill: Color(0xD9FFFFFF),
    chipSelectedBorder: Color(0x4D0A1018),
    chipSubtleFill: Color(0xCCFFFFFF),
    chipSubtleBorder: Color(0x330A1018),
    statusSuccess: Color(0xFF0F7A55),
    statusWarning: Color(0xFF8A5A00),
    statusError: Color(0xFFB3263A),
    statusInfo: Color(0xFF1F5FA8),
    provisional: false,
  );

  /// Resolves the token set for the current [Theme] brightness.
  static AppGlassTokens of(BuildContext context) {
    return ofBrightness(Theme.of(context).brightness);
  }

  /// Resolves the token set for an explicit [Brightness].
  static AppGlassTokens ofBrightness(Brightness brightness) {
    return brightness == Brightness.dark ? dark : light;
  }
}
