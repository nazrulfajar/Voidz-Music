import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_spacing.dart';

/// One row of a shared track-options sheet: icon, label and the action the
/// calling screen owns. The sheet pops itself before running [onTap].
@immutable
class AppTrackOptionAction {
  const AppTrackOptionAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Shows the shared track-options bottom sheet (design spec #6).
///
/// Every track list that offers actions through a sheet uses this surface:
/// the panel token with the xxxl top radius and the standard 32x4 handle,
/// matching the add-to-playlist and queue sheets. Callers supply only the
/// actions they own plus an optional [footer] (e.g. technical metadata);
/// snackbar/feedback stays with the caller action, run after the pop.
void showAppTrackOptionsSheet(
  BuildContext context, {
  required List<AppTrackOptionAction> actions,
  Widget? footer,
}) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.xxxl),
      ),
    ),
    builder: (context) => AppTrackOptionsSheet(
      actions: actions,
      footer: footer,
    ),
  );
}

/// Panel surface of [showAppTrackOptionsSheet].
class AppTrackOptionsSheet extends StatelessWidget {
  const AppTrackOptionsSheet({
    super.key,
    required this.actions,
    this.footer,
  });

  final List<AppTrackOptionAction> actions;

  /// Optional content rendered beneath the actions (e.g. metadata).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.panel,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.xxxl),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: AppSpacing.sm),
                Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.textPrimary,
                    borderRadius: BorderRadius.circular(AppRadius.handle),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                for (final action in actions)
                  ListTile(
                    leading: Icon(action.icon, color: tokens.textPrimary),
                    title: Text(
                      action.label,
                      style: TextStyle(color: tokens.textPrimary),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      action.onTap();
                    },
                  ),
                if (footer != null) footer!,
                const SizedBox(height: AppSpacing.md),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
