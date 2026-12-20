import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../di/library_providers.dart';
import '../../domain/entities/playlist.dart';
import '../../domain/failures/playlist_failures.dart';
import '../providers/playlist_provider.dart';

void _showNameExists(BuildContext context, String name) {
  final l10n = AppLocalizations.of(context);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.playlistNameExists(name))),
  );
}

/// Single reusable dialog — tidak duplikat di library_screen & add_to_playlist_sheet
Future<String?> showCreatePlaylistDialog(
    BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController();
  var submitted = false;
  try {
    final name = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        final tokens = AppColors.of(dialogContext);
        final l10n = AppLocalizations.of(dialogContext);
        return AlertDialog(
          backgroundColor: tokens.row,
          title: Text(
            l10n.playlistNewTitle,
            style: TextStyle(color: tokens.textPrimary),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: TextStyle(color: tokens.textPrimary),
            decoration: InputDecoration(
              hintText: l10n.playlistNameHint,
              hintStyle: TextStyle(color: tokens.textMuted),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                l10n.commonCancelAction,
                style: TextStyle(color: tokens.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () {
                if (submitted) return;
                final n = controller.text.trim();
                if (n.isEmpty) return;
                submitted = true;
                Navigator.pop(dialogContext, n);
              },
              child: Text(
                l10n.playlistCreate,
                style: TextStyle(color: tokens.accent),
              ),
            ),
          ],
        );
      },
    );
    if (name != null && name.trim().isNotEmpty) {
      final result = await ref
          .read(playlistRepositoryProvider)
          .createPlaylist(name.trim());
      return await result.fold(
        (failure) {
          if (failure is PlaylistNameExistsFailure && context.mounted) {
            _showNameExists(context, failure.name);
          }
          return null;
        },
        (_) {
          ref.invalidate(allPlaylistsProvider);
          return name.trim();
        },
      );
    }
    return null;
  } finally {
    // The dialog route still rebuilds its TextField during the reverse
    // transition; dispose only after that animation completed.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
  }
}

/// Khusus add_to_playlist: create + add batch — tidak leak controller
Future<void> showCreateAndAddDialog(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  final controller = TextEditingController();
  final tokens = AppColors.of(context);
  final l10n = AppLocalizations.of(context);
  var submitted = false;
  try {
    final name = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        final dialogTokens = AppColors.of(dialogContext);
        final dialogL10n = AppLocalizations.of(dialogContext);
        return AlertDialog(
          backgroundColor: dialogTokens.row,
          title: Text(
            dialogL10n.playlistNewTitle,
            style: TextStyle(color: dialogTokens.textPrimary),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: TextStyle(color: dialogTokens.textPrimary),
            decoration: InputDecoration(
              hintText: dialogL10n.playlistNameHint,
              hintStyle: TextStyle(color: dialogTokens.textMuted),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                dialogL10n.commonCancelAction,
                style: TextStyle(color: dialogTokens.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () {
                if (submitted) return;
                final n = controller.text.trim();
                if (n.isEmpty) return;
                submitted = true;
                Navigator.pop(dialogContext, n);
              },
              child: Text(
                dialogL10n.playlistCreateAndAdd,
                style: TextStyle(color: dialogTokens.accent),
              ),
            ),
          ],
        );
      },
    );
    if (name == null || name.trim().isEmpty) return;
    if (!context.mounted) return;
    final repository = ref.read(playlistRepositoryProvider);
    final createResult = await repository.createPlaylist(name.trim());
    final playlist = createResult.fold<Playlist?>(
      (failure) {
        if (failure is PlaylistNameExistsFailure && context.mounted) {
          _showNameExists(context, failure.name);
        }
        return null;
      },
      (playlist) => playlist,
    );
    if (playlist == null) return;
    final addResult =
        await repository.addTracksToPlaylist(playlist.id!, tracks);
    if (!context.mounted) return;
    ref.invalidate(allPlaylistsProvider);
    final res = addResult.fold((failure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
      return null;
    }, (value) => value);
    if (res == null || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.pop(context); // close bottom sheet
    final String msg;
    if (res.added == 0) {
      msg = l10n.playlistAlreadyIn(playlist.name);
    } else if (tracks.length == 1) {
      msg = l10n.playlistAddedTo(playlist.name);
    } else {
      final suffix =
          res.existed > 0 ? ' ${l10n.playlistAlreadyExisted(res.existed)}' : '';
      msg = '${l10n.playlistAddedMany(res.added, playlist.name)}$suffix';
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: TextStyle(color: tokens.textPrimary),
        ),
        backgroundColor: tokens.raised,
      ),
    );
  } finally {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
  }
}
