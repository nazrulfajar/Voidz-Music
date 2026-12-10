import '../../../../l10n/app_localizations.dart';
import '../../../../shared/domain/entities/track.dart';

/// Pure formatting and grouping helpers for the device songs screen.
///
/// They live outside the screen so the section widgets can share exactly the
/// same strings and groupings the screen used to compute inline.

String formatTrackDuration(int ms) {
  final d = Duration(milliseconds: ms);
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatTotalDuration(int ms, AppLocalizations l10n) {
  final d = Duration(milliseconds: ms);
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h > 0) {
    return m == 0
        ? l10n.commonDurationHours(h)
        : l10n.playlistsDurationHoursMinutes(h, m);
  }
  return l10n.playlistsDurationMinutes(m);
}

String formatBitrate(int? kbps, String? fmt) {
  final parts = <String>[];
  if (fmt != null && fmt.isNotEmpty) parts.add(fmt.toUpperCase());
  if (kbps != null && kbps > 0) parts.add('$kbps kbps');
  return parts.join(' • ');
}

String formatFileSize(int? bytes) {
  if (bytes == null || bytes == 0) return '';
  final mb = bytes / (1024 * 1024);
  if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}

Map<String, List<Track>> groupTracksByArtist(
  List<Track> tracks,
  AppLocalizations l10n,
) =>
    groupTracksByArtistLabel(tracks, l10n.browseUnknownArtist);

/// Label-based core of [groupTracksByArtist] for callers (providers) that
/// cannot reach an [AppLocalizations] instance.
Map<String, List<Track>> groupTracksByArtistLabel(
  List<Track> tracks,
  String unknownArtistLabel,
) {
  final map = <String, List<Track>>{};
  for (final t in tracks) {
    final key = t.artist.trim().isEmpty ? unknownArtistLabel : t.artist.trim();
    map.putIfAbsent(key, () => []).add(t);
  }
  return map;
}

Map<String, List<Track>> groupTracksByAlbum(
  List<Track> tracks,
  AppLocalizations l10n,
) =>
    groupTracksByAlbumLabel(
      tracks,
      l10n.commonUnknownAlbum,
      l10n.browseUnknownArtist,
    );

/// Label-based core of [groupTracksByAlbum] for callers (providers) that
/// cannot reach an [AppLocalizations] instance.
Map<String, List<Track>> groupTracksByAlbumLabel(
  List<Track> tracks,
  String unknownAlbumLabel,
  String unknownArtistLabel,
) {
  final map = <String, List<Track>>{};
  for (final t in tracks) {
    final album = (t.album == null || t.album!.trim().isEmpty)
        ? unknownAlbumLabel
        : t.album!.trim();
    final artist =
        t.artist.trim().isEmpty ? unknownArtistLabel : t.artist.trim();
    final key = '$album|||$artist';
    map.putIfAbsent(key, () => []).add(t);
  }
  return map;
}

List<Track> sortedAlbumTracks(List<Track> tracks) {
  final list = List<Track>.of(tracks);
  list.sort((a, b) {
    final da = a.discNumber ?? 0;
    final db = b.discNumber ?? 0;
    if (da != db) return da.compareTo(db);
    final ta = a.trackNumber;
    final tb = b.trackNumber;
    if (ta != null && tb != null && ta != tb) return ta.compareTo(tb);
    if (ta != null && tb == null) return -1;
    if (ta == null && tb != null) return 1;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return list;
}

List<Track> filterTracksByQuery(List<Track> tracks, String query) {
  if (query.isEmpty) return tracks;
  final q = query.toLowerCase();
  return tracks.where((t) {
    return t.title.toLowerCase().contains(q) ||
        t.artist.toLowerCase().contains(q) ||
        (t.album?.toLowerCase().contains(q) ?? false);
  }).toList();
}

/// Which device list the screen is showing.
enum DeviceFilter { songs, artists, albums }
