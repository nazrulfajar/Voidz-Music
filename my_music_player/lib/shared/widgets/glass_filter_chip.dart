import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_glass.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_spacing.dart';

/// Filter chip on the v3 chip tokens (design system §0.2/§6.5).
///
/// Chips never blur: the surface is a token fill plus a 1px hairline border.
/// The tap target is at least 48dp, the selected state is announced through
/// semantics, and the label is the accessible name unless [semanticsLabel]
/// overrides it.
class GlassFilterChip extends StatelessWidget {
  const GlassFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.semanticsLabel,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final glass = AppGlass.of(context);
    final tokens = AppColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(right: AppSpacing.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: ChoiceChip(
              label: Text(label),
              selected: selected,
              onSelected: (_) => onSelected(),
              showCheckmark: false,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              backgroundColor: glass.chipSubtleFill,
              selectedColor: glass.chipSelectedFill,
              labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: selected ? tokens.textPrimary : tokens.textSecondary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
              side: BorderSide(
                color: selected
                    ? glass.chipSelectedBorder
                    : glass.chipSubtleBorder,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
