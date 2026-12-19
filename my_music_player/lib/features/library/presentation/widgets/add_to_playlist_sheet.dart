import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/collection_playlist_action.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../../di/library_providers.dart';
import '../../domain/entities/playlist.dart';
import '../providers/playlist_provider.dart';
import 'create_playlist_dialog.dart';

final collectionPlaylistBinding =
    collectionPlaylistActionProvider.overrideWithValue(
  (context, tracks) => showAddToPlaylistSheet(context, tracks: tracks),
);

void showAddToPlaylistSheet(BuildContext context,
    {Track? track, List<Track>? tracks}) {
  assert(track != null || tracks != null);
  final tracksToAdd = tracks ?? [track!];
  // Nothing to add: do not open a picker that would only say "Already in".
  if (tracksToAdd.isEmpty) return;
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useRootNavigator: true, // premium: sheet above shell + miniPlayer
    builder: (context) =>
        _AddToPlaylistSheet(tracks: tracksToAdd, collection: tracks != null),
  );
}

class _AddToPlaylistSheet extends ConsumerStatefulWidget {
  final List<Track> tracks;

  final bool collection;
  const _AddToPlaylistSheet({required this.tracks, required this.collection});

  @override
  ConsumerState<_AddToPlaylistSheet> createState() =>
      _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends ConsumerState<_AddToPlaylistSheet> {
  bool _busy = false;

  /// Runs [action] once: taps while it is in flight are ignored.
  Future<void> _runOnce(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
          if (widget.collection)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Text(
                l10n.playlistLoadedTracks(widget.tracks.length),
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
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
                        onPressed: _busy ? null : _createAndAdd,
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

                return Material(
                    type: MaterialType.transparency,
                    child: ListView.builder(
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
                            onTap: _busy ? null : _createAndAdd,
                          );
                        }
                        final playlist = customPlaylists[index - 1];
                        return ListTile(
                          leading:
                              Icon(Icons.queue_music, color: t.textSecondary),
                          title: Text(playlist.name),
                          subtitle: Text(
                              l10n.commonTrackCount(playlist.trackCount),
                              style: TextStyle(color: t.textSecondary)),
                          onTap: _busy ? null : () => _addTo(playlist),
                        );
                      },
                    ));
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

  Future<void> _addTo(Playlist playlist) {
    return _runOnce(() async {
      final messenger = ScaffoldMessenger.of(context);
      final t = AppColors.of(context);
      final l10n = AppLocalizations.of(context);
      final result = await ref
          .read(playlistRepositoryProvider)
          .addTracksToPlaylist(playlist.id!, widget.tracks);
      if (!mounted) return;
      ref.invalidate(allPlaylistsProvider);
      if (ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pop(context);
      final res = result.fold((failure) {
        messenger.showSnackBar(SnackBar(
            content: Text(failure.message), backgroundColor: t.raised));
        return null;
      }, (value) => value);
      if (res == null) return;
      final String msg;
      if (res.added == 0) {
        msg = l10n.playlistAlreadyIn(playlist.name);
      } else if (widget.tracks.length == 1) {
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
          content: Text(msg, style: TextStyle(color: t.textPrimary)),
          backgroundColor: t.raised));
    });
  }

  Future<void> _createAndAdd() {
    return _runOnce(() => showCreateAndAddDialog(context, ref, widget.tracks));
  }
}
