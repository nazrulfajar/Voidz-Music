import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/utils/artwork_url.dart';
import 'package:my_music_player/shared/providers/palette_provider.dart';

void main() {
  test('caps palette decode at the display width', () {
    final normal =
        paletteImageProvider('https://img/example', 400) as ResizeImage;
    expect(normal.width, 400);
    expect(normal.allowUpscaling, isFalse);

    final capped =
        paletteImageProvider('https://img/example', 5000) as ResizeImage;
    expect(capped.width, maxCachedArtworkWidth);
  });
}
