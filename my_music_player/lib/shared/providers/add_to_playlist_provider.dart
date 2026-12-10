import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/track.dart';

/// Typed seam for opening the library-owned add-to-playlist sheet.
///
/// The composition root (main.dart) binds this provider to the library
/// launcher with overrideWithValue, alongside the other root overrides.
/// Screens in other features read it instead of importing the library
/// sheet. Until bound (isolated widget harnesses) it is null, so callers
/// no-op safely via ?.call while keeping their menu entries visible.
typedef AddToPlaylistLauncher = void Function(
  BuildContext context, {
  Track? track,
  List<Track>? tracks,
});

/// Unbound by default; see [AddToPlaylistLauncher].
final addToPlaylistLauncherProvider =
    Provider<AddToPlaylistLauncher?>((ref) => null);
