/// Shared component metrics from `docs/DESIGN_SYSTEM.md` §6.4.
class AppSizes {
  const AppSizes._();

  /// Track row height at normal text scale (design: 72 dp, r18).
  ///
  /// Rows constrain with `minHeight` so larger text scales can grow the row
  /// instead of clipping the title or artist.
  static const double trackRowHeight = 72.0;

  /// Width cap for the centered content column on list and form screens.
  ///
  /// `docs/DESIGN_SYSTEM.md` fixes the horizontal insets (16dp portrait,
  /// 96dp beside the landscape rail) and the 600dp shell breakpoint, but no
  /// content width. This token is the single decided policy: list/form
  /// screens center their content on it, while media/detail screens (album,
  /// artist, playlist, player, lyrics) stay full-bleed.
  static const double contentMaxWidth = 420.0;
}
