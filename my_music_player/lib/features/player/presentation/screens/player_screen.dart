import 'dart:math' as math;

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/api_service.dart';
import '../../../../core/providers/connectivity_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_glass.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/app_snackbar.dart';
import '../../../../shared/widgets/glass_background.dart';
import '../../../../shared/widgets/glass_surface.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/playback/player_state.dart';
import '../providers/player_controller.dart';
import '../widgets/player_artwork.dart';
import '../widgets/player_header.dart';
import '../widgets/player_layout.dart';
import '../widgets/player_controls.dart';
import '../widgets/player_dock.dart';
import '../widgets/player_error_card.dart';
import '../widgets/player_seek_bar.dart';
import '../widgets/player_title_row.dart';
import '../widgets/queue_view.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    this.glassQuality = GlassQuality.blurred,
  });

  /// Rendering quality for the floating chrome. The header buttons always use
  /// the frosted step unless this is [GlassQuality.opaque], so the screen
  /// stays inside the 2-3 blur-layer cap.
  final GlassQuality glassQuality;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  /// One auto-pop per route visit; the empty panel stays as the manual path.
  bool _autoPopped = false;

  /// Header controls are frosted even when the screen allows blur; the play
  /// halo and dock are the two blurred layers of the production cap.
  GlassQuality get _headerQuality => widget.glassQuality == GlassQuality.blurred
      ? GlassQuality.frosted
      : widget.glassQuality;

  // Premium: push canonical detail without closing player, no tab-switch hack.
  // Player stays in stack so back returns to Now Playing (Spotify/Apple behavior).
  Future<void> _navigateToArtist(
      BuildContext context, WidgetRef ref, String artistName) async {
    if (artistName == 'Unknown Artist' || artistName.isEmpty) return;

    final l10n = AppLocalizations.of(context);
    final isOnline = ref.read(connectivityProvider).value ?? true;
    if (!isOnline) {
      AppSnackbar.showError(context, l10n.playerOfflineArtist);
      return;
    }

    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));

    try {
      final apiService = ref.read(apiServiceProvider);
      final results = await apiService
          .searchArtistsOrAlbums(artistName, 'artists', limit: 1);

      if (context.mounted) Navigator.pop(context); // close loading

      if (results.isNotEmpty && results.first.browseId != null) {
        final id = results.first.browseId;
        if (context.mounted) {
          // Premium: canonical push, player stays — no Navigator.pop(player)
          context.push('/artist/$id');
        }
      } else {
        if (context.mounted) {
          AppSnackbar.showError(context, l10n.playerArtistNotFound);
        }
      }
    } catch (_) {
      if (context.mounted) {
        Navigator.pop(context);
        AppSnackbar.showError(context, l10n.playerArtistLoadError);
      }
    }
  }

  Future<void> _navigateToAlbum(BuildContext context, WidgetRef ref,
      String albumName, String artistName) async {
    if (albumName.isEmpty) return;

    final l10n = AppLocalizations.of(context);
    final isOnline = ref.read(connectivityProvider).value ?? true;
    if (!isOnline) {
      AppSnackbar.showError(context, l10n.playerOfflineAlbum);
      return;
    }

    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));

    try {
      final apiService = ref.read(apiServiceProvider);
      final results = await apiService
          .searchArtistsOrAlbums('$albumName $artistName', 'albums', limit: 1);

      if (context.mounted) Navigator.pop(context); // close loading

      if (results.isNotEmpty && results.first.browseId != null) {
        final id = results.first.browseId;
        if (context.mounted) {
          context.push('/album/$id');
        }
      } else {
        if (context.mounted) {
          AppSnackbar.showError(context, l10n.playerAlbumNotFound);
        }
      }
    } catch (_) {
      if (context.mounted) {
        Navigator.pop(context);
        AppSnackbar.showError(context, l10n.playerAlbumLoadError);
      }
    }
  }

  void _openLyrics(BuildContext context) => context.push('/lyrics');

  void _showQueueSheet(BuildContext context) {
    final t = AppColors.of(context);
    final mq = MediaQuery.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.xxxl),
        ),
      ),
      builder: (_) {
        return SizedBox(
          height: mq.size.height * 0.8,
          child: GlassSurface.chrome(
            key: const Key('queue-sheet-glass'),
            // Frosted panel: a sheet is a stable surface, so it takes the
            // chrome recipe without a new backdrop blur layer.
            quality: GlassQuality.frosted,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.xxxl),
            ),
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      color: t.textPrimary,
                      borderRadius: BorderRadius.circular(AppRadius.handle),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  const Expanded(child: QueueView()),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final currentTrack = playerState.currentTrack;
    final t = AppColors.of(context);

    if (currentTrack == null) {
      _scheduleAutoPop(playerState);
      final l10n = AppLocalizations.of(context);
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: GlassBackground(
          child: SafeArea(
            child: AppStatePanel(
              variant: AppStateVariant.empty,
              icon: Icons.music_off_rounded,
              title: l10n.playerEmptyTitle,
              message: l10n.playerEmptyMessage,
              actionLabel: l10n.playerClose,
              actionIcon: Icons.keyboard_arrow_down_rounded,
              onAction: () {
                final navigator = Navigator.of(context);
                if (navigator.canPop()) {
                  navigator.pop();
                } else {
                  context.go('/');
                }
              },
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GlassBackground(
        child: SafeArea(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0).abs() > 250) {
                _openLyrics(context);
              }
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                final useTwoPane =
                    constraints.maxWidth >= PlayerLayout.twoPaneMinWidth &&
                        constraints.maxWidth > constraints.maxHeight;

                if (useTwoPane) {
                  return _buildTwoPane(
                    context,
                    constraints,
                    playerState,
                    currentTrack,
                    t,
                  );
                }

                return _buildPortrait(
                  context,
                  constraints,
                  playerState,
                  currentTrack,
                  t,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPortrait(
    BuildContext context,
    BoxConstraints constraints,
    PlayerState playerState,
    Track track,
    AppColorTokens tokens,
  ) {
    final artworkSize = _portraitArtworkSize(constraints);
    final spacious = constraints.maxHeight >= 760;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            PlayerLayout.horizontalInset,
            AppSpacing.md,
            PlayerLayout.horizontalInset,
            0,
          ),
          child: PlayerHeader(
            track: track,
            tokens: tokens,
            headerQuality: _headerQuality,
            onAlbumTap: () => _navigateToAlbum(
              context,
              ref,
              track.album!,
              track.artist,
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, bodyConstraints) {
              return SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: PlayerLayout.metadataInset,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: bodyConstraints.maxHeight,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.space3),
                      Center(
                        child: PlayerArtwork(
                          track: track,
                          size: artworkSize,
                          onDoubleTap: () => ref
                              .read(playerControllerProvider.notifier)
                              .toggleLike(),
                        ),
                      ),
                      SizedBox(
                        height:
                            spacious ? AppSpacing.space10 : AppSpacing.space4,
                      ),
                      if (PlayerQualityBadge.hasQuality(track)) ...[
                        Center(
                            child: PlayerQualityBadge(
                                track: track, tokens: tokens)),
                        const SizedBox(height: AppSpacing.space4),
                      ],
                      PlayerTitleRow(
                        track: track,
                        tokens: tokens,
                        headerQuality: _headerQuality,
                        onArtistTap: () =>
                            _navigateToArtist(context, ref, track.artist),
                      ),
                      const SizedBox(height: AppSpacing.space2),
                      PlayerSeekBar(tokens: tokens),
                      if (playerState.error != null) ...[
                        const SizedBox(height: AppSpacing.space4),
                        PlayerPlaybackErrorCard(
                          failure: playerState.error,
                          onRetry: () => ref
                              .read(playerControllerProvider.notifier)
                              .playTrack(track,
                                  queue: playerState.currentQueue),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.space4),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            PlayerLayout.horizontalInset,
            0,
            PlayerLayout.horizontalInset,
            spacious ? AppSpacing.space3 : AppSpacing.space2,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PlayerControls(
                playerState: playerState,
                tokens: tokens,
                glassQuality: widget.glassQuality,
              ),
              SizedBox(
                height: spacious ? AppSpacing.space8 : AppSpacing.space3,
              ),
              PlayerDock(
                tokens: tokens,
                glassQuality: widget.glassQuality,
                queueLength: playerState.currentQueue.length,
                onLyricsTap: () => _openLyrics(context),
                onQueueTap: () => _showQueueSheet(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTwoPane(
    BuildContext context,
    BoxConstraints constraints,
    PlayerState playerState,
    Track track,
    AppColorTokens tokens,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PlayerLayout.twoPaneInset,
        AppSpacing.md,
        PlayerLayout.twoPaneInset,
        AppSpacing.md,
      ),
      child: Column(
        children: [
          PlayerHeader(
            track: track,
            tokens: tokens,
            headerQuality: _headerQuality,
            onAlbumTap: () => _navigateToAlbum(
              context,
              ref,
              track.album!,
              track.artist,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bodyConstraints) {
                final widthBudget = bodyConstraints.maxWidth -
                    PlayerLayout.controlsMinWidth -
                    AppSpacing.space6;
                final artworkSize = math
                    .min(
                      math.min(bodyConstraints.maxHeight, widthBudget),
                      PlayerLayout.landscapeArtworkMax,
                    )
                    .clamp(
                      PlayerLayout.artworkMin,
                      PlayerLayout.landscapeArtworkMax,
                    );

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: artworkSize,
                      child: Center(
                        child: PlayerArtwork(
                          track: track,
                          size: artworkSize,
                          onDoubleTap: () => ref
                              .read(playerControllerProvider.notifier)
                              .toggleLike(),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.space6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              physics: const ClampingScrollPhysics(),
                              // Keep the edge thumb inside the scroll clip.
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.space2,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  PlayerTitleRow(
                                    track: track,
                                    tokens: tokens,
                                    headerQuality: _headerQuality,
                                    onArtistTap: () => _navigateToArtist(
                                        context, ref, track.artist),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  PlayerSeekBar(tokens: tokens),
                                  if (playerState.error != null) ...[
                                    const SizedBox(height: AppSpacing.md),
                                    PlayerPlaybackErrorCard(
                                      failure: playerState.error,
                                      onRetry: () => ref
                                          .read(
                                              playerControllerProvider.notifier)
                                          .playTrack(track,
                                              queue: playerState.currentQueue),
                                    ),
                                  ],
                                  const SizedBox(height: AppSpacing.lg),
                                ],
                              ),
                            ),
                          ),
                          PlayerControls(
                            playerState: playerState,
                            tokens: tokens,
                            glassQuality: widget.glassQuality,
                            horizontalPadding: 0,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          PlayerDock(
                            tokens: tokens,
                            glassQuality: widget.glassQuality,
                            queueLength: playerState.currentQueue.length,
                            onLyricsTap: () => _openLyrics(context),
                            onQueueTap: () => _showQueueSheet(context),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  double _portraitArtworkSize(BoxConstraints constraints) {
    final widthCap = constraints.maxWidth - PlayerLayout.metadataInset * 2;
    final heightBudget =
        constraints.maxHeight - PlayerLayout.artworkReservedHeight;
    final size = math.min(widthCap, heightBudget);
    return size.clamp(PlayerLayout.artworkMin, PlayerLayout.artworkMax);
  }

  /// Leaves the empty player once, after the first frame.
  ///
  /// A restored queue can briefly report no track, so the pop only runs when
  /// the queue is genuinely empty and nothing started playing meanwhile.
  void _scheduleAutoPop(PlayerState playerState) {
    if (_autoPopped) return;
    if (playerState.currentQueue.isNotEmpty) return;
    _autoPopped = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final latest = ref.read(playerControllerProvider);
      if (latest.currentTrack != null || latest.currentQueue.isNotEmpty) {
        return;
      }
      final navigator = Navigator.of(context);
      if (navigator.canPop()) navigator.pop();
    });
  }
}
