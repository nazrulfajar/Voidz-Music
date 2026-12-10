import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/domain/entities/track.dart';
import '../widgets/device_songs_helpers.dart';

/// Inputs selecting one device-songs section.
///
/// [DeviceSongsScreen] passes the tracks snapshot it already watches, so a
/// rescan (which emits a fresh list) recomputes the section while
/// playback-only rebuilds reuse it. The unknown-label strings key the
/// grouping to the active locale.
class DeviceSongsSectionsInput {
  const DeviceSongsSectionsInput({
    required this.tracks,
    required this.query,
    required this.filter,
    required this.selectedArtist,
    required this.selectedAlbumKey,
    required this.unknownArtistLabel,
    required this.unknownAlbumLabel,
  });

  /// Tracks snapshot, compared by identity (see ==): the repository
  /// returns a fresh list per read, so identity is the refresh signal.
  /// Mutating this list in place will not invalidate the cache.
  final List<Track> tracks;
  final String query;
  final DeviceFilter filter;
  final String? selectedArtist;
  final String? selectedAlbumKey;
  final String unknownArtistLabel;
  final String unknownAlbumLabel;

  @override
  bool operator ==(Object other) =>
      other is DeviceSongsSectionsInput &&
      identical(tracks, other.tracks) &&
      other.query == query &&
      other.filter == filter &&
      other.selectedArtist == selectedArtist &&
      other.selectedAlbumKey == selectedAlbumKey &&
      other.unknownArtistLabel == unknownArtistLabel &&
      other.unknownAlbumLabel == unknownAlbumLabel;

  @override
  int get hashCode => Object.hash(
        identityHashCode(tracks),
        query,
        filter,
        selectedArtist,
        selectedAlbumKey,
        unknownArtistLabel,
        unknownAlbumLabel,
      );
}

/// Which section of the device songs screen is showing.
enum DeviceSongsSectionMode {
  songs,
  artists,
  albums,
  artistAlbums,
  albumDetail,
}

/// One artist/album row's precomputed summary.
///
/// [tracks] keep the order the row used before: sorted by disc/track for
/// artist-album entries, grouped (insertion) order otherwise.
class DeviceCollectionEntry {
  const DeviceCollectionEntry({
    required this.key,
    required this.tracks,
    required this.thumbnailPath,
    required this.totalMs,
  });

  final String key;
  final List<Track> tracks;
  final String? thumbnailPath;
  final int totalMs;
}

/// Filtered/grouped/sorted lists for one [DeviceSongsSectionsInput].
///
/// Only the list for [mode] is populated; the others stay empty.
class DeviceSongsSections {
  const DeviceSongsSections({
    required this.mode,
    required this.trackCount,
    this.songs = const [],
    this.albumTracks = const [],
    this.artistEntries = const [],
    this.albumEntries = const [],
    this.artistAlbumEntries = const [],
  });

  final DeviceSongsSectionMode mode;

  /// Tracks before any query filtering; zero means the library is empty.
  final int trackCount;
  final List<Track> songs;
  final List<Track> albumTracks;
  final List<DeviceCollectionEntry> artistEntries;
  final List<DeviceCollectionEntry> albumEntries;
  final List<DeviceCollectionEntry> artistAlbumEntries;
}

/// Memoized sections for the device songs screen.
///
/// Keyed by [DeviceSongsSectionsInput] via the family; the screen passes
/// the tracks snapshot it already watches, so playback rebuilds that keep
/// the same input reuse the identical [DeviceSongsSections] instance.
final deviceSongsSectionsProvider =
    Provider.autoDispose.family<DeviceSongsSections, DeviceSongsSectionsInput>(
  (_, input) => computeDeviceSongsSections(input),
);

/// Pure grouping/filtering/sorting behind [deviceSongsSectionsProvider].
///
/// Ordering semantics match the computations the content sliver used to run
/// during `build`, including the artist-albums sort keying on the year of
/// each album's first grouped (unsorted) track.
DeviceSongsSections computeDeviceSongsSections(
  DeviceSongsSectionsInput input,
) {
  final tracks = input.tracks;
  final mode = _modeOf(input);
  return switch (mode) {
    DeviceSongsSectionMode.songs => DeviceSongsSections(
        mode: mode,
        trackCount: tracks.length,
        songs: filterTracksByQuery(tracks, input.query),
      ),
    DeviceSongsSectionMode.artists => DeviceSongsSections(
        mode: mode,
        trackCount: tracks.length,
        artistEntries: _artistEntries(tracks, input),
      ),
    DeviceSongsSectionMode.albums => DeviceSongsSections(
        mode: mode,
        trackCount: tracks.length,
        albumEntries: _albumEntries(tracks, input),
      ),
    DeviceSongsSectionMode.artistAlbums => DeviceSongsSections(
        mode: mode,
        trackCount: tracks.length,
        artistAlbumEntries: _artistAlbumEntries(tracks, input),
      ),
    DeviceSongsSectionMode.albumDetail => DeviceSongsSections(
        mode: mode,
        trackCount: tracks.length,
        albumTracks: _albumDetailTracks(tracks, input),
      ),
  };
}

