import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_radius.dart';
import '../../l10n/app_localizations.dart';
import '../domain/entities/track.dart';
import 'app_empty_state.dart';
import 'shimmer_loading.dart';
import '../../features/library/presentation/providers/playlist_provider.dart';
import '../../features/library/di/library_providers.dart';
import '../../features/library/presentation/widgets/create_playlist_dialog.dart';

void showAddToPlaylistSheet(BuildContext context,
    {Track? track, List<Track>? tracks}) {
  assert(track != null || tracks != null);
  final tracksToAdd = tracks ?? [track!];
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useRootNavigator: true, // premium: sheet above shell + miniPlayer
    builder: (context) => _AddToPlaylistSheet(tracks: tracksToAdd),
  );
}

class _AddToPlaylistSheet extends ConsumerWidget {
  final List<Track> tracks;

  const _AddToPlaylistSheet({required this.tracks});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final playlistsAsync = ref.watch(allPlaylistsProvider);

    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
      decoration: BoxDecoration(
        color: t.panel,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: AppSpacing.sm),
          Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: t.textPrimary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(
              l10n.playlistAddSheetTitle,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: playlistsAsync.when(
              data: (playlists) {
                // Filter out system playlists (like Liked Songs, Recently Played, etc)
                final customPlaylists =
                    playlists.where((p) => !p.isSystem).toList();

                if (customPlaylists.isEmpty) {
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(l10n.playlistNoneYet,
                          style: TextStyle(color: t.textSecondary)),
                      const SizedBox(height: AppSpacing.md),
                      ElevatedButton.icon(
                        onPressed: () =>
                            _showCreatePlaylistDialog(context, ref, tracks),
                        icon: const Icon(Icons.add),
                        label: Text(l10n.playlistCreateNew),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: t.raised,
                          foregroundColor: t.textPrimary,
                        ),
                      ),
                    ],
                  );
                }

                return ListView.builder(
                  itemCount: customPlaylists.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return ListTile(
                        leading: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: t.raised,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.add, color: t.textPrimary),
                        ),
                        title: Text(l10n.playlistNewTitle,
                            style: TextStyle(
                                color: t.textPrimary,
                                fontWeight: FontWeight.bold)),
                        onTap: () {
                          _showCreatePlaylistDialog(context, ref, tracks);
                        },
                      );
                    }
                    final playlist = customPlaylists[index - 1];
                    return ListTile(
                      leading: Icon(Icons.queue_music, color: t.textSecondary),
                      title: Text(playlist.name),
                      subtitle: Text(l10n.commonTrackCount(playlist.trackCount),
                          style: TextStyle(color: t.textSecondary)),
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final result = await ref
                            .read(playlistRepositoryProvider)
                            .addTracksToPlaylist(playlist.id!, tracks);
                        ref.invalidate(allPlaylistsProvider);
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        final res = result.fold((failure) {
                          messenger.showSnackBar(SnackBar(
                              content: Text(failure.message),
                              backgroundColor: t.raised));
                          return null;
                        }, (value) => value);
                        if (res == null) return;
                        final String msg;
                        if (res.added == 0) {
                          msg = l10n.playlistAlreadyIn(playlist.name);
                        } else if (tracks.length == 1) {
                          msg = l10n.playlistAddedTo(playlist.name);
                        } else {
                          final suffix = res.existed > 0
                              ? ' ${l10n.playlistAlreadyExisted(res.existed)}'
                              : '';
                          msg = '${l10n.playlistAddedMany(
                            res.added,
                            playlist.name,
                          )}$suffix';
                        }
                        messenger.showSnackBar(SnackBar(
                            content: Text(msg,
                                style: TextStyle(color: t.textPrimary)),
                            backgroundColor: t.raised));
                      },
                    );
                  },
                );
              },
              loading: () => const ShimmerSection(itemCount: 4),
              error: (e, st) => AppErrorState(
                error: l10n.playlistsLoadError,
                cause: e,
                onRetry: () => ref.invalidate(allPlaylistsProvider),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showCreatePlaylistDialog(
      BuildContext context, WidgetRef ref, List<Track> tracks) {
    // Reuse single dialog — tidak duplikat, tidak leak controller
    showCreateAndAddDialog(context, ref, tracks);
  }
}
