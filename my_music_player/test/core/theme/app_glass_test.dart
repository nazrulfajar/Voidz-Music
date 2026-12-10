import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/theme/app_colors.dart';
import 'package:my_music_player/core/theme/app_glass.dart';

import '../../helpers/pump_app.dart';

void main() {
  group('AppGlass tokens', () {
    test('dark values match DESIGN_SYSTEM §0.2', () {
      const tokens = AppGlass.dark;

      expect(tokens.backgroundBase, const Color(0xFF080808));
      expect(
        tokens.gradientStops,
        const <Color>[
          Color(0xFF151B24),
          Color(0xFF0A0D12),
          Color(0xFF050506),
        ],
      );
      expect(tokens.bloomWhite, const Color(0x24FFFFFF));
      expect(tokens.bloomCold, const Color(0x2A9FB7C9));

      expect(tokens.card.fill, const Color(0x10FFFFFF));
      expect(tokens.card.border, const Color(0x1FFFFFFF));
      expect(tokens.card.blurSigma, 16);
      expect(tokens.card.shadow, isEmpty);

      expect(tokens.chrome.fill, const Color(0x14FFFFFF));
      expect(tokens.chrome.border, const Color(0x24FFFFFF));
      expect(tokens.chrome.blurSigma, 26);
      final chromeShadow = tokens.chrome.shadow.single;
      expect(chromeShadow.color, const Color(0x59000000));
      expect(chromeShadow.offset, const Offset(0, 18));
      expect(chromeShadow.blurRadius, 40);

      expect(tokens.statusSuccess, const Color(0xFF63E6B0));
      expect(tokens.statusWarning, const Color(0xFFF4C46A));
      expect(tokens.statusError, const Color(0xFFFF6B7A));
      expect(tokens.statusInfo, const Color(0xFF77B7FF));

      expect(tokens.provisional, isFalse);
    });

    test('light values match DESIGN_SYSTEM §0.2 table (device-audited #6)', () {
      const tokens = AppGlass.light;

      expect(tokens.backgroundBase, const Color(0xFFF4F6F8));
      expect(
        tokens.gradientStops,
        const <Color>[
          Color(0xFFFFFFFF),
          Color(0xFFEDF1F5),
          Color(0xFFE6EBF1),
        ],
      );
      expect(tokens.bloomWhite, const Color(0x4DFFFFFF));
      expect(tokens.bloomCold, const Color(0xA6B7D6E8));

      expect(tokens.card.fill, const Color(0xE6FFFFFF));
      expect(tokens.card.border, const Color(0x4D0A1018));
      expect(tokens.card.blurSigma, 16);
      expect(tokens.card.shadow, isEmpty);

      expect(tokens.chrome.fill, const Color(0xF2FFFFFF));
      expect(tokens.chrome.border, const Color(0x400A1018));
      expect(tokens.chrome.blurSigma, 26);
      final chromeShadow = tokens.chrome.shadow.single;
      expect(chromeShadow.color, const Color(0x1F0A1018));
      expect(chromeShadow.offset, const Offset(0, 18));
      expect(chromeShadow.blurRadius, 40);

      expect(tokens.statusSuccess, const Color(0xFF0F7A55));
      expect(tokens.statusWarning, const Color(0xFF8A5A00));
      expect(tokens.statusError, const Color(0xFFB3263A));
      expect(tokens.statusInfo, const Color(0xFF1F5FA8));

      // Fill values changed after the border audit; provisional returns
      // until a fresh device audit re-measures them (#6 review fix).
      expect(tokens.provisional, isTrue);
    });

    test('light glass stays translucent and borders are tinted, not white', () {
      const tokens = AppGlass.light;

      // Fills stay translucent (90%/95% white) so the blurred backdrop
      // still contributes, while separating from the gradient stops.
      expect(tokens.card.fill.a, lessThanOrEqualTo(230 / 255));
      expect(tokens.chrome.fill.a, lessThanOrEqualTo(242 / 255));

      // Borders use the cold ink tint; pure white disappears on #FFFFFF.
      expect(tokens.card.border, isNot(Colors.white));
      expect(tokens.chrome.border, isNot(Colors.white));
      expect(tokens.card.border.a, greaterThanOrEqualTo(0.12));
      expect(tokens.chrome.border.a, greaterThanOrEqualTo(0.10));

      final cardComposite = Color.alphaBlend(
        tokens.card.fill,
        const Color(0xFFE6EBF1),
      );
      final borderComposite = Color.alphaBlend(
        tokens.card.border,
        cardComposite,
      );
      // Hairline visibility, not a 3:1 UI boundary.
      expect(_contrastRatio(borderComposite, cardComposite), greaterThan(1.2));
    });

    test('light card hairline is at least as visible as the verified dark one',
        () {
      double cardBorderContrast(
        AppGlassTokens tokens,
        Brightness brightness,
      ) {
        final background = _worstGradientStop(tokens, brightness);
        final cardComposite = Color.alphaBlend(tokens.card.fill, background);
        final borderComposite = Color.alphaBlend(
          tokens.card.border,
          cardComposite,
        );
        return _contrastRatio(borderComposite, cardComposite);
      }

      // The dark recipe is verified on board 08; the light hairline must not
      // be weaker than it, or cards disappear on the near-white gradient.
      expect(
        cardBorderContrast(AppGlass.light, Brightness.light),
        greaterThanOrEqualTo(
            cardBorderContrast(AppGlass.dark, Brightness.dark)),
      );
    });

    test('light chip tokens keep visible tinted hairline borders', () {
      const tokens = AppGlass.light;
      const background = Color(0xFFE6EBF1);

      final selectedComposite = Color.alphaBlend(
        tokens.chipSelectedFill,
        background,
      );
      final selectedBorder = Color.alphaBlend(
        tokens.chipSelectedBorder,
        selectedComposite,
      );
      final subtleComposite = Color.alphaBlend(
        tokens.chipSubtleFill,
        background,
      );
      final subtleBorder = Color.alphaBlend(
        tokens.chipSubtleBorder,
        subtleComposite,
      );

      expect(
          _contrastRatio(selectedBorder, selectedComposite), greaterThan(1.4));
      expect(_contrastRatio(subtleBorder, subtleComposite), greaterThan(1.15));

      // Dark label text stays AA on both chip fills.
      expect(
        _contrastRatio(AppColors.light.textPrimary, selectedComposite),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppColors.light.textSecondary, subtleComposite),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('light boundaries stay visible on every gradient stop (#6)', () {
      // Device audit (#6): the provisional hairlines washed out on the
      // near-white gradient (card border 1.48:1, chrome 1.29:1, subtle chip
      // 1.24:1). Boundaries must stay clearly visible over every stop.
      for (final stop in AppGlass.light.gradientStops) {
        final card = Color.alphaBlend(AppGlass.light.card.fill, stop);
        final chrome = Color.alphaBlend(AppGlass.light.chrome.fill, stop);
        final selected =
            Color.alphaBlend(AppGlass.light.chipSelectedFill, stop);
        final subtle = Color.alphaBlend(AppGlass.light.chipSubtleFill, stop);

        expect(
          _contrastRatio(
            Color.alphaBlend(AppGlass.light.card.border, card),
            card,
          ),
          greaterThanOrEqualTo(1.9),
          reason: 'card border over $stop',
        );
        expect(
          _contrastRatio(
            Color.alphaBlend(AppGlass.light.chrome.border, chrome),
            chrome,
          ),
          greaterThanOrEqualTo(1.7),
          reason: 'chrome border over $stop',
        );
        expect(
          _contrastRatio(
            Color.alphaBlend(AppGlass.light.chipSelectedBorder, selected),
            selected,
          ),
          greaterThanOrEqualTo(1.9),
          reason: 'selected chip border over $stop',
        );
        expect(
          _contrastRatio(
            Color.alphaBlend(AppGlass.light.chipSubtleBorder, subtle),
            subtle,
          ),
          greaterThanOrEqualTo(1.5),
          reason: 'subtle chip border over $stop',
        );
      }
    });

    test('light secondary text holds AA over the cold bloom centre (#6)', () {
      // Worst real composite: card/chrome over the bloomCold centre painted
      // on the darkest gradient stop, not just the bare stop.
      final background = Color.alphaBlend(
        AppGlass.light.bloomCold,
        AppGlass.light.gradientStops.last,
      );
      final card = Color.alphaBlend(AppGlass.light.card.fill, background);
      final chrome = Color.alphaBlend(AppGlass.light.chrome.fill, background);

      expect(
        _contrastRatio(AppColors.light.textSecondary, card),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppColors.light.textSecondary, chrome),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('light fills separate from the darker gradient stops (#6)', () {
      // Regression floor at the stops the device audit sampled (rendered
      // fill/outside was ~1.14-1.16:1 at 60%/80% white). Decorative
      // separation only — not an AA target; the device gate decides.
      // The pure-white top stop stays border-defined (fill ratio 1.0).
      for (final stop in AppGlass.light.gradientStops.skip(1)) {
        final card = Color.alphaBlend(AppGlass.light.card.fill, stop);
        final chrome = Color.alphaBlend(AppGlass.light.chrome.fill, stop);
        expect(
          _contrastRatio(card, stop),
          greaterThan(1.10),
          reason: 'card fill over $stop',
        );
        expect(
          _contrastRatio(chrome, stop),
          greaterThan(1.10),
          reason: 'chrome fill over $stop',
        );
      }
      // Frosted rows composite over the opaque surface token.
      final frostedCard = AppGlass.light.card.frostedFill(
        const Color(0xFFEEEEEB),
      );
      expect(_contrastRatio(frostedCard, const Color(0xFFE6EBF1)),
          greaterThan(1.10));
    });

    test('light blur inherits the dark recipe until the audit completes', () {
      expect(AppGlass.light.card.blurSigma, AppGlass.dark.card.blurSigma);
      expect(AppGlass.light.chrome.blurSigma, AppGlass.dark.chrome.blurSigma);
    });

    test('both palettes expose the same token shape', () {
      for (final tokens in <AppGlassTokens>[
        AppGlass.dark,
        AppGlass.light,
      ]) {
        expect(tokens.gradientStops, hasLength(3));
        expect(tokens.card.blurSigma, greaterThan(0));
        expect(tokens.chrome.blurSigma, greaterThan(0));
        expect(tokens.card.shadow, isNotNull);
        expect(tokens.chrome.shadow, isNotNull);
        expect(tokens.backgroundGradient.colors, tokens.gradientStops);
      }
    });

    test('production cap is 3 layers and sigma 26', () {
      expect(AppGlass.maxBlurLayersPerScreen, 3);
      expect(AppGlass.maxBlurSigma, 26);
      for (final tokens in <AppGlassTokens>[
        AppGlass.dark,
        AppGlass.light,
      ]) {
        expect(
          tokens.card.blurSigma,
          lessThanOrEqualTo(AppGlass.maxBlurSigma),
        );
        expect(
          tokens.chrome.blurSigma,
          lessThanOrEqualTo(AppGlass.maxBlurSigma),
        );
      }
    });

    test('semantic status colours are distinct per palette', () {
      for (final tokens in <AppGlassTokens>[
        AppGlass.dark,
        AppGlass.light,
      ]) {
        final values = <Color>{
          tokens.statusSuccess,
          tokens.statusWarning,
          tokens.statusError,
          tokens.statusInfo,
        };
        expect(values, hasLength(4));
      }
    });
  });

  group('AppGlass resolver', () {
    testWidgets('resolves dark and light tokens from Theme brightness',
        (tester) async {
      late AppGlassTokens resolved;

      await pumpApp(
        tester,
        Builder(
          builder: (context) {
            resolved = AppGlass.of(context);
            return const SizedBox.shrink();
          },
        ),
      );
      expect(resolved, same(AppGlass.dark));

      await pumpApp(
        tester,
        Builder(
          builder: (context) {
            resolved = AppGlass.of(context);
            return const SizedBox.shrink();
          },
        ),
        themeMode: ThemeMode.light,
      );
      await tester.pumpAndSettle();
      expect(resolved, same(AppGlass.light));

      expect(AppGlass.ofBrightness(Brightness.dark), same(AppGlass.dark));
      expect(AppGlass.ofBrightness(Brightness.light), same(AppGlass.light));
    });
  });

  group('Glass contrast on the composite', () {
    const palettes = <String, (AppGlassTokens, AppColorTokens, Brightness)>{
      'dark': (AppGlass.dark, AppColors.dark, Brightness.dark),
      'light': (AppGlass.light, AppColors.light, Brightness.light),
    };

    for (final entry in palettes.entries) {
      final name = entry.key;
      final glass = entry.value.$1;
      final colors = entry.value.$2;
      final brightness = entry.value.$3;
      final background = _worstGradientStop(glass, brightness);
      final cardComposite = Color.alphaBlend(glass.card.fill, background);
      final chromeComposite = Color.alphaBlend(
        glass.chrome.fill,
        background,
      );

      test('$name text on card and chrome meets WCAG AA 4.5:1', () {
        final surfaces = <String, Color>{
          'card': cardComposite,
          'chrome': chromeComposite,
        };
        for (final surface in surfaces.entries) {
          expect(
            _contrastRatio(colors.textPrimary, surface.value),
            greaterThanOrEqualTo(4.5),
            reason: '$name textPrimary/${surface.key}',
          );
          expect(
            _contrastRatio(colors.textSecondary, surface.value),
            greaterThanOrEqualTo(4.5),
            reason: '$name textSecondary/${surface.key}',
          );
        }
      });

      test('$name accent pair meets WCAG AA 4.5:1', () {
        expect(
          _contrastRatio(colors.accent, colors.onAccent),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('$name textInactive keeps 3:1 icon contrast on chrome', () {
        // At the lightest dark-gradient stop, textInactive on chrome is about
        // 4.3:1: use textSecondary for labels and textInactive for icons.
        expect(
          _contrastRatio(colors.textInactive, chromeComposite),
          greaterThanOrEqualTo(3.0),
        );
      });

      test('$name semantic status colours meet 4.5:1 on both recipes', () {
        final statuses = <String, Color>{
          'success': glass.statusSuccess,
          'warning': glass.statusWarning,
          'error': glass.statusError,
          'info': glass.statusInfo,
        };
        final surfaces = <String, Color>{
          'card': cardComposite,
          'chrome': chromeComposite,
        };
        for (final status in statuses.entries) {
          for (final surface in surfaces.entries) {
            expect(
              _contrastRatio(status.value, surface.value),
              greaterThanOrEqualTo(4.5),
              reason: '$name ${status.key}/${surface.key}',
            );
          }
        }
      });
    }
  });
}

/// Picks the gradient stop that gives the least contrast for the palette:
/// white text loses contrast on the lightest stop, dark text on the darkest.
Color _worstGradientStop(AppGlassTokens tokens, Brightness brightness) {
  return tokens.gradientStops.reduce((a, b) {
    final aLuminance = a.computeLuminance();
    final bLuminance = b.computeLuminance();
    if (brightness == Brightness.dark) {
      return aLuminance > bLuminance ? a : b;
    }
    return aLuminance < bLuminance ? a : b;
  });
}

/// WCAG 2.x relative-luminance contrast ratio.
double _contrastRatio(Color foreground, Color background) {
  final foregroundLuminance = foreground.computeLuminance();
  final backgroundLuminance = background.computeLuminance();
  final lighter = foregroundLuminance > backgroundLuminance
      ? foregroundLuminance
      : backgroundLuminance;
  final darker = foregroundLuminance > backgroundLuminance
      ? backgroundLuminance
      : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}
