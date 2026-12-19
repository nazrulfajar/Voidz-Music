import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import 'app_chrome_insets.dart';

class AppSnackbar {
  static void showError(BuildContext context, String message) {
    _show(context, message);
  }

  static void showSuccess(BuildContext context, String message) {
    _show(context, message);
  }

  static void showInfo(BuildContext context, String message) {
    _show(context, message);
  }

  /// Snackbars are monochrome: `raised` surface with `textPrimary` copy and a
  /// 1px border (`docs/DESIGN_SYSTEM.md` §6.7).
  static void _show(BuildContext context, String message) {
    final tokens = AppColors.of(context);
    // Float above the measured mini-player/navigation chrome so feedback is
    // never hidden behind it.
    final chromeInset = AppChromeInsets.bottomOf(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: tokens.textPrimary,
              ),
        ),
        backgroundColor: tokens.raised,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(16, 0, 16, 16 + chromeInset),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: tokens.border),
        ),
      ),
    );
  }
}