DeviceSongsSectionMode _modeOf(DeviceSongsSectionsInput input) {
  if (input.selectedAlbumKey != null) {
    return DeviceSongsSectionMode.albumDetail;
  }
  if (input.selectedArtist != null) {
    return DeviceSongsSectionMode.artistAlbums;
  }
  return switch (input.filter) {
    DeviceFilter.songs => DeviceSongsSectionMode.songs,
    DeviceFilter.artists => DeviceSongsSectionMode.artists,
    DeviceFilter.albums => DeviceSongsSectionMode.albums,
  };
}

DeviceCollectionEntry _entry(String key, List<Track> tracks) {
  return DeviceCollectionEntry(
    key: key,
    tracks: tracks,
    thumbnailPath: tracks
        .firstWhere(
          (t) => t.localThumbnailPath != null,
          orElse: () => tracks.first,
        )
        .localThumbnailPath,
    totalMs: tracks.fold<int>(0, (sum, t) => sum + t.durationMs),
  );
}

List<DeviceCollectionEntry> _artistEntries(
  List<Track> tracks,
  DeviceSongsSectionsInput input,
) {
  var entries = groupTracksByArtistLabel(tracks, input.unknownArtistLabel)
      .entries
      .toList();
  if (input.query.isNotEmpty) {
    final q = input.query.toLowerCase();
    entries = entries.where((e) => e.key.toLowerCase().contains(q)).toList();
  }
  entries.sort(
    (a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()),
  );
  return entries.map((e) => _entry(e.key, e.value)).toList();
}

List<DeviceCollectionEntry> _albumEntries(
  List<Track> tracks,
  DeviceSongsSectionsInput input,
) {
  var entries = groupTracksByAlbumLabel(
    tracks,
    input.unknownAlbumLabel,
    input.unknownArtistLabel,
  ).entries.toList();
  if (input.query.isNotEmpty) {
    final q = input.query.toLowerCase();
    entries = entries.where((e) {
      final album = e.key.split('|||').first.toLowerCase();
      final artist = e.key.split('|||').last.toLowerCase();
      return album.contains(q) || artist.contains(q);
    }).toList();
  }
  entries.sort(
    (a, b) => a.key
        .split('|||')
        .first
        .toLowerCase()
        .compareTo(b.key.split('|||').first.toLowerCase()),
  );
  return entries.map((e) => _entry(e.key, e.value)).toList();
}

List<DeviceCollectionEntry> _artistAlbumEntries(
  List<Track> tracks,
  DeviceSongsSectionsInput input,
) {
  var entries = groupTracksByAlbumLabel(
    tracks,
    input.unknownAlbumLabel,
    input.unknownArtistLabel,
  )
      .entries
      .where((e) => e.key.split('|||').last == input.selectedArtist)
      .toList();
  if (input.query.isNotEmpty) {
    final q = input.query.toLowerCase();
    entries = entries
        .where((e) => e.key.split('|||').first.toLowerCase().contains(q))
        .toList();
  }
  entries.sort((a, b) {
    final ya = a.value.first.year ?? 0;
    final yb = b.value.first.year ?? 0;
    if (ya != 0 && yb != 0 && ya != yb) return ya.compareTo(yb);
    return a.key.split('|||').first.toLowerCase().compareTo(
          b.key.split('|||').first.toLowerCase(),
        );
  });
  return entries.map((e) => _entry(e.key, sortedAlbumTracks(e.value))).toList();
}

List<Track> _albumDetailTracks(
  List<Track> tracks,
  DeviceSongsSectionsInput input,
) {
  final rawList = groupTracksByAlbumLabel(
        tracks,
        input.unknownAlbumLabel,
        input.unknownArtistLabel,
      )[input.selectedAlbumKey] ??
      const <Track>[];
  final sorted = sortedAlbumTracks(rawList);
  return filterTracksByQuery(sorted, input.query);
}
