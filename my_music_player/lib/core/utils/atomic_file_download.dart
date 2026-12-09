import 'dart:io';

/// Downloads into `<targetPath>.part`, verifies it, then renames it into
/// place.
///
/// The existing file at [targetPath] is never truncated or removed before a
/// verified replacement exists; a failed or invalid download only cleans up
/// its partial file. Returns whether [targetPath] now holds the download.
Future<bool> downloadFileAtomically({
  required String url,
  required String targetPath,
  required Future<void> Function(String url, String path) download,
  required Future<bool> Function(File partial) verify,
}) async {
  final partial = File('$targetPath.part');
  try {
    await _deleteIfExists(partial);
    await download(url, partial.path);
    if (!await verify(partial)) return false;
    final target = File(targetPath);
    await _deleteIfExists(target);
    await partial.rename(targetPath);
    return true;
  } catch (_) {
    return false;
  } finally {
    await _deleteIfExists(partial);
  }
}

Future<void> _deleteIfExists(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (_) {
    // Best effort: a stale temp file must never fail the caller.
  }
}
