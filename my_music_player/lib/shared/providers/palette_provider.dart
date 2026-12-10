import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/artwork_url.dart';

/// Artwork URL plus the logical width it is displayed at.
typedef PaletteRequest = ({String url, int width});

/// Image provider used for palette extraction, decoded at the display width
/// (capped by [maxCachedArtworkWidth]) instead of the full artwork.
ImageProvider paletteImageProvider(String url, int width) {
  final decodeWidth = width.clamp(1, maxCachedArtworkWidth);
  return ResizeImage(
    CachedNetworkImageProvider(
      url,
      errorListener: (error) => appLogger.d('Image load failed: $error'),
    ),
    width: decodeWidth,
    allowUpscaling: false,
  );
}

/// Dominant colour per artwork URL and display width.
///
/// Auto-disposed when the screen that watches it is gone, so browsing many
/// albums does not grow the provider cache without bound.
final paletteProvider = FutureProvider.autoDispose
    .family<PaletteGenerator?, PaletteRequest>((ref, request) async {
  if (request.url.isEmpty) return null;
  final decodeWidth = request.width.clamp(1, maxCachedArtworkWidth);
  try {
    final imageProvider = paletteImageProvider(request.url, request.width);
    final paletteGenerator = await PaletteGenerator.fromImageProvider(
      imageProvider,
      size: Size(decodeWidth.toDouble(), decodeWidth.toDouble()),
    );
    return paletteGenerator;
  } catch (e) {
    appLogger.d('Failed to generate palette: $e');
    return null;
  }
});
