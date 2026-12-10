import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/widgets/app_chrome_insets.dart';
import '../../../../shared/widgets/app_empty_state.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../widgets/device_songs_actions.dart';
import '../widgets/device_songs_header.dart';
import '../widgets/device_songs_search_bar.dart';
import '../widgets/device_songs_helpers.dart';
import '../widgets/device_songs_content_sliver.dart';
import '../widgets/device_songs_options_sheet.dart';
import '../providers/device_songs_sections_provider.dart';
import '../../../player/presentation/providers/device_songs_provider.dart';
import '../../../player/presentation/providers/player_controller.dart';

class DeviceSongsScreen extends ConsumerStatefulWidget {
  const DeviceSongsScreen({super.key});

  @override
  ConsumerState<DeviceSongsScreen> createState() => _DeviceSongsScreenState();
}

class _DeviceSongsScreenState extends ConsumerState<DeviceSongsScreen> {
  String _query = '';
  DeviceFilter _filter = DeviceFilter.songs;
  String? _selectedArtist;
  String? _selectedAlbumKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(deviceScanControllerProvider.notifier).checkPermissionStatus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final deviceAsync = ref.watch(deviceSongsProvider);
    final scanState = ref.watch(deviceScanControllerProvider);
    final currentSourceId = ref.watch(
      playerControllerProvider.select((state) => state.currentTrack?.sourceId),
    );
    final tracks = deviceAsync.valueOrNull ?? const <Track>[];
    final sections = ref.watch(
      deviceSongsSectionsProvider(
        DeviceSongsSectionsInput(
          tracks: tracks,
          query: _query,
          filter: _filter,
          selectedArtist: _selectedArtist,
          selectedAlbumKey: _selectedAlbumKey,
          unknownArtistLabel: l10n.browseUnknownArtist,
          unknownAlbumLabel: l10n.commonUnknownAlbum,
        ),
      ),
    );
    final hasDrill = _selectedArtist != null || _selectedAlbumKey != null;
    final isAlbumDetail = _selectedAlbumKey != null;
    final isArtistAlbums = _selectedArtist != null && _selectedAlbumKey == null;
    return PopScope(
      canPop: !hasDrill,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && hasDrill) {
          setState(() {
            if (_selectedAlbumKey != null) {
              _selectedAlbumKey = null;
            } else if (_selectedArtist != null) {
              _selectedArtist = null;
            }
          });
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(
            MediaQuery.textScalerOf(context).scale(56),
          ),
          child: DeviceSongsHeader(
            deviceAsync: deviceAsync,
            hasDrill: hasDrill,
            isAlbumDetail: isAlbumDetail,
            isArtistAlbums: isArtistAlbums,
            selectedArtist: _selectedArtist,
            selectedAlbumKey: _selectedAlbumKey,
            isScanning: scanState.isScanning,
            onBack: () => setState(() {
              if (_selectedAlbumKey != null) {
                _selectedAlbumKey = null;
              } else {
                _selectedArtist = null;
              }
            }),
            onRescan: () =>
                ref.read(deviceScanControllerProvider.notifier).scan(),
          ),
        ),
        body: scanState.permissionDenied
            ? AppStatePanel(
                variant: AppStateVariant.permission,
                title: l10n.deviceSongsPermissionTitle,
                message: l10n.deviceSongsPermissionMessage,
                actionLabel: scanState.permanentlyDenied
                    ? l10n.deviceSongsOpenSettings
                    : l10n.deviceSongsAllowAccess,
                actionIcon: scanState.permanentlyDenied
                    ? Icons.settings_rounded
                    : Icons.check_rounded,
                onAction: () async {
                  if (scanState.permanentlyDenied) {
                    await openAppSettings();
                  } else {
                    await ref
                        .read(deviceScanControllerProvider.notifier)
                        .scan();
                  }
                },
                footnote: l10n.deviceSongsPermissionFootnote,
              )
            : RefreshIndicator(
                color: t.accent,
                backgroundColor: t.surface,
                onRefresh: () async => await ref
                    .read(deviceScanControllerProvider.notifier)
                    .scan(),
                child: CustomScrollView(
                  slivers: [
                    DeviceSongsSearchBar(
                      hasDrill: hasDrill,
                      onChanged: (v) => setState(
                        () => _query = v.trim().toLowerCase(),
                      ),
                    ),
                    if (scanState.error != null)
                      DeviceSongsScanErrorBanner(
                        onRetry: () => ref
                            .read(deviceScanControllerProvider.notifier)
                            .scan(),
                      ),
                    if (hasDrill)
                      DeviceSongsDrillActions(
                        deviceAsync: deviceAsync,
                        isAlbumDetail: isAlbumDetail,
                        selectedAlbumKey: _selectedAlbumKey,
                        selectedArtist: _selectedArtist,
                        query: _query,
                        onPlayQueue: (queue) => ref
                            .read(playerControllerProvider.notifier)
                            .playTrack(queue.first, queue: queue),
                      ),
                    if (!hasDrill)
                      DeviceSongsFilterChips(
                        deviceAsync: deviceAsync,
                        filter: _filter,
                        onFilterChanged: (filter) =>
                            setState(() => _filter = filter),
                      ),
                    if (!hasDrill && _filter == DeviceFilter.songs)
                      DeviceSongsPlayAllBar(
                        deviceAsync: deviceAsync,
                        query: _query,
                        onPlayQueue: (queue) => ref
                            .read(playerControllerProvider.notifier)
                            .playTrack(queue.first, queue: queue),
                      ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: AppSpacing.xs),
                    ),
                    SliverToBoxAdapter(
                      child: Divider(height: 1, color: t.border),
                    ),
                    // Content sliver
                    deviceAsync.when(
                      data: (_) => DeviceSongsContentSliver(
                        sections: sections,
                        scanCompleted: scanState.scanCompleted,
                        currentSourceId: currentSourceId,
                        onScanNow: () => ref
                            .read(deviceScanControllerProvider.notifier)
                            .scan(),
                        onSearchMusic: () => context.go('/search'),
                        onSelectArtist: (artist) =>
                            setState(() => _selectedArtist = artist),
                        onSelectAlbum: (key) =>
                            setState(() => _selectedAlbumKey = key),
                        onShowOptions: (track, queue) =>
                            showDeviceSongsOptions(context, ref, track, queue),
                        onPlayTrack: (track, queue) => ref
                            .read(playerControllerProvider.notifier)
                            .playTrack(track, queue: queue),
                      ),
                      loading: () => const SliverToBoxAdapter(
                        child: ShimmerSection(itemCount: 6),
                      ),
                      error: (e, st) => SliverToBoxAdapter(
                        child: AppErrorState(
                          error: l10n.deviceSongsLoadError,
                          cause: e,
                          onRetry: () => ref.invalidate(deviceSongsProvider),
                        ),
                      ),
                    ),
                    const ChromeBottomSliver(),
                  ],
                ),
              ),
      ),
    );
  }
}
